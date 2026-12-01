import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/core/error/failures.dart';
import 'package:kora/features/auth/domain/entities/auth_user.dart';
import 'package:kora/features/auth/domain/repositories/auth_repository.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';

class MockAuthRepository implements AuthRepository {
  final StreamController<AuthEventKind> _events =
      StreamController<AuthEventKind>.broadcast();

  AuthUser? currentUser;
  bool throwOnSignIn = false;
  int resendCount = 0;
  int resetCount = 0;
  bool deleted = false;

  @override
  Stream<AuthEventKind> get authEvents => _events.stream;

  void emitEvent(AuthEventKind event) => _events.add(event);

  @override
  Future<AuthUser?> getCurrentUser() async => currentUser;

  @override
  Future<AuthUser> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    currentUser = AuthUser(
      id: 'user-1',
      email: email.trim(),
      emailConfirmed: false,
      displayName: displayName.trim(),
    );
    return currentUser!;
  }

  @override
  Future<AuthUser> signIn({
    required String email,
    required String password,
  }) async {
    if (throwOnSignIn) {
      throw const AuthFailure('Incorrect email or password.');
    }
    currentUser = AuthUser(
      id: 'user-1',
      email: email.trim(),
      emailConfirmed: true,
      displayName: 'Kaushik',
    );
    return currentUser!;
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    resendCount++;
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    resetCount++;
  }

  @override
  Future<void> updatePassword({required String newPassword}) async {}

  @override
  Future<void> signOut() async {
    currentUser = null;
  }

  @override
  Future<void> deleteAccount() async {
    deleted = true;
    currentUser = null;
  }

  void dispose() {
    _events.close();
  }
}

void main() {
  group('AuthController (mocked AuthRepository)', () {
    late MockAuthRepository repo;
    late ProviderContainer container;

    setUp(() {
      repo = MockAuthRepository();
      container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
    });

    tearDown(() {
      container.dispose();
      repo.dispose();
    });

    test('transitions through unauthenticated, emailUnverified, needsUsername, and delete',
        () async {
      final controller = container.read(authControllerProvider.notifier);

      await controller.initialize();
      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.unauthenticated,
      );

      final signedUp = await controller.signUp(
        email: 'kaushik@example.com',
        password: 'KoraPass1',
        displayName: 'Kaushik Kalyan',
      );
      expect(signedUp, isTrue);
      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.emailUnverified,
      );

      await controller.resendVerificationEmail();
      expect(repo.resendCount, 1);

      repo.currentUser = repo.currentUser!.copyWith(emailConfirmed: true);
      await controller.refreshSession();
      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.needsUsername,
      );

      final deleted = await controller.deleteAccount();
      expect(deleted, isTrue);
      expect(repo.deleted, isTrue);
      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.unauthenticated,
      );
    });

    test('routes to passwordRecovery when recovery event arrives', () async {
      final controller = container.read(authControllerProvider.notifier);
      await controller.initialize();

      repo.emitEvent(AuthEventKind.passwordRecovery);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.passwordRecovery,
      );
    });
  });
}
