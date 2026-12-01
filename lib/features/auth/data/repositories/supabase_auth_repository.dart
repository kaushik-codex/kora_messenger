import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/failures.dart';
import '../../domain/entities/auth_user.dart';
import '../../domain/repositories/auth_repository.dart';

/// Supabase-backed implementation of [AuthRepository].
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final sb.SupabaseClient _client;

  @override
  Stream<AuthEventKind> get authEvents {
    return _client.auth.onAuthStateChange.map((authState) {
      return switch (authState.event) {
        sb.AuthChangeEvent.signedIn => AuthEventKind.signedIn,
        sb.AuthChangeEvent.signedOut => AuthEventKind.signedOut,
        sb.AuthChangeEvent.tokenRefreshed => AuthEventKind.tokenRefreshed,
        sb.AuthChangeEvent.userUpdated => AuthEventKind.userUpdated,
        sb.AuthChangeEvent.passwordRecovery => AuthEventKind.passwordRecovery,
        _ => AuthEventKind.userUpdated,
      };
    });
  }

  @override
  Future<AuthUser?> getCurrentUser() async {
    try {
      final session = _client.auth.currentSession;
      final user = session?.user ?? _client.auth.currentUser;
      if (user == null) return null;

      return await _hydrateUser(user);
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to load active session.');
    }
  }

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    try {
      final response = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: AppConstants.authCallbackUrl,
        data: {'display_name': displayName.trim()},
      );

      final user = response.user;
      if (user == null) {
        throw const AuthFailure('Registration did not return a user account.');
      }

      // Supabase returns an empty identities list when the email already exists
      // and email confirmation enumeration protection is active.
      if (user.identities != null && user.identities!.isEmpty) {
        throw const AuthFailure(
          'An account with this email already exists. Try signing in instead.',
          code: 'user_already_exists',
        );
      }

      return AuthUser(
        id: user.id,
        email: user.email ?? email.trim(),
        emailConfirmed: user.emailConfirmedAt != null,
        displayName: displayName.trim(),
      );
    } on AuthFailure {
      rethrow;
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Unable to register account.');
    }
  }

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw const AuthFailure('Sign-in failed. Please try again.');
      }
      return await _hydrateUser(user);
    } on AuthFailure {
      rethrow;
    } on sb.AuthException catch (e) {
      throw AuthFailure(_friendlyAuthMessage(e), code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Unable to sign in right now.');
    }
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    try {
      await _client.auth.resend(
        type: sb.OtpType.signup,
        email: email.trim(),
        emailRedirectTo: AppConstants.authCallbackUrl,
      );
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to resend verification email.');
    }
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    try {
      await _client.auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: AppConstants.authCallbackUrl,
      );
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to send password reset email.');
    }
  }

  @override
  Future<void> updatePassword({required String newPassword}) async {
    try {
      await _client.auth.updateUser(
        sb.UserAttributes(password: newPassword),
      );
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to update password.');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } on sb.AuthException catch (e) {
      throw AuthFailure(e.message, code: e.statusCode);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to sign out cleanly.');
    }
  }

  @override
  Future<void> deleteAccount() async {
    try {
      final response = await _client.functions.invoke('delete-account');
      if (response.status >= 400) {
        final data = response.data;
        final message = data is Map<String, dynamic> && data['error'] is String
            ? data['error'] as String
            : 'Account deletion failed on server.';
        throw AuthFailure(message);
      }
      await _client.auth.signOut();
    } on AuthFailure {
      rethrow;
    } on sb.FunctionException catch (e) {
      throw AuthFailure(
        'Account deletion service unavailable (${e.status}). Ensure the delete-account Edge Function is deployed.',
      );
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Unable to delete account right now.');
    }
  }

  Future<AuthUser> _hydrateUser(sb.User user) async {
    final confirmed = user.emailConfirmedAt != null;
    if (!confirmed) {
      return AuthUser(
        id: user.id,
        email: user.email ?? '',
        emailConfirmed: false,
        displayName:
            (user.userMetadata?['display_name'] as String?)?.trim() ?? '',
      );
    }

    try {
      final profile = await _client
          .from('profiles')
          .select('username, display_name')
          .eq('id', user.id)
          .maybeSingle();

      return AuthUser(
        id: user.id,
        email: user.email ?? '',
        emailConfirmed: true,
        username: profile?['username'] as String?,
        displayName: (profile?['display_name'] as String?) ??
            (user.userMetadata?['display_name'] as String?) ??
            '',
      );
    } on sb.PostgrestException {
      // Allow user to proceed to username/profile recovery if table isn't migrated yet.
      return AuthUser(
        id: user.id,
        email: user.email ?? '',
        emailConfirmed: true,
        displayName:
            (user.userMetadata?['display_name'] as String?)?.trim() ?? '',
      );
    }
  }

  String _friendlyAuthMessage(sb.AuthException exception) {
    final normalized = exception.message.toLowerCase();
    if (normalized.contains('email not confirmed')) {
      return 'Please verify your email address before signing in.';
    }
    if (normalized.contains('invalid login credentials')) {
      return 'Incorrect email or password.';
    }
    return exception.message;
  }
}
