import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/core/error/failures.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/profile/domain/entities/user_profile.dart';
import 'package:kora/features/profile/domain/repositories/profile_repository.dart';
import 'package:kora/features/profile/presentation/providers/profile_providers.dart';

import 'auth_controller_test.dart';

class MockProfileRepository implements ProfileRepository {
  UserProfile myProfile = const UserProfile(
    id: 'user-1',
    displayName: 'Kaushik Kalyan',
  );

  final List<UserProfile> directory = [
    const UserProfile(
      id: 'user-2',
      username: 'ananya',
      displayName: 'Ananya Rao',
      bio: 'Distributed systems',
    ),
    const UserProfile(
      id: 'user-3',
      username: 'dev.rohan',
      displayName: 'Rohan Mehta',
      bio: 'Flutter & WebRTC',
    ),
  ];

  final Set<String> takenLower = {'taken_handle', 'ananya', 'dev.rohan'};
  final List<BlockedUserEntry> blocked = [
    BlockedUserEntry(
      userId: 'user-9',
      username: 'spammer',
      displayName: 'Spam Bot',
      blockedAt: DateTime.utc(2026, 11, 20),
    ),
  ];

  @override
  Future<UsernameAvailability> checkUsernameAvailable(String username) async {
    final normalized = username.replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    if (takenLower.contains(normalized)) {
      return UsernameAvailability(
        available: false,
        normalized: normalized,
        reason: '@$normalized is already taken.',
      );
    }
    return UsernameAvailability(available: true, normalized: normalized);
  }

  @override
  Future<UserProfile> reserveUsername(String username) async {
    final normalized = username.replaceFirst(RegExp(r'^@+'), '');
    if (takenLower.contains(normalized.toLowerCase())) {
      throw ValidationFailure('@$normalized is already taken.');
    }
    myProfile = myProfile.copyWith(
      username: normalized,
      usernameChangedAt: DateTime.now().toUtc(),
    );
    return myProfile;
  }

  @override
  Future<UserProfile?> getMyProfile() async => myProfile;

  @override
  Future<UserProfile?> getProfileByHandle(String handle) async {
    final lower = handle.toLowerCase();
    if (myProfile.username?.toLowerCase() == lower) return myProfile;
    for (final item in directory) {
      if (item.username?.toLowerCase() == lower) return item;
    }
    return null;
  }

  @override
  Future<List<UserProfile>> discoverProfiles({
    int limit = 25,
    int offset = 0,
  }) async {
    final blockedIds = blocked.map((b) => b.userId).toSet();
    return directory.where((p) => !blockedIds.contains(p.id)).toList();
  }

  @override
  Future<List<UserProfile>> searchProfiles(
    String query, {
    int limit = 25,
  }) async {
    final q = query.replaceFirst(RegExp(r'^@+'), '').toLowerCase();
    return directory
        .where(
          (p) =>
              (p.username?.toLowerCase().contains(q) ?? false) ||
              p.displayName.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<UserProfile> updateProfile({
    required String displayName,
    required String bio,
  }) async {
    myProfile = myProfile.copyWith(displayName: displayName, bio: bio);
    return myProfile;
  }

  @override
  Future<String> uploadAvatar({
    required List<int> bytes,
    required String fileExtension,
  }) async {
    const url = 'https://example.com/avatar.jpg';
    myProfile = myProfile.copyWith(avatarUrl: url);
    return url;
  }

  @override
  Future<List<BlockedUserEntry>> getBlockedUsers() async => List.of(blocked);

  @override
  Future<bool> isUserBlocked(String userId) async =>
      blocked.any((b) => b.userId == userId);

  @override
  Future<void> blockUser(String userId) async {
    blocked.add(
      BlockedUserEntry(userId: userId, blockedAt: DateTime.now().toUtc()),
    );
  }

  @override
  Future<void> unblockUser(String userId) async {
    blocked.removeWhere((b) => b.userId == userId);
  }

  @override
  Future<void> reportUser({
    required String userId,
    required String reason,
    String details = '',
  }) async {}
}

void main() {
  group('UserProfile domain helpers', () {
    test('enforces 14-day username change cooldown and formats share URL', () {
      final changedAt = DateTime.utc(2026, 12, 1);
      final profile = UserProfile(
        id: 'u1',
        username: 'kaushik',
        displayName: 'Kaushik Kalyan',
        usernameChangedAt: changedAt,
      );

      expect(profile.shareableProfileUrl('kora.app'), 'https://kora.app/u/kaushik');
      expect(profile.canChangeUsernameAt(DateTime.utc(2026, 12, 5)), isFalse);
      expect(profile.daysUntilUsernameChange(DateTime.utc(2026, 12, 5)), 10);
      expect(profile.canChangeUsernameAt(DateTime.utc(2026, 12, 16)), isTrue);
    });
  });

  group('Profile providers (mocked ProfileRepository)', () {
    late MockAuthRepository authRepo;
    late MockProfileRepository profileRepo;
    late ProviderContainer container;

    setUp(() {
      authRepo = MockAuthRepository();
      profileRepo = MockProfileRepository();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          profileRepositoryProvider.overrideWithValue(profileRepo),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      authRepo.dispose();
    });

    test('reserveUsername checks uniqueness and promotes session to authenticated',
        () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final profileNotifier = container.read(myProfileProvider.notifier);
      await expectLater(
        profileNotifier.reserveUsername('ANANYA'),
        throwsA(isA<ValidationFailure>()),
      );

      final reserved = await profileNotifier.reserveUsername('kaushik');
      expect(reserved.username, 'kaushik');
      expect(
        container.read(authControllerProvider).status,
        AuthSessionStatus.authenticated,
      );
    });

    test('debounced availability check and search work as expected', () async {
      final checkController =
          container.read(usernameCheckControllerProvider.notifier);
      checkController.onInputChanged('ananya');
      await Future<void>.delayed(const Duration(milliseconds: 420));
      expect(
        container.read(usernameCheckControllerProvider).availability?.available,
        isFalse,
      );

      final searchController =
          container.read(userSearchControllerProvider.notifier);
      searchController.onQueryChanged('Rohan');
      await Future<void>.delayed(const Duration(milliseconds: 360));
      final results = container.read(userSearchControllerProvider).results;
      expect(results.length, 1);
      expect(results.first.username, 'dev.rohan');
    });

    test('blocked users list supports unblocking', () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final initial = await container.read(blockedUsersProvider.future);
      expect(initial.length, 1);

      await container.read(blockedUsersProvider.notifier).unblock('user-9');
      expect(container.read(blockedUsersProvider).asData?.value, isEmpty);
    });
  });
}
