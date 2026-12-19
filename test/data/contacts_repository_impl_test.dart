import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/core/network/api_exception.dart';
import 'package:offline_contacts/core/utils/async_lock.dart';
import 'package:offline_contacts/features/contacts/data/datasources/contacts_remote_data_source.dart';
import 'package:offline_contacts/features/contacts/data/repositories/contacts_repository_impl.dart';
import 'package:offline_contacts/features/contacts/data/sync/sync_engine.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/entities/pending_operation.dart';

import '../helpers/fakes.dart';

void main() {
  late InMemoryLocalDataSource local;
  late MockRemote remote;
  late FakeConnectivity connectivity;
  late SyncEngine sync;
  late ContactsRepositoryImpl repo;

  setUpAll(() {
    registerFallbackValue(makeContact(remoteId: 0));
  });

  setUp(() {
    local = InMemoryLocalDataSource();
    remote = MockRemote();
    connectivity = FakeConnectivity();
    final lock = AsyncLock();
    sync = SyncEngine(
      local: local,
      remote: remote,
      connectivity: connectivity,
      lock: lock,
    );
    repo = ContactsRepositoryImpl(
      local: local,
      remote: remote,
      connectivity: connectivity,
      sync: sync,
      lock: lock,
    );
  });

  tearDown(() async {
    await repo.dispose();
    await sync.dispose();
  });

  void stubPage(List<Contact> contacts, {int total = 100}) {
    when(
      () => remote.fetchPage(
        limit: any(named: 'limit'),
        skip: any(named: 'skip'),
        query: any(named: 'query'),
      ),
    ).thenAnswer((_) async => RemotePage(contacts: contacts, total: total));
  }

  group('loadPage', () {
    test('online: stores the remote page locally and reads it back', () async {
      stubPage([makeContact(remoteId: 1), makeContact(remoteId: 2)]);

      final page = await repo.loadPage(page: 0);

      expect(page.contacts.map((c) => c.id), ['r1', 'r2']);
      expect(page.fromCacheOnly, isFalse);
      expect(page.hasMore, isTrue); // total 100 > 20
      expect(local.rows.keys, containsAll(['r1', 'r2']));
      verify(() => remote.fetchPage(limit: 20, skip: 0, query: '')).called(1);
    });

    test('passes skip for later pages and the search query', () async {
      stubPage([]);
      await repo.loadPage(page: 2, query: 'emi');
      verify(
        () => remote.fetchPage(limit: 20, skip: 40, query: 'emi'),
      ).called(1);
    });

    test('offline: never calls the API and serves the local cache', () async {
      local.rows['r7'] = makeContact(remoteId: 7);
      connectivity.online = false;

      final page = await repo.loadPage(page: 0);

      expect(page.contacts.single.id, 'r7');
      expect(page.fromCacheOnly, isTrue);
      expect(page.hasMore, isFalse);
      verifyNever(
        () => remote.fetchPage(
          limit: any(named: 'limit'),
          skip: any(named: 'skip'),
          query: any(named: 'query'),
        ),
      );
    });

    test('offline search runs against the local database', () async {
      local.rows['r1'] = makeContact(remoteId: 1, firstName: 'Emily');
      local.rows['r2'] = makeContact(remoteId: 2, firstName: 'Michael');
      connectivity.online = false;

      final page = await repo.loadPage(page: 0, query: 'mich');

      expect(page.contacts.single.firstName, 'Michael');
    });

    test(
      'network failure falls back to the cache and reports the error',
      () async {
        local.rows['r3'] = makeContact(remoteId: 3);
        when(
          () => remote.fetchPage(
            limit: any(named: 'limit'),
            skip: any(named: 'skip'),
            query: any(named: 'query'),
          ),
        ).thenThrow(const TimeoutApiException());

        final page = await repo.loadPage(page: 0);

        expect(page.contacts.single.id, 'r3');
        expect(page.fromCacheOnly, isTrue);
        expect(page.remoteError, contains('too long'));
      },
    );

    test('a refresh does not overwrite a contact edited offline', () async {
      local.rows['r1'] = makeContact(remoteId: 1);
      connectivity.online = false;
      await repo.updateContact(
        'r1',
        const ContactDraft(
          firstName: 'Edited',
          lastName: 'Offline',
          email: 'edited@example.com',
          phone: '+91 90000 00000',
        ),
      );

      connectivity.online = true;
      when(
        () => remote.update(any(), any()),
      ).thenThrow(const NoConnectionException());
      stubPage([makeContact(remoteId: 1, firstName: 'ServerName')]);
      await repo.loadPage(page: 0);

      expect(local.rows['r1']!.firstName, 'Edited');
    });
  });

  group('offline mutations', () {
    setUp(() => connectivity.online = false);

    test('create writes locally as pending and queues a create', () async {
      final created = await repo.createContact(draft);

      expect(created.syncStatus, SyncStatus.pending);
      expect(created.isLocalOnly, isTrue);
      expect(local.rows[created.id], isNotNull);
      final op = await local.operationFor(created.id);
      expect(op!.type, OperationType.create);
      verifyNever(() => remote.create(any()));
    });

    test('create then edit before syncing keeps a single create', () async {
      final created = await repo.createContact(draft);
      await repo.updateContact(
        created.id,
        const ContactDraft(
          firstName: 'Asha',
          lastName: 'Verma-Rao',
          email: 'asha@example.com',
          phone: '+91 98765 43210',
        ),
      );

      expect(local.ops, hasLength(1));
      expect(local.ops.values.single.type, OperationType.create);
      expect(local.rows[created.id]!.lastName, 'Verma-Rao');
    });

    test(
      'create then delete before syncing never reaches the server',
      () async {
        final created = await repo.createContact(draft);
        await repo.deleteContact(created.id);

        expect(local.rows, isEmpty);
        expect(local.ops, isEmpty);

        connectivity.online = true;
        await sync.flush();
        verifyNever(() => remote.create(any()));
        verifyNever(() => remote.delete(any()));
      },
    );

    test('edit then delete a synced contact queues only the delete', () async {
      local.rows['r5'] = makeContact(remoteId: 5);
      await repo.updateContact('r5', draft);
      await repo.deleteContact('r5');

      expect(local.ops.values.single.type, OperationType.delete);
      expect(await repo.getContact('r5'), isNull); // hidden right away
      expect(local.rows['r5'], isNotNull); // kept until the delete syncs
    });

    test('pendingCount counts queued contacts', () async {
      await repo.createContact(draft);
      local.rows['r9'] = makeContact(remoteId: 9);
      await repo.deleteContact('r9');
      expect(await repo.pendingCount(), 2);
    });

    test('emits a change after every write', () async {
      final events = <void>[];
      final sub = repo.changes.listen(events.add);
      await repo.createContact(draft);
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      await sub.cancel();
    });

    test('updating a contact that no longer exists throws', () {
      expect(() => repo.updateContact('missing', draft), throwsStateError);
    });
  });
}
