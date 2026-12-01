import '../entities/auth_user.dart';

/// Contract for authentication, session persistence, and account lifecycle.
abstract interface class AuthRepository {
  /// Emits high-level authentication state transitions.
  Stream<AuthEventKind> get authEvents;

  /// Returns the currently authenticated user and profile handle if available.
  Future<AuthUser?> getCurrentUser();

  /// Creates a new user account and triggers email confirmation.
  Future<AuthUser> signUp({
    required String email,
    required String password,
    required String displayName,
  });

  /// Signs in an existing user with email and password.
  Future<AuthUser> signIn({
    required String email,
    required String password,
  });

  /// Resends the email confirmation link for unverified accounts.
  Future<void> resendVerificationEmail({required String email});

  /// Sends a password reset link pointing to the app callback URI.
  Future<void> sendPasswordResetEmail({required String email});

  /// Updates the password for the active authenticated or recovery session.
  Future<void> updatePassword({required String newPassword});

  /// Signs out of the current session and clears local auth persistence.
  Future<void> signOut();

  /// Permanently deletes the current user's account via server-side Edge Function.
  Future<void> deleteAccount();
}
