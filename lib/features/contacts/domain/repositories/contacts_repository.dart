import '../entities/contact.dart';
import '../entities/contacts_page.dart';

/// The only way the presentation layer touches contact data.
///
/// Every read comes from the local database. When the device is online the
/// repository first refreshes the requested page from the API into the local
/// database, then reads it back, so the UI never renders network data
/// directly.
abstract interface class ContactsRepository {
  /// Number of contacts per page.
  static const int pageSize = 20;

  /// Loads page [page] (0-based), optionally filtered by [query]
  /// (matched against name and email).
  Future<ContactsPage> loadPage({required int page, String query = ''});

  /// Reads the first [limit] contacts from the local database only (no
  /// network). Used to re-render after a local change or a sync.
  Future<List<Contact>> readLocal({required int limit, String query = ''});

  Future<Contact?> getContact(String id);

  Future<Contact> createContact(ContactDraft draft);

  Future<Contact> updateContact(String id, ContactDraft draft);

  Future<void> deleteContact(String id);

  /// Puts failed or backed-off changes back in the queue and syncs now.
  Future<void> retrySync();

  /// Number of contacts with changes that have not reached the server yet.
  Future<int> pendingCount();

  /// Emits whenever local data changed (a mutation or a sync result), so
  /// screens can re-read.
  Stream<void> get changes;
}
