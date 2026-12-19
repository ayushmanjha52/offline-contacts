import '../../domain/entities/contact.dart';

/// Converts contacts to and from the API's JSON and the local database rows.
class ContactModel {
  const ContactModel._();

  static String localIdForRemote(int remoteId) => 'r$remoteId';

  static String _str(Object? v) => v == null ? '' : v.toString().trim();

  /// Parses one user from https://dummyjson.com/users. Missing or null fields
  /// become empty strings instead of throwing.
  static Contact fromApi(Map<String, dynamic> json, {DateTime? now}) {
    final remoteId = (json['id'] as num).toInt();
    final address = json['address'];
    final company = json['company'];
    return Contact(
      id: localIdForRemote(remoteId),
      remoteId: remoteId,
      firstName: _str(json['firstName']),
      lastName: _str(json['lastName']),
      email: _str(json['email']),
      phone: _str(json['phone']),
      image: _str(json['image']),
      city: address is Map ? _str(address['city']) : '',
      company: company is Map ? _str(company['name']) : '',
      updatedAt: now ?? DateTime.now(),
    );
  }

  /// Body sent to POST /users/add and PUT /users/{id}.
  static Map<String, dynamic> toApi(Contact c) => {
    'firstName': c.firstName,
    'lastName': c.lastName,
    'email': c.email,
    'phone': c.phone,
    'address': {'city': c.city},
    'company': {'name': c.company},
  };

  static Map<String, Object?> toRow(
    Contact c, {
    bool deleted = false,
    bool editedLocally = false,
  }) => {
    'id': c.id,
    'remote_id': c.remoteId,
    'first_name': c.firstName,
    'last_name': c.lastName,
    'email': c.email,
    'phone': c.phone,
    'image': c.image,
    'city': c.city,
    'company': c.company,
    'sync_status': c.syncStatus.name,
    'last_error': c.lastError,
    'is_deleted': deleted ? 1 : 0,
    'edited_locally': editedLocally ? 1 : 0,
    'updated_at': c.updatedAt.millisecondsSinceEpoch,
    'search_text': '${c.firstName} ${c.lastName} ${c.email}'.toLowerCase(),
  };

  static Contact fromRow(Map<String, Object?> row) => Contact(
    id: row['id']! as String,
    remoteId: row['remote_id'] as int?,
    firstName: (row['first_name'] as String?) ?? '',
    lastName: (row['last_name'] as String?) ?? '',
    email: (row['email'] as String?) ?? '',
    phone: (row['phone'] as String?) ?? '',
    image: (row['image'] as String?) ?? '',
    city: (row['city'] as String?) ?? '',
    company: (row['company'] as String?) ?? '',
    syncStatus: SyncStatus.fromName(row['sync_status'] as String?),
    lastError: row['last_error'] as String?,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      (row['updated_at'] as int?) ?? 0,
    ),
  );
}
