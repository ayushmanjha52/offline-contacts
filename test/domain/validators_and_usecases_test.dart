import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:offline_contacts/core/utils/validators.dart';
import 'package:offline_contacts/features/contacts/data/models/contact_model.dart';
import 'package:offline_contacts/features/contacts/domain/entities/contact.dart';
import 'package:offline_contacts/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:offline_contacts/features/contacts/domain/usecases/contact_usecases.dart';

import '../helpers/fakes.dart';

class MockRepository extends Mock implements ContactsRepository {}

void main() {
  group('Validators', () {
    test('first name is required', () {
      expect(Validators.firstName('  '), isNotNull);
      expect(Validators.firstName('Ravi'), isNull);
    });

    test('email must look like an email', () {
      expect(Validators.email(''), 'Email is required');
      expect(Validators.email('ravi@'), isNotNull);
      expect(Validators.email('ravi@example'), isNotNull);
      expect(Validators.email('ravi.k+work@example.co.in'), isNull);
    });

    test('phone accepts common formats and rejects junk', () {
      expect(Validators.phone('+91 98765 43210'), isNull);
      expect(Validators.phone('(555) 123-4567'), isNull);
      expect(Validators.phone('12345'), isNotNull); // too short
      expect(Validators.phone('call me'), isNotNull);
      expect(Validators.phone('+1 234 567 890 123 456 78'), isNotNull);
    });
  });

  group('SaveContact', () {
    late MockRepository repo;
    setUpAll(() => registerFallbackValue(draft));
    setUp(() => repo = MockRepository());

    test('rejects an invalid draft without touching the repository', () {
      const bad = ContactDraft(
        firstName: '',
        lastName: '',
        email: 'nope',
        phone: '1',
      );
      expect(
        () => SaveContact(repo)(bad),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.errors.keys,
            'fields',
            containsAll(['firstName', 'email', 'phone']),
          ),
        ),
      );
      verifyZeroInteractions(repo);
    });

    test('trims fields and creates when there is no id', () async {
      when(() => repo.createContact(any())).thenAnswer(
        (_) async => makeContact(remoteId: 1),
      );
      await SaveContact(repo)(
        const ContactDraft(
          firstName: '  Asha ',
          lastName: 'Verma ',
          email: ' asha@example.com',
          phone: '+91 98765 43210',
        ),
      );
      final sent =
          verify(() => repo.createContact(captureAny())).captured.single
              as ContactDraft;
      expect(sent.firstName, 'Asha');
      expect(sent.email, 'asha@example.com');
    });

    test('updates when an id is given', () async {
      when(() => repo.updateContact(any(), any())).thenAnswer(
        (_) async => makeContact(remoteId: 1),
      );
      await SaveContact(repo)(draft, id: 'r1');
      verify(() => repo.updateContact('r1', any())).called(1);
    });
  });

  group('ContactModel', () {
    test('parses an API user and tolerates missing fields', () {
      final c = ContactModel.fromApi({
        'id': 5,
        'firstName': 'Emily',
        'lastName': null,
        'email': 'emily@x.com',
        'address': {'city': 'Phoenix'},
      });
      expect(c.id, 'r5');
      expect(c.remoteId, 5);
      expect(c.lastName, '');
      expect(c.phone, '');
      expect(c.city, 'Phoenix');
      expect(c.company, '');
      expect(c.fullName, 'Emily');
    });

    test('round-trips through a database row', () {
      final c = makeContact(remoteId: 3, status: SyncStatus.failed);
      final back = ContactModel.fromRow(ContactModel.toRow(c));
      expect(back, c);
    });

    test('initials and name fall back when empty', () {
      final c = makeContact(remoteId: 1, firstName: '', lastName: '');
      expect(c.fullName, 'Unnamed contact');
      expect(c.initials, '?');
    });
  });
}
