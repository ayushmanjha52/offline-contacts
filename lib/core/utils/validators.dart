import '../../features/contacts/domain/entities/contact.dart';

/// Form validation shared by the form widgets and the SaveContact use case.
/// Each validator returns an error message, or null when the value is valid.
class Validators {
  const Validators._();

  static final RegExp _email = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$",
  );

  static String? firstName(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'First name is required';
    if (v.length > 60) return 'Keep it under 60 characters';
    return null;
  }

  static String? lastName(String? value) {
    final v = value?.trim() ?? '';
    if (v.length > 60) return 'Keep it under 60 characters';
    return null;
  }

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Email is required';
    if (!_email.hasMatch(v)) return 'Enter a valid email address';
    return null;
  }

  /// Accepts digits with optional leading +, spaces, dashes, dots and
  /// brackets, e.g. "+91 98765 43210" or "(555) 123-4567". Requires 7–15
  /// digits (the E.164 limit).
  static String? phone(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Phone is required';
    if (!RegExp(r'^\+?[0-9\s\-().]+$').hasMatch(v)) {
      return 'Use digits, spaces, +, - or brackets only';
    }
    final digits = v.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter 7 to 15 digits';
    }
    return null;
  }

  static Map<String, String> validateDraft(ContactDraft d) {
    final errors = <String, String>{};
    void check(String field, String? error) {
      if (error != null) errors[field] = error;
    }

    check('firstName', firstName(d.firstName));
    check('lastName', lastName(d.lastName));
    check('email', email(d.email));
    check('phone', phone(d.phone));
    return errors;
  }
}
