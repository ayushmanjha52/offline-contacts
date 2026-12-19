import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:offline_contacts/features/contacts/domain/usecases/contact_usecases.dart';
import 'package:offline_contacts/features/contacts/presentation/cubit/contact_form_cubit.dart';
import 'package:offline_contacts/features/contacts/presentation/pages/contact_form_page.dart';

import '../helpers/fakes.dart';

class MockRepository extends Mock implements ContactsRepository {}

void main() {
  late MockRepository repo;

  setUpAll(() => registerFallbackValue(draft));
  setUp(() => repo = MockRepository());

  Future<void> pumpForm(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/new',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/new',
          builder: (_, _) => BlocProvider(
            create: (_) => ContactFormCubit(
              saveContact: SaveContact(repo),
              getContact: GetContact(repo),
            ),
            child: const ContactFormPage(),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('shows inline errors and does not save an invalid form', (
    tester,
  ) async {
    await pumpForm(tester);

    await tester.enterText(
      find.byKey(const Key('field-email')),
      'not-an-email',
    );
    await tester.enterText(find.byKey(const Key('field-phone')), '12');
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    expect(find.text('First name is required'), findsOneWidget);
    expect(find.text('Enter a valid email address'), findsOneWidget);
    expect(find.text('Enter 7 to 15 digits'), findsOneWidget);
    verifyNever(() => repo.createContact(any()));
  });

  testWidgets('double-tapping Save creates the contact only once', (
    tester,
  ) async {
    final completer = Completer<Contact>();
    when(() => repo.createContact(any())).thenAnswer((_) => completer.future);
    await pumpForm(tester);

    await tester.enterText(find.byKey(const Key('field-firstName')), 'Asha');
    await tester.enterText(
      find.byKey(const Key('field-email')),
      'asha@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('field-phone')),
      '+91 98765 43210',
    );
    await tester.tap(find.byKey(const Key('save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save')), warnIfMissed: false);
    await tester.pump();

    expect(find.text('Saving…'), findsOneWidget);

    completer.complete(makeContact(remoteId: 1));
    await tester.pumpAndSettle();

    verify(() => repo.createContact(any())).called(1);
  });

  testWidgets('a very long name does not overflow on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpForm(tester);

    await tester.enterText(
      find.byKey(const Key('field-firstName')),
      'Wolfeschlegelsteinhausenbergerdorff Ñandú 名前 ' * 2,
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
