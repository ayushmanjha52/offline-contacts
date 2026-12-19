import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contacts_page.dart';
import 'package:offline_contacts/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:offline_contacts/features/contacts/domain/usecases/contact_usecases.dart';
import 'package:offline_contacts/features/contacts/presentation/cubit/contacts_list_cubit.dart';
import 'package:offline_contacts/features/contacts/presentation/pages/contacts_list_page.dart';

import '../helpers/fakes.dart';

class MockRepository extends Mock implements ContactsRepository {}

void main() {
  late MockRepository repo;
  late FakeConnectivity connectivity;
  late StreamController<void> changes;

  setUp(() {
    repo = MockRepository();
    connectivity = FakeConnectivity();
    changes = StreamController<void>.broadcast();
    when(() => repo.changes).thenAnswer((_) => changes.stream);
    when(() => repo.pendingCount()).thenAnswer((_) async => 0);
  });

  tearDown(() => changes.close());

  Future<ContactsListCubit> pumpList(WidgetTester tester) async {
    final cubit = ContactsListCubit(
      getPage: GetContactsPage(repo),
      deleteContact: DeleteContact(repo),
      repository: repo,
      connectivity: connectivity,
      searchDebounce: const Duration(milliseconds: 300),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BlocProvider.value(
            value: cubit..start(),
            child: const ContactsListPage(),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets(
    'first launch offline with an empty cache shows the offline state',
    (tester) async {
      connectivity.online = false;
      when(
        () => repo.loadPage(
          page: any(named: 'page'),
          query: any(named: 'query'),
        ),
      ).thenAnswer(
        (_) async => const ContactsPage(
          contacts: [],
          hasMore: false,
          fromCacheOnly: true,
        ),
      );

      await pumpList(tester);

      expect(find.text('You are offline'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets('network error with nothing cached shows retry', (tester) async {
    when(
      () => repo.loadPage(
        page: any(named: 'page'),
        query: any(named: 'query'),
      ),
    ).thenAnswer(
      (_) async => const ContactsPage(
        contacts: [],
        hasMore: false,
        fromCacheOnly: true,
        remoteError: 'The server took too long to respond',
      ),
    );

    await pumpList(tester);

    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('renders contacts with a pending badge', (tester) async {
    when(
      () => repo.loadPage(
        page: any(named: 'page'),
        query: any(named: 'query'),
      ),
    ).thenAnswer(
      (_) async => ContactsPage(
        contacts: [
          makeContact(remoteId: 1, firstName: 'Emily'),
          makeContact(
            remoteId: 2,
            firstName: 'Michael',
            status: SyncStatus.pending,
          ),
        ],
        hasMore: false,
      ),
    );

    await pumpList(tester);

    expect(find.text('Emily Johnson'), findsOneWidget);
    expect(find.text('Michael Johnson'), findsOneWidget);
    expect(find.byTooltip('Waiting to sync'), findsOneWidget);
  });

  testWidgets('search is debounced: rapid typing sends one query', (
    tester,
  ) async {
    when(
      () => repo.loadPage(
        page: any(named: 'page'),
        query: any(named: 'query'),
      ),
    ).thenAnswer(
      (_) async =>
          ContactsPage(contacts: [makeContact(remoteId: 1)], hasMore: false),
    );
    await pumpList(tester);
    clearInteractions(repo);

    final field = find.descendant(
      of: find.byKey(const Key('search')),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, 'e');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'em');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'emi');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    verify(() => repo.loadPage(page: 0, query: 'emi')).called(1);
    verifyNever(() => repo.loadPage(page: 0, query: 'e'));
    verifyNever(() => repo.loadPage(page: 0, query: 'em'));
  });

  testWidgets('a slow, older search result never replaces a newer one', (
    tester,
  ) async {
    final slow = Completer<ContactsPage>();
    when(() => repo.loadPage(page: 0, query: '')).thenAnswer(
      (_) async =>
          ContactsPage(contacts: [makeContact(remoteId: 1)], hasMore: false),
    );
    when(
      () => repo.loadPage(page: 0, query: 'old'),
    ).thenAnswer((_) => slow.future);
    when(() => repo.loadPage(page: 0, query: 'new')).thenAnswer(
      (_) async => ContactsPage(
        contacts: [makeContact(remoteId: 2, firstName: 'Newest')],
        hasMore: false,
      ),
    );
    final cubit = await pumpList(tester);

    cubit.onQueryChanged('old');
    await tester.pump(const Duration(milliseconds: 350));
    cubit.onQueryChanged('new');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    slow.complete(
      ContactsPage(
        contacts: [makeContact(remoteId: 3, firstName: 'Stale')],
        hasMore: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Newest Johnson'), findsOneWidget);
    expect(find.text('Stale Johnson'), findsNothing);
  });
}
