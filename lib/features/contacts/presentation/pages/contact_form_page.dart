import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/validators.dart';
import '../../domain/entities/contact.dart';
import '../cubit/contact_form_cubit.dart';
import '../widgets/state_views.dart';

/// Create and edit form. Fields are validated inline; Save is disabled while
/// a save is running so a double tap cannot submit twice.
class ContactFormPage extends StatefulWidget {
  const ContactFormPage({super.key});

  @override
  State<ContactFormPage> createState() => _ContactFormPageState();
}

class _ContactFormPageState extends State<ContactFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _city = TextEditingController();
  final _company = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    for (final c in [_firstName, _lastName, _email, _phone, _city, _company]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Contact? c) {
    if (_filled || c == null) return;
    _filled = true;
    _firstName.text = c.firstName;
    _lastName.text = c.lastName;
    _email.text = c.email;
    _phone.text = c.phone;
    _city.text = c.city;
    _company.text = c.company;
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    context.read<ContactFormCubit>().submit(
      ContactDraft(
        firstName: _firstName.text,
        lastName: _lastName.text,
        email: _email.text,
        phone: _phone.text,
        city: _city.text,
        company: _company.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ContactFormCubit, ContactFormState>(
      listenWhen: (a, b) =>
          a.status != b.status || a.errorMessage != b.errorMessage,
      listener: (context, state) {
        if (state.status == FormStatus.saved) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                state.isEditing ? 'Contact updated' : 'Contact created',
              ),
            ),
          );
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/');
          }
        } else if (state.errorMessage != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.errorMessage!)));
        }
      },
      builder: (context, state) {
        _fill(state.initial);
        final submitting = state.status == FormStatus.submitting;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              state.isEditing ||
                      context.read<ContactFormCubit>().contactId != null
                  ? 'Edit contact'
                  : 'New contact',
            ),
          ),
          body: switch (state.status) {
            FormStatus.loading => const Center(
              child: CircularProgressIndicator(),
            ),
            FormStatus.notFound => const StateView(
              icon: Icons.person_off_outlined,
              title: 'Contact not found',
              message: 'It may have been deleted.',
            ),
            _ => Form(
              key: _formKey,
              autovalidateMode: AutovalidateMode.onUserInteraction,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _field(
                    key: 'firstName',
                    controller: _firstName,
                    label: 'First name *',
                    validator: Validators.firstName,
                    serverError: state.fieldErrors['firstName'],
                    capitalization: TextCapitalization.words,
                  ),
                  _field(
                    key: 'lastName',
                    controller: _lastName,
                    label: 'Last name',
                    validator: Validators.lastName,
                    serverError: state.fieldErrors['lastName'],
                    capitalization: TextCapitalization.words,
                  ),
                  _field(
                    key: 'email',
                    controller: _email,
                    label: 'Email *',
                    validator: Validators.email,
                    serverError: state.fieldErrors['email'],
                    keyboard: TextInputType.emailAddress,
                  ),
                  _field(
                    key: 'phone',
                    controller: _phone,
                    label: 'Phone *',
                    validator: Validators.phone,
                    serverError: state.fieldErrors['phone'],
                    keyboard: TextInputType.phone,
                    formatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[0-9+\-\s().]'),
                      ),
                    ],
                  ),
                  _field(
                    key: 'city',
                    controller: _city,
                    label: 'City',
                    capitalization: TextCapitalization.words,
                  ),
                  _field(
                    key: 'company',
                    controller: _company,
                    label: 'Company',
                    action: TextInputAction.done,
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    key: const Key('save'),
                    onPressed: submitting ? null : _submit,
                    icon: submitting
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: Text(submitting ? 'Saving…' : 'Save'),
                  ),
                ],
              ),
            ),
          },
        );
      },
    );
  }

  Widget _field({
    required String key,
    required TextEditingController controller,
    required String label,
    String? Function(String?)? validator,
    String? serverError,
    TextInputType? keyboard,
    TextCapitalization capitalization = TextCapitalization.none,
    TextInputAction action = TextInputAction.next,
    List<TextInputFormatter>? formatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: Key('field-$key'),
        controller: controller,
        keyboardType: keyboard,
        textCapitalization: capitalization,
        textInputAction: action,
        inputFormatters: formatters,
        maxLength: 100,
        decoration: InputDecoration(
          counterText: '',
          labelText: label,
          border: const OutlineInputBorder(),
          errorText: serverError,
          errorMaxLines: 2,
        ),
        validator: validator,
        onFieldSubmitted: action == TextInputAction.done
            ? (_) => _submit()
            : null,
      ),
    );
  }
}
