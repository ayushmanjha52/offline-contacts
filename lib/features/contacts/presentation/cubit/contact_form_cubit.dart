import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/contact.dart';
import '../../domain/usecases/contact_usecases.dart';

enum FormStatus { loading, editing, submitting, saved, notFound }

class ContactFormState extends Equatable {
  const ContactFormState({
    this.status = FormStatus.loading,
    this.initial,
    this.saved,
    this.fieldErrors = const {},
    this.errorMessage,
  });

  final FormStatus status;

  /// The contact being edited, or null when creating.
  final Contact? initial;
  final Contact? saved;
  final Map<String, String> fieldErrors;
  final String? errorMessage;

  bool get isEditing => initial != null;

  ContactFormState copyWith({
    FormStatus? status,
    Contact? initial,
    Contact? saved,
    Map<String, String>? fieldErrors,
    String? errorMessage,
    bool clearError = false,
  }) => ContactFormState(
    status: status ?? this.status,
    initial: initial ?? this.initial,
    saved: saved ?? this.saved,
    fieldErrors: fieldErrors ?? this.fieldErrors,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );

  @override
  List<Object?> get props => [
    status,
    initial,
    saved,
    fieldErrors,
    errorMessage,
  ];
}

class ContactFormCubit extends Cubit<ContactFormState> {
  ContactFormCubit({
    required SaveContact saveContact,
    required GetContact getContact,
    this.contactId,
  }) : _save = saveContact,
       _get = getContact,
       super(
         ContactFormState(
           status: contactId == null ? FormStatus.editing : FormStatus.loading,
         ),
       );

  final SaveContact _save;
  final GetContact _get;
  final String? contactId;

  Future<void> load() async {
    final id = contactId;
    if (id == null) return;
    final contact = await _get(id);
    if (isClosed) return;
    emit(
      contact == null
          ? state.copyWith(status: FormStatus.notFound)
          : state.copyWith(status: FormStatus.editing, initial: contact),
    );
  }

  /// Saves the draft. A second tap while a save is in progress is ignored,
  /// so a double-tap on Save never creates two contacts.
  Future<void> submit(ContactDraft draft) async {
    if (state.status != FormStatus.editing) return;
    emit(
      state.copyWith(
        status: FormStatus.submitting,
        fieldErrors: const {},
        clearError: true,
      ),
    );
    try {
      final saved = await _save(draft, id: contactId);
      if (isClosed) return;
      emit(state.copyWith(status: FormStatus.saved, saved: saved));
    } on ValidationException catch (e) {
      if (isClosed) return;
      emit(state.copyWith(status: FormStatus.editing, fieldErrors: e.errors));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: FormStatus.editing,
          errorMessage: 'Could not save: $e',
        ),
      );
    }
  }
}
