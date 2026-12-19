import '../../../../core/utils/validators.dart';
import '../entities/contact.dart';
import '../entities/contacts_page.dart';
import '../repositories/contacts_repository.dart';

class GetContactsPage {
  const GetContactsPage(this._repository);
  final ContactsRepository _repository;

  Future<ContactsPage> call({required int page, String query = ''}) =>
      _repository.loadPage(page: page, query: query.trim());
}

class GetContact {
  const GetContact(this._repository);
  final ContactsRepository _repository;

  Future<Contact?> call(String id) => _repository.getContact(id);
}

/// Creates or updates a contact after validating it. Throws
/// [ValidationException] if the draft is invalid.
class SaveContact {
  const SaveContact(this._repository);
  final ContactsRepository _repository;

  Future<Contact> call(ContactDraft draft, {String? id}) {
    final errors = Validators.validateDraft(draft);
    if (errors.isNotEmpty) {
      throw ValidationException(errors);
    }
    final clean = ContactDraft(
      firstName: draft.firstName.trim(),
      lastName: draft.lastName.trim(),
      email: draft.email.trim(),
      phone: draft.phone.trim(),
      city: draft.city.trim(),
      company: draft.company.trim(),
    );
    return id == null
        ? _repository.createContact(clean)
        : _repository.updateContact(id, clean);
  }
}

class DeleteContact {
  const DeleteContact(this._repository);
  final ContactsRepository _repository;

  Future<void> call(String id) => _repository.deleteContact(id);
}

class ValidationException implements Exception {
  const ValidationException(this.errors);
  final Map<String, String> errors;

  @override
  String toString() => 'ValidationException($errors)';
}
