import 'package:equatable/equatable.dart';

/// Where a contact stands relative to the server.
enum SyncStatus {
  synced,
  pending,
  failed;

  static SyncStatus fromName(String? name) => SyncStatus.values.firstWhere(
    (s) => s.name == name,
    orElse: () => SyncStatus.synced,
  );
}

/// A contact as the app sees it. The local database is the source of truth,
/// so every field here is what is stored on the device.
///
/// [id] is the local primary key. Contacts fetched from the API use
/// `r<remoteId>`; contacts created on the device use `l<timestamp>` until the
/// server has acknowledged them.
class Contact extends Equatable {
  const Contact({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.phone,
    required this.updatedAt,
    this.remoteId,
    this.image = '',
    this.city = '',
    this.company = '',
    this.syncStatus = SyncStatus.synced,
    this.lastError,
  });

  final String id;
  final int? remoteId;
  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String image;
  final String city;
  final String company;
  final SyncStatus syncStatus;
  final String? lastError;
  final DateTime updatedAt;

  String get fullName {
    final name = '$firstName $lastName'.trim();
    return name.isEmpty ? 'Unnamed contact' : name;
  }

  String get initials {
    final parts = [
      firstName,
      lastName,
    ].where((p) => p.trim().isNotEmpty).map((p) => p.trim()[0].toUpperCase());
    final value = parts.join();
    return value.isEmpty ? '?' : value;
  }

  bool get isLocalOnly => remoteId == null;

  Contact copyWith({
    String? id,
    int? remoteId,
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
    String? image,
    String? city,
    String? company,
    SyncStatus? syncStatus,
    String? lastError,
    bool clearError = false,
    DateTime? updatedAt,
  }) {
    return Contact(
      id: id ?? this.id,
      remoteId: remoteId ?? this.remoteId,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      image: image ?? this.image,
      city: city ?? this.city,
      company: company ?? this.company,
      syncStatus: syncStatus ?? this.syncStatus,
      lastError: clearError ? null : (lastError ?? this.lastError),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    remoteId,
    firstName,
    lastName,
    email,
    phone,
    image,
    city,
    company,
    syncStatus,
    lastError,
    updatedAt,
  ];
}

/// The editable fields of a contact, as entered in the form.
class ContactDraft extends Equatable {
  const ContactDraft({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.phone,
    this.city = '',
    this.company = '',
  });

  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String city;
  final String company;

  factory ContactDraft.fromContact(Contact c) => ContactDraft(
    firstName: c.firstName,
    lastName: c.lastName,
    email: c.email,
    phone: c.phone,
    city: c.city,
    company: c.company,
  );

  @override
  List<Object?> get props => [firstName, lastName, email, phone, city, company];
}
