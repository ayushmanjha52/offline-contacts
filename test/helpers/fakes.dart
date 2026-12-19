import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/core/network/connectivity_service.dart';
import 'package:offline_contacts/features/contacts/data/datasources/contacts_local_data_source.dart';
import 'package:offline_contacts/features/contacts/data/datasources/contacts_remote_data_source.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/entities/pending_operation.dart';

class MockRemote extends Mock implements ContactsRemoteDataSource {}

/// Connectivity we can flip from a test.
class FakeConnectivity implements ConnectivityService {
  FakeConnectivity({bool online = true}) : _online = online;

  bool _online;
  final _controller = StreamController<bool>.broadcast();

  set online(bool value) {
    _online = value;
    _controller.add(value);
  }

  @override
  Future<bool> isOnline() async => _online;

  @override
  Stream<bool> get onStatusChange => _controller.stream;
}

/// In-memory version of the local database with the same rules as the
/// sqflite one (soft delete, upsert skips locally edited rows, one queued
/// operation per contact).
class InMemoryLocalDataSource implements ContactsLocalDataSource {
  final Map<String, Contact> rows = {};
  final Set<String> deleted = {};
  final Set<String> editedLocally = {};
  final Map<int, PendingOperation> ops = {};
  int _nextOpId = 1;

  static int _sortKey(Contact c) => c.remoteId ?? -1;

  @override
  Future<List<Contact>> queryContacts({
    required int limit,
    required int offset,
    String query = '',
  }) async {
    final q = query.trim().toLowerCase();
    final visible =
        rows.values
            .where((c) => !deleted.contains(c.id))
            .where(
              (c) =>
                  q.isEmpty ||
                  '${c.firstName} ${c.lastName} ${c.email}'
                      .toLowerCase()
                      .contains(q),
            )
            .toList()
          ..sort((a, b) => _sortKey(a).compareTo(_sortKey(b)));
    return visible.skip(offset).take(limit).toList();
  }

  @override
  Future<Contact?> getContact(String id, {bool includeDeleted = false}) async {
    if (!includeDeleted && deleted.contains(id)) return null;
    return rows[id];
  }

  @override
  Future<void> markSyncState(
    String id,
    SyncStatus status, {
    String? error,
  }) async {
    final c = rows[id];
    if (c == null) return;
    rows[id] = Contact(
      id: c.id,
      remoteId: c.remoteId,
      firstName: c.firstName,
      lastName: c.lastName,
      email: c.email,
      phone: c.phone,
      image: c.image,
      city: c.city,
      company: c.company,
      syncStatus: status,
      lastError: error,
      updatedAt: c.updatedAt,
    );
  }

  @override
  Future<void> upsertFromRemote(List<Contact> contacts) async {
    for (final c in contacts) {
      final existing = rows[c.id];
      final dirty =
          existing != null &&
          (existing.syncStatus != SyncStatus.synced ||
              deleted.contains(c.id) ||
              editedLocally.contains(c.id));
      if (!dirty) rows[c.id] = c;
    }
  }

  @override
  Future<void> saveContact(Contact contact) async {
    rows[contact.id] = contact;
    editedLocally.add(contact.id);
  }

  @override
  Future<void> softDelete(String id) async {
    deleted.add(id);
    await markSyncState(id, SyncStatus.pending);
  }

  @override
  Future<void> hardDelete(String id) async {
    rows.remove(id);
    deleted.remove(id);
  }

  @override
  Future<int> countPending() async => ops.length;

  @override
  Future<PendingOperation?> operationFor(String contactId) async {
    for (final op in ops.values) {
      if (op.contactId == contactId) return op;
    }
    return null;
  }

  @override
  Future<int> enqueue(PendingOperation op) async {
    ops.removeWhere((_, o) => o.contactId == op.contactId);
    final id = _nextOpId++;
    ops[id] = op.copyWith(id: id);
    return id;
  }

  @override
  Future<void> updateOperation(PendingOperation op) async {
    ops[op.id!] = op;
  }

  @override
  Future<void> removeOperation(int id) async {
    ops.remove(id);
  }

  @override
  Future<List<PendingOperation>> pendingOperations() async {
    final list = ops.values.toList()..sort((a, b) => a.id!.compareTo(b.id!));
    return list;
  }
}

Contact makeContact({
  required int remoteId,
  String firstName = 'Emily',
  String lastName = 'Johnson',
  String? email,
  SyncStatus status = SyncStatus.synced,
}) {
  return Contact(
    id: 'r$remoteId',
    remoteId: remoteId,
    firstName: firstName,
    lastName: lastName,
    email: email ?? '${firstName.toLowerCase()}$remoteId@example.com',
    phone: '+91 98765 4321$remoteId',
    syncStatus: status,
    updatedAt: DateTime(2026, 12, 1),
  );
}

const draft = ContactDraft(
  firstName: 'Asha',
  lastName: 'Verma',
  email: 'asha@example.com',
  phone: '+91 98765 43210',
  city: 'Pune',
);
