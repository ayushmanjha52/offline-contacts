import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/contact.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../../domain/usecases/contact_usecases.dart';

enum DetailStatus { loading, loaded, notFound, deleted }

class ContactDetailState extends Equatable {
  const ContactDetailState({this.status = DetailStatus.loading, this.contact});

  final DetailStatus status;
  final Contact? contact;

  @override
  List<Object?> get props => [status, contact];
}

/// Shows one contact and re-reads it when local data changes (e.g. the sync
/// engine marks it as synced).
class ContactDetailCubit extends Cubit<ContactDetailState> {
  ContactDetailCubit({
    required this.contactId,
    required GetContact getContact,
    required DeleteContact deleteContact,
    required ContactsRepository repository,
  }) : _get = getContact,
       _delete = deleteContact,
       _repository = repository,
       super(const ContactDetailState());

  final String contactId;
  final GetContact _get;
  final DeleteContact _delete;
  final ContactsRepository _repository;
  StreamSubscription<void>? _sub;

  Future<void> start() async {
    _sub = _repository.changes.listen((_) => _load());
    await _load();
  }

  Future<void> _load() async {
    if (state.status == DetailStatus.deleted) return;
    final contact = await _get(contactId);
    if (isClosed) return;
    emit(
      ContactDetailState(
        status: contact == null ? DetailStatus.notFound : DetailStatus.loaded,
        contact: contact,
      ),
    );
  }

  Future<void> delete() async {
    emit(
      ContactDetailState(status: DetailStatus.deleted, contact: state.contact),
    );
    await _delete(contactId);
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
