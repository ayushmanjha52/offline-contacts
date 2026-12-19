import 'package:equatable/equatable.dart';

enum OperationType {
  create,
  update,
  delete;

  static OperationType fromName(String name) =>
      OperationType.values.firstWhere((t) => t.name == name);
}

/// One queued mutation waiting to be sent to the server.
///
/// The queue holds at most one operation per contact: new edits are folded
/// into the existing operation (see `ContactsRepositoryImpl`).
class PendingOperation extends Equatable {
  const PendingOperation({
    required this.contactId,
    required this.type,
    required this.createdAt,
    this.id,
    this.attempts = 0,
    this.nextAttemptAt,
    this.lastError,
  });

  final int? id;
  final String contactId;
  final OperationType type;
  final int attempts;
  final DateTime createdAt;
  final DateTime? nextAttemptAt;
  final String? lastError;

  bool isDue(DateTime now) =>
      nextAttemptAt == null || !nextAttemptAt!.isAfter(now);

  PendingOperation copyWith({
    int? id,
    OperationType? type,
    int? attempts,
    DateTime? nextAttemptAt,
    bool clearNextAttempt = false,
    String? lastError,
  }) {
    return PendingOperation(
      id: id ?? this.id,
      contactId: contactId,
      type: type ?? this.type,
      createdAt: createdAt,
      attempts: attempts ?? this.attempts,
      nextAttemptAt: clearNextAttempt
          ? null
          : (nextAttemptAt ?? this.nextAttemptAt),
      lastError: lastError ?? this.lastError,
    );
  }

  @override
  List<Object?> get props => [
    id,
    contactId,
    type,
    attempts,
    createdAt,
    nextAttemptAt,
    lastError,
  ];
}
