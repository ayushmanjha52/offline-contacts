import 'package:equatable/equatable.dart';

import 'contact.dart';

/// One page of contacts read from the local database.
class ContactsPage extends Equatable {
  const ContactsPage({
    required this.contacts,
    required this.hasMore,
    this.fromCacheOnly = false,
    this.remoteError,
  });

  final List<Contact> contacts;
  final bool hasMore;

  /// True when the network could not be reached and the page came only from
  /// the local database.
  final bool fromCacheOnly;

  /// Set when the network was tried and failed (timeout, server error).
  final String? remoteError;

  @override
  List<Object?> get props => [contacts, hasMore, fromCacheOnly, remoteError];
}
