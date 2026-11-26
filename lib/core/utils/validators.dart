import '../constants/app_constants.dart';

/// Shared input validators used across forms and domain use cases.
abstract final class AppValidators {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$',
  );

  static final RegExp _usernameRegex = RegExp(r'^[a-zA-Z0-9._]+$');

  static final RegExp _consecutiveSymbolsRegex = RegExp(r'[._]{2,}');

  /// Validates an email address without exposing it publicly.
  static String? email(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Email address is required.';
    }
    if (!_emailRegex.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  /// Validates password strength for registration.
  static String? password(String? value) {
    final raw = value ?? '';
    if (raw.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    if (!raw.contains(RegExp(r'[A-Za-z]')) || !raw.contains(RegExp(r'\d'))) {
      return 'Include at least one letter and one number.';
    }
    return null;
  }

  /// Validates Instagram-style public @handles.
  static String? username(String? value) {
    final normalized = normalizeHandle(value ?? '');
    if (normalized.length < AppConstants.minUsernameLength ||
        normalized.length > AppConstants.maxUsernameLength) {
      return 'Handle must be ${AppConstants.minUsernameLength}–'
          '${AppConstants.maxUsernameLength} characters.';
    }
    if (!_usernameRegex.hasMatch(normalized)) {
      return 'Use only letters, numbers, periods, or underscores.';
    }
    if (normalized.startsWith('.') ||
        normalized.endsWith('.') ||
        normalized.startsWith('_') ||
        normalized.endsWith('_')) {
      return 'Handle cannot start or end with a period or underscore.';
    }
    if (_consecutiveSymbolsRegex.hasMatch(normalized)) {
      return 'Handle cannot contain consecutive periods or underscores.';
    }
    return null;
  }

  /// Strips leading `@` and whitespace from a handle input.
  static String normalizeHandle(String raw) {
    final trimmed = raw.trim();
    return trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
  }
}
