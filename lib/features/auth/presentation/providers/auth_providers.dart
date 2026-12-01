import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../data/repositories/supabase_auth_repository.dart';
import '../../domain/entities/auth_user.dart';
import '../../domain/repositories/auth_repository.dart';

enum AuthSessionStatus {
  initializing,
  unauthenticated,
  emailUnverified,
  needsUsername,
  passwordRecovery,
  authenticated,
}

class AuthControllerState {
  const AuthControllerState({
    required this.status,
    this.user,
    this.pendingVerificationEmail,
    this.isBusy = false,
    this.errorMessage,
    this.infoMessage,
  });

  final AuthSessionStatus status;
  final AuthUser? user;
  final String? pendingVerificationEmail;
  final bool isBusy;
  final String? errorMessage;
  final String? infoMessage;

  AuthControllerState copyWith({
    AuthSessionStatus? status,
    AuthUser? user,
    bool clearUser = false,
    String? pendingVerificationEmail,
    bool clearPendingEmail = false,
    bool? isBusy,
    String? errorMessage,
    bool clearError = false,
    String? infoMessage,
    bool clearInfo = false,
  }) {
    return AuthControllerState(
      status: status ?? this.status,
      user: clearUser ? null : (user ?? this.user),
      pendingVerificationEmail: clearPendingEmail
          ? null
          : (pendingVerificationEmail ?? this.pendingVerificationEmail),
      isBusy: isBusy ?? this.isBusy,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
    );
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.hasSupabaseConfig) {
    return _MissingConfigAuthRepository();
  }
  return SupabaseAuthRepository(sb.Supabase.instance.client);
});

class AuthController extends Notifier<AuthControllerState> {
  StreamSubscription<AuthEventKind>? _authSubscription;

  @override
  AuthControllerState build() {
    final repo = ref.watch(authRepositoryProvider);
    _authSubscription?.cancel();
    _authSubscription = repo.authEvents.listen(_handleAuthEvent);
    ref.onDispose(() => _authSubscription?.cancel());

    return const AuthControllerState(status: AuthSessionStatus.initializing);
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> initialize() async {
    if (state.status != AuthSessionStatus.initializing) return;
    await refreshSession();
  }

  Future<void> refreshSession() async {
    try {
      final user = await _repo.getCurrentUser();
      if (user == null) {
        state = const AuthControllerState(
          status: AuthSessionStatus.unauthenticated,
        );
        return;
      }
      if (!user.emailConfirmed) {
        state = AuthControllerState(
          status: AuthSessionStatus.emailUnverified,
          user: user,
          pendingVerificationEmail: user.email,
        );
        return;
      }
      state = AuthControllerState(
        status: user.hasUsername
            ? AuthSessionStatus.authenticated
            : AuthSessionStatus.needsUsername,
        user: user,
      );
    } on Failure catch (f) {
      state = AuthControllerState(
        status: AuthSessionStatus.unauthenticated,
        errorMessage: f.message,
      );
    }
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      final user = await _repo.signUp(
        email: email,
        password: password,
        displayName: displayName,
      );
      if (!user.emailConfirmed) {
        state = AuthControllerState(
          status: AuthSessionStatus.emailUnverified,
          user: user,
          pendingVerificationEmail: user.email,
          infoMessage:
              'Verification email sent to ${user.email}. Confirm it to continue.',
        );
      } else {
        state = AuthControllerState(
          status: user.hasUsername
              ? AuthSessionStatus.authenticated
              : AuthSessionStatus.needsUsername,
          user: user,
        );
      }
      return true;
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
      return false;
    }
  }

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      final user = await _repo.signIn(email: email, password: password);
      if (!user.emailConfirmed) {
        state = AuthControllerState(
          status: AuthSessionStatus.emailUnverified,
          user: user,
          pendingVerificationEmail: user.email,
        );
      } else {
        state = AuthControllerState(
          status: user.hasUsername
              ? AuthSessionStatus.authenticated
              : AuthSessionStatus.needsUsername,
          user: user,
        );
      }
      return true;
    } on Failure catch (f) {
      if (f.message.toLowerCase().contains('verify your email')) {
        state = AuthControllerState(
          status: AuthSessionStatus.emailUnverified,
          pendingVerificationEmail: email.trim(),
          errorMessage: f.message,
        );
      } else {
        state = state.copyWith(isBusy: false, errorMessage: f.message);
      }
      return false;
    }
  }

  Future<void> resendVerificationEmail() async {
    final email = state.pendingVerificationEmail ?? state.user?.email;
    if (email == null || email.isEmpty) return;

    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      await _repo.resendVerificationEmail(email: email);
      state = state.copyWith(
        isBusy: false,
        infoMessage: 'A fresh verification link was sent to $email.',
      );
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
    }
  }

  Future<bool> sendPasswordResetEmail({required String email}) async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      await _repo.sendPasswordResetEmail(email: email);
      state = state.copyWith(
        isBusy: false,
        infoMessage: 'Password reset link sent to ${email.trim()}.',
      );
      return true;
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
      return false;
    }
  }

  Future<bool> updatePassword({required String newPassword}) async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      await _repo.updatePassword(newPassword: newPassword);
      await refreshSession();
      state = state.copyWith(
        isBusy: false,
        infoMessage: 'Password updated successfully.',
      );
      return true;
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
      return false;
    }
  }

  Future<void> signOut() async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      await _repo.signOut();
      state = const AuthControllerState(
        status: AuthSessionStatus.unauthenticated,
      );
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
    }
  }

  Future<bool> deleteAccount() async {
    state = state.copyWith(isBusy: true, clearError: true, clearInfo: true);
    try {
      await _repo.deleteAccount();
      state = const AuthControllerState(
        status: AuthSessionStatus.unauthenticated,
        infoMessage: 'Your account has been permanently deleted.',
      );
      return true;
    } on Failure catch (f) {
      state = state.copyWith(isBusy: false, errorMessage: f.message);
      return false;
    }
  }

  /// Temporary Phase 2 bridge until Phase 3 wires PostgreSQL handle reservation.
  void setLocalUsernamePreview(String handle) {
    final current = state.user;
    if (current == null) return;
    state = AuthControllerState(
      status: AuthSessionStatus.authenticated,
      user: current.copyWith(username: handle),
    );
  }

  void clearMessages() {
    state = state.copyWith(clearError: true, clearInfo: true);
  }

  Future<void> _handleAuthEvent(AuthEventKind event) async {
    switch (event) {
      case AuthEventKind.passwordRecovery:
        state = state.copyWith(
          status: AuthSessionStatus.passwordRecovery,
          clearError: true,
        );
      case AuthEventKind.signedOut:
        state = const AuthControllerState(
          status: AuthSessionStatus.unauthenticated,
        );
      case AuthEventKind.signedIn:
      case AuthEventKind.tokenRefreshed:
      case AuthEventKind.userUpdated:
        if (state.status != AuthSessionStatus.passwordRecovery) {
          await refreshSession();
        }
    }
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthControllerState>(
  AuthController.new,
);

class _MissingConfigAuthRepository implements AuthRepository {
  static const _failure = AuthFailure(
    'Supabase config missing. Run with --dart-define-from-file=env.json.',
  );

  @override
  Stream<AuthEventKind> get authEvents => const Stream.empty();

  @override
  Future<AuthUser?> getCurrentUser() async => null;

  @override
  Future<void> deleteAccount() => Future.error(_failure);

  @override
  Future<void> resendVerificationEmail({required String email}) =>
      Future.error(_failure);

  @override
  Future<void> sendPasswordResetEmail({required String email}) =>
      Future.error(_failure);

  @override
  Future<AuthUser> signIn({required String email, required String password}) =>
      Future.error(_failure);

  @override
  Future<void> signOut() async {}

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) =>
      Future.error(_failure);

  @override
  Future<void> updatePassword({required String newPassword}) =>
      Future.error(_failure);
}
