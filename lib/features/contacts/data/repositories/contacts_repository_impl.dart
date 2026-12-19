import 'dart:async';

import '../../../../core/network/api_exception.dart';
import '../../../../core/network/connectivity_service.dart';
import '../../../../core/utils/async_lock.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/contacts_page.dart';
import '../../domain/entities/pending_operation.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../datasources/contacts_local_data_source.dart';
import '../datasources/contacts_remote_data_source.dart';
import '../sync/sync_engine.dart';

/// Offline-first implementation of [ContactsRepository].
///
/// Writes go to the local database first and are queued for the server.
/// The queue keeps at most one operation per contact, folding new edits into
/// the queued one:
///
/// | queued   | new edit | result                                   |
/// |----------|----------|------------------------------------------|
/// | –        | update   | update                                   |
/// | create   | update   | create (sends the latest fields)         |
/// | update   | update   | update (sends the latest fields)         |
/// | create   | delete   | nothing: the row is removed locally and  |
/// |          |          | the server is never contacted            |
/// | update   | delete   | delete                                   |
/// | –        | delete   | delete                                   |
class ContactsRepositoryImpl implements ContactsRepository {
  ContactsRepositoryImpl({
    required ContactsLocalDataSource local,
    required ContactsRemoteDataSource remote,
    required ConnectivityService connectivity,
    required SyncEngine sync,
    required AsyncLock lock,
    DateTime Function()? clock,
  }) : _local = local,
       _remote = remote,
       _connectivity = connectivity,
       _sync = sync,
       _lock = lock,
       _clock = clock ?? DateTime.now {
    _syncSub = _sync.changes.listen((_) => _notify());
  }

  final ContactsLocalDataSource _local;
  final ContactsRemoteDataSource _remote;
  final ConnectivityService _connectivity;
  final SyncEngine _sync;
  final AsyncLock _lock;
  final DateTime Function() _clock;

  final _changes = StreamController<void>.broadcast();
  late final StreamSubscription<void> _syncSub;

  @override
  Stream<void> get changes => _changes.stream;

  Future<void> dispose() async {
    await _syncSub.cancel();
    await _changes.close();
  }

  @override
  Future<ContactsPage> loadPage({required int page, String query = ''}) async {
    const limit = ContactsRepository.pageSize;
    final offset = page * limit;
    int? remoteTotal;
    String? remoteError;

    if (await _connectivity.isOnline()) {
      try {
        final remotePage = await _remote.fetchPage(
          limit: limit,
          skip: offset,
          query: query,
        );
        await _local.upsertFromRemote(remotePage.contacts);
        remoteTotal = remotePage.total;
      } on ApiException catch (e) {
        remoteError = e.message;
      }
    }

    final contacts = await _local.queryContacts(
      limit: limit,
      offset: offset,
      query: query,
    );
    final hasMore = remoteTotal != null
        ? offset + limit < remoteTotal || contacts.length == limit
        : contacts.length == limit;

    return ContactsPage(
      contacts: contacts,
      hasMore: hasMore,
      fromCacheOnly: remoteTotal == null,
      remoteError: remoteError,
    );
  }

  @override
  Future<List<Contact>> readLocal({required int limit, String query = ''}) =>
      _local.queryContacts(limit: limit, offset: 0, query: query);

  @override
  Future<Contact?> getContact(String id) => _local.getContact(id);

  @override
  Future<Contact> createContact(ContactDraft draft) async {
    final now = _clock();
    final contact = Contact(
      id: 'l${now.microsecondsSinceEpoch}',
      firstName: draft.firstName,
      lastName: draft.lastName,
      email: draft.email,
      phone: draft.phone,
      city: draft.city,
      company: draft.company,
      syncStatus: SyncStatus.pending,
      updatedAt: now,
    );
    await _lock.synchronized(() async {
      await _local.saveContact(contact);
      await _local.enqueue(
        PendingOperation(
          contactId: contact.id,
          type: OperationType.create,
          createdAt: now,
        ),
      );
    });
    _afterWrite();
    return contact;
  }

  @override
  Future<Contact> updateContact(String id, ContactDraft draft) async {
    final updated = await _lock.synchronized(() async {
      final existing = await _local.getContact(id);
      if (existing == null) {
        throw StateError('Contact $id no longer exists');
      }
      final now = _clock();
      final contact = existing.copyWith(
        firstName: draft.firstName,
        lastName: draft.lastName,
        email: draft.email,
        phone: draft.phone,
        city: draft.city,
        company: draft.company,
        syncStatus: SyncStatus.pending,
        clearError: true,
        updatedAt: now,
      );
      await _local.saveContact(contact);

      final queued = await _local.operationFor(id);
      if (queued == null) {
        await _local.enqueue(
          PendingOperation(
            contactId: id,
            type: OperationType.update,
            createdAt: now,
          ),
        );
      } else {
        // A create or update is already queued: it will send the latest
        // fields when it runs. New data deserves a fresh set of retries.
        await _local.updateOperation(
          queued.copyWith(attempts: 0, clearNextAttempt: true),
        );
      }
      return contact;
    });
    _afterWrite();
    return updated;
  }

  @override
  Future<void> deleteContact(String id) async {
    await _lock.synchronized(() async {
      final existing = await _local.getContact(id);
      if (existing == null) return;
      final queued = await _local.operationFor(id);

      if (existing.isLocalOnly) {
        // Never reached the server: drop the queued create and the row.
        if (queued != null) await _local.removeOperation(queued.id!);
        await _local.hardDelete(id);
        return;
      }

      await _local.softDelete(id);
      if (queued == null) {
        await _local.enqueue(
          PendingOperation(
            contactId: id,
            type: OperationType.delete,
            createdAt: _clock(),
          ),
        );
      } else {
        await _local.updateOperation(
          queued.copyWith(
            type: OperationType.delete,
            attempts: 0,
            clearNextAttempt: true,
          ),
        );
      }
    });
    _afterWrite();
  }

  @override
  Future<void> retrySync() => _sync.retryFailed();

  @override
  Future<int> pendingCount() => _local.countPending();

  void _afterWrite() {
    _notify();
    unawaited(_sync.flush());
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
