import 'dart:async';
import 'dart:math' as math;

import '../../../../core/network/api_exception.dart';
import '../../../../core/network/connectivity_service.dart';
import '../../../../core/utils/async_lock.dart';
import '../../domain/entities/contact.dart';
import '../../domain/entities/pending_operation.dart';
import '../datasources/contacts_local_data_source.dart';
import '../datasources/contacts_remote_data_source.dart';

/// Outcome of one pass over the queue.
class SyncReport {
  const SyncReport({
    this.synced = 0,
    this.retryLater = 0,
    this.failed = 0,
    this.skippedOffline = false,
  });

  final int synced;
  final int retryLater;
  final int failed;
  final bool skippedOffline;

  @override
  String toString() =>
      'SyncReport(synced: $synced, retryLater: $retryLater, failed: $failed, offline: $skippedOffline)';
}

/// Sends queued mutations to the server.
///
/// * Operations run oldest first, one at a time, under the same [AsyncLock]
///   as the repository's writes.
/// * A retryable failure (timeout, 5xx, dropped connection) schedules the
///   operation again with exponential backoff: 2 s, 4 s, 8 s … capped at
///   [maxDelay].
/// * After [maxAttempts] tries, or on a non-retryable error (4xx), the row is
///   marked `failed` and left for the user to retry from the UI.
/// * If the connection drops mid-flush, the pass stops; the remaining
///   operations stay queued and run when connectivity returns.
class SyncEngine {
  SyncEngine({
    required ContactsLocalDataSource local,
    required ContactsRemoteDataSource remote,
    required ConnectivityService connectivity,
    required AsyncLock lock,
    DateTime Function()? clock,
    this.maxAttempts = 5,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
  }) : _local = local,
       _remote = remote,
       _connectivity = connectivity,
       _lock = lock,
       _clock = clock ?? DateTime.now;

  final ContactsLocalDataSource _local;
  final ContactsRemoteDataSource _remote;
  final ConnectivityService _connectivity;
  final AsyncLock _lock;
  final DateTime Function() _clock;

  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;

  final _changes = StreamController<void>.broadcast();
  StreamSubscription<bool>? _connectivitySub;
  Timer? _timer;
  bool _flushing = false;

  /// Emits after a flush changed local rows.
  Stream<void> get changes => _changes.stream;

  Duration backoffFor(int attempts) {
    final factor = math.pow(2, math.max(0, attempts - 1)).toInt();
    final delay = baseDelay * factor;
    return delay > maxDelay ? maxDelay : delay;
  }

  /// Flushes when connectivity returns and every [interval] (to pick up
  /// operations whose backoff has expired).
  void start({Duration interval = const Duration(seconds: 15)}) {
    _connectivitySub ??= _connectivity.onStatusChange.listen((online) {
      if (online) unawaited(flush());
    });
    _timer ??= Timer.periodic(interval, (_) => unawaited(flush()));
    unawaited(flush());
  }

  Future<void> dispose() async {
    await _connectivitySub?.cancel();
    _timer?.cancel();
    await _changes.close();
  }

  /// Puts every failed operation back in line and flushes.
  Future<SyncReport> retryFailed() async {
    await _lock.synchronized(() async {
      for (final op in await _local.pendingOperations()) {
        if (op.attempts >= maxAttempts || op.nextAttemptAt != null) {
          await _local.updateOperation(
            op.copyWith(attempts: 0, clearNextAttempt: true),
          );
          await _local.markSyncState(op.contactId, SyncStatus.pending);
        }
      }
    });
    _notify();
    return flush();
  }

  Future<SyncReport> flush() async {
    if (_flushing) return const SyncReport();
    _flushing = true;
    try {
      if (!await _connectivity.isOnline()) {
        return const SyncReport(skippedOffline: true);
      }
      final report = await _lock.synchronized(_flushQueue);
      if (report.synced + report.retryLater + report.failed > 0) _notify();
      return report;
    } finally {
      _flushing = false;
    }
  }

  Future<SyncReport> _flushQueue() async {
    var synced = 0, retryLater = 0, failed = 0;
    final now = _clock();
    for (final op in await _local.pendingOperations()) {
      if (op.attempts >= maxAttempts || !op.isDue(now)) continue;
      try {
        await _process(op);
        synced++;
      } on ApiException catch (e) {
        final attempts = op.attempts + 1;
        final giveUp = !e.isRetryable || attempts >= maxAttempts;
        await _local.updateOperation(
          op.copyWith(
            attempts: giveUp ? maxAttempts : attempts,
            nextAttemptAt: giveUp ? null : now.add(backoffFor(attempts)),
            clearNextAttempt: giveUp,
            lastError: e.message,
          ),
        );
        await _local.markSyncState(
          op.contactId,
          giveUp ? SyncStatus.failed : SyncStatus.pending,
          error: e.message,
        );
        if (giveUp) {
          failed++;
        } else {
          retryLater++;
        }
        // The network went away mid-sync: stop and wait for it to return.
        if (e is NoConnectionException) break;
      }
    }
    return SyncReport(synced: synced, retryLater: retryLater, failed: failed);
  }

  Future<void> _process(PendingOperation op) async {
    final contact = await _local.getContact(op.contactId, includeDeleted: true);
    if (contact == null) {
      await _local.removeOperation(op.id!);
      return;
    }
    switch (op.type) {
      case OperationType.create:
        final remoteId = await _remote.create(contact);
        await _markSynced(contact.copyWith(remoteId: remoteId));
      case OperationType.update:
        final remoteId = contact.remoteId;
        if (remoteId == null) {
          final newId = await _remote.create(contact);
          await _markSynced(contact.copyWith(remoteId: newId));
        } else {
          try {
            await _remote.update(remoteId, contact);
            await _markSynced(contact);
          } on ServerException catch (e) {
            // The record is gone on the server (DummyJSON never stores
            // created users, so their ids 404). Re-create it instead of
            // losing the user's edit.
            if (!e.isNotFound) rethrow;
            final newId = await _remote.create(contact);
            await _markSynced(contact.copyWith(remoteId: newId));
          }
        }
      case OperationType.delete:
        final remoteId = contact.remoteId;
        if (remoteId != null) {
          try {
            await _remote.delete(remoteId);
          } on ServerException catch (e) {
            // Already gone on the server: the delete has the same effect.
            if (!e.isNotFound) rethrow;
          }
        }
        await _local.hardDelete(contact.id);
    }
    await _local.removeOperation(op.id!);
  }

  Future<void> _markSynced(Contact c) => _local.saveContact(
    c.copyWith(syncStatus: SyncStatus.synced, clearError: true),
  );

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }
}
