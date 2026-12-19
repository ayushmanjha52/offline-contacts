import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/core/network/api_exception.dart';
import 'package:offline_contacts/core/utils/async_lock.dart';
import 'package:offline_contacts/features/contacts/data/sync/sync_engine.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/entities/pending_operation.dart';

import '../helpers/fakes.dart';

void main() {
  late InMemoryLocalDataSource local;
  late MockRemote remote;
  late FakeConnectivity connectivity;
  late DateTime now;
  late SyncEngine engine;

  setUpAll(() => registerFallbackValue(makeContact(remoteId: 0)));

  setUp(() {
    local = InMemoryLocalDataSource();
    remote = MockRemote();
    connectivity = FakeConnectivity();
    now = DateTime(2026, 12, 19, 10);
    engine = SyncEngine(
      local: local,
      remote: remote,
      connectivity: connectivity,
      lock: AsyncLock(),
      clock: () => now,
      maxAttempts: 3,
    );
  });

  tearDown(() => engine.dispose());

  Future<Contact> queueCreate() async {
    final c = Contact(
      id: 'l1',
      firstName: 'Asha',
      lastName: 'Verma',
      email: 'asha@example.com',
      phone: '+91 98765 43210',
      syncStatus: SyncStatus.pending,
      updatedAt: now,
    );
    await local.saveContact(c);
    await local.enqueue(
      PendingOperation(
        contactId: c.id,
        type: OperationType.create,
        createdAt: now,
      ),
    );
    return c;
  }

  test('does nothing while offline', () async {
    await queueCreate();
    connectivity.online = false;

    final report = await engine.flush();

    expect(report.skippedOffline, isTrue);
    expect(local.ops, hasLength(1));
    verifyNever(() => remote.create(any()));
  });

  test(
    'create success stores the server id and marks the row synced',
    () async {
      await queueCreate();
      when(() => remote.create(any())).thenAnswer((_) async => 209);

      final report = await engine.flush();

      expect(report.synced, 1);
      expect(local.ops, isEmpty);
      expect(local.rows['l1']!.remoteId, 209);
      expect(local.rows['l1']!.syncStatus, SyncStatus.synced);
    },
  );

  test('runs operations oldest first', () async {
    local.rows['r1'] = makeContact(remoteId: 1);
    local.rows['r2'] = makeContact(remoteId: 2);
    await local.enqueue(
      PendingOperation(
        contactId: 'r2',
        type: OperationType.update,
        createdAt: now,
      ),
    );
    await local.enqueue(
      PendingOperation(
        contactId: 'r1',
        type: OperationType.update,
        createdAt: now,
      ),
    );
    final order = <int>[];
    when(() => remote.update(any(), any())).thenAnswer((inv) async {
      order.add(inv.positionalArguments.first as int);
    });

    await engine.flush();

    expect(order, [2, 1]);
  });

  test(
    'retryable failure keeps the row pending and backs off exponentially',
    () async {
      await queueCreate();
      when(() => remote.create(any())).thenThrow(const TimeoutApiException());

      final first = await engine.flush();
      expect(first.retryLater, 1);
      var op = local.ops.values.single;
      expect(op.attempts, 1);
      expect(op.nextAttemptAt, now.add(const Duration(seconds: 2)));
      expect(local.rows['l1']!.syncStatus, SyncStatus.pending);

      // Not due yet: the engine skips it.
      await engine.flush();
      verify(() => remote.create(any())).called(1);

      now = now.add(const Duration(seconds: 3));
      await engine.flush();
      op = local.ops.values.single;
      expect(op.attempts, 2);
      expect(op.nextAttemptAt, now.add(const Duration(seconds: 4)));
    },
  );

  test('gives up after maxAttempts and marks the row failed', () async {
    await queueCreate();
    when(() => remote.create(any())).thenThrow(ServerException(503));

    for (var i = 0; i < 3; i++) {
      await engine.flush();
      now = now.add(const Duration(minutes: 10));
    }

    expect(local.rows['l1']!.syncStatus, SyncStatus.failed);
    expect(local.ops.values.single.attempts, 3);

    // A failed operation is not retried automatically...
    await engine.flush();
    verify(() => remote.create(any())).called(3);

    // ...until the user asks for it.
    when(() => remote.create(any())).thenAnswer((_) async => 300);
    await engine.retryFailed();
    expect(local.rows['l1']!.syncStatus, SyncStatus.synced);
    expect(local.ops, isEmpty);
  });

  test('a 4xx error is not retried', () async {
    await queueCreate();
    when(() => remote.create(any())).thenThrow(ServerException(400));

    final report = await engine.flush();

    expect(report.failed, 1);
    expect(local.rows['l1']!.syncStatus, SyncStatus.failed);
  });

  test(
    'connection dropping mid-sync stops the pass and keeps the rest',
    () async {
      local.rows['r1'] = makeContact(remoteId: 1);
      local.rows['r2'] = makeContact(remoteId: 2);
      await local.enqueue(
        PendingOperation(
          contactId: 'r1',
          type: OperationType.update,
          createdAt: now,
        ),
      );
      await local.enqueue(
        PendingOperation(
          contactId: 'r2',
          type: OperationType.update,
          createdAt: now,
        ),
      );
      when(
        () => remote.update(1, any()),
      ).thenThrow(const NoConnectionException());
      when(() => remote.update(2, any())).thenAnswer((_) async {});

      await engine.flush();

      verifyNever(() => remote.update(2, any()));
      expect(local.ops, hasLength(2));
    },
  );

  test('delete success removes the row for good', () async {
    local.rows['r4'] = makeContact(remoteId: 4);
    await local.softDelete('r4');
    await local.enqueue(
      PendingOperation(
        contactId: 'r4',
        type: OperationType.delete,
        createdAt: now,
      ),
    );
    when(() => remote.delete(4)).thenAnswer((_) async {});

    await engine.flush();

    expect(local.rows.containsKey('r4'), isFalse);
    expect(local.ops, isEmpty);
  });

  test('a delete that 404s counts as done', () async {
    local.rows['r4'] = makeContact(remoteId: 4);
    await local.softDelete('r4');
    await local.enqueue(
      PendingOperation(
        contactId: 'r4',
        type: OperationType.delete,
        createdAt: now,
      ),
    );
    when(() => remote.delete(4)).thenThrow(ServerException(404));

    final report = await engine.flush();

    expect(report.synced, 1);
    expect(local.rows.containsKey('r4'), isFalse);
  });

  test('an update that 404s re-creates the record', () async {
    local.rows['r209'] = makeContact(remoteId: 209);
    await local.enqueue(
      PendingOperation(
        contactId: 'r209',
        type: OperationType.update,
        createdAt: now,
      ),
    );
    when(() => remote.update(209, any())).thenThrow(ServerException(404));
    when(() => remote.create(any())).thenAnswer((_) async => 210);

    await engine.flush();

    expect(local.rows['r209']!.remoteId, 210);
    expect(local.rows['r209']!.syncStatus, SyncStatus.synced);
  });

  test('flushes automatically when connectivity returns', () async {
    connectivity.online = false;
    await queueCreate();
    when(() => remote.create(any())).thenAnswer((_) async => 209);
    engine.start(interval: const Duration(hours: 1));
    await Future<void>.delayed(Duration.zero);
    verifyNever(() => remote.create(any()));

    connectivity.online = true;
    await Future<void>.delayed(const Duration(milliseconds: 10));

    verify(() => remote.create(any())).called(1);
    expect(local.ops, isEmpty);
  });

  test('backoff is capped at maxDelay', () {
    final e = SyncEngine(
      local: local,
      remote: remote,
      connectivity: connectivity,
      lock: AsyncLock(),
      maxDelay: const Duration(seconds: 30),
    );
    expect(e.backoffFor(1), const Duration(seconds: 2));
    expect(e.backoffFor(3), const Duration(seconds: 8));
    expect(e.backoffFor(20), const Duration(seconds: 30));
  });
}
