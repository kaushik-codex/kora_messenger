import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/validators.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/repositories/supabase_profile_repository.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.hasSupabaseConfig) {
    return _MissingConfigProfileRepository();
  }
  return SupabaseProfileRepository(sb.Supabase.instance.client);
});

class MyProfileNotifier extends AsyncNotifier<UserProfile?> {
  @override
  Future<UserProfile?> build() async {
    final authState = ref.watch(authControllerProvider);
    if (authState.user == null) return null;
    return ref.read(profileRepositoryProvider).getMyProfile();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(profileRepositoryProvider).getMyProfile(),
    );
  }

  Future<UserProfile> reserveUsername(String username) async {
    final repo = ref.read(profileRepositoryProvider);
    final updated = await repo.reserveUsername(username);
    state = AsyncData(updated);
    if (updated.username != null) {
      ref
          .read(authControllerProvider.notifier)
          .applyReservedUsername(updated.username!);
    }
    return updated;
  }

  Future<UserProfile> updateProfile({
    required String displayName,
    required String bio,
  }) async {
    final repo = ref.read(profileRepositoryProvider);
    final updated = await repo.updateProfile(
      displayName: displayName,
      bio: bio,
    );
    state = AsyncData(updated);
    return updated;
  }

  Future<String> uploadAvatar({
    required List<int> bytes,
    required String fileExtension,
  }) async {
    final repo = ref.read(profileRepositoryProvider);
    final url = await repo.uploadAvatar(
      bytes: bytes,
      fileExtension: fileExtension,
    );
    final current = state.asData?.value;
    if (current != null) {
      state = AsyncData(current.copyWith(avatarUrl: url));
    } else {
      await refresh();
    }
    return url;
  }
}

final myProfileProvider =
    AsyncNotifierProvider<MyProfileNotifier, UserProfile?>(
  MyProfileNotifier.new,
);

class DiscoverProfilesNotifier extends AsyncNotifier<List<UserProfile>> {
  @override
  Future<List<UserProfile>> build() async {
    final authState = ref.watch(authControllerProvider);
    if (authState.user == null) return const [];
    return ref.read(profileRepositoryProvider).discoverProfiles();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(profileRepositoryProvider).discoverProfiles(),
    );
  }
}

final discoverProfilesProvider =
    AsyncNotifierProvider<DiscoverProfilesNotifier, List<UserProfile>>(
  DiscoverProfilesNotifier.new,
);

final profileByHandleProvider =
    FutureProvider.autoDispose.family<UserProfile?, String>((ref, handle) {
  return ref.read(profileRepositoryProvider).getProfileByHandle(handle);
});

class UsernameCheckState {
  const UsernameCheckState({
    this.input = '',
    this.isChecking = false,
    this.availability,
    this.errorMessage,
  });

  final String input;
  final bool isChecking;
  final UsernameAvailability? availability;
  final String? errorMessage;
}

class UsernameCheckController extends Notifier<UsernameCheckState> {
  Timer? _debounce;
  int _requestToken = 0;

  @override
  UsernameCheckState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const UsernameCheckState();
  }

  void onInputChanged(String raw) {
    _debounce?.cancel();
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      state = const UsernameCheckState();
      return;
    }

    final localError = AppValidators.username(trimmed);
    if (localError != null) {
      state = UsernameCheckState(
        input: trimmed,
        availability: UsernameAvailability(
          available: false,
          normalized: AppValidators.normalizeHandle(trimmed).toLowerCase(),
          reason: localError,
        ),
      );
      return;
    }

    final token = ++_requestToken;
    state = UsernameCheckState(input: trimmed, isChecking: true);

    _debounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final result = await ref
            .read(profileRepositoryProvider)
            .checkUsernameAvailable(trimmed);
        if (token != _requestToken) return;
        state = UsernameCheckState(input: trimmed, availability: result);
      } on Failure catch (f) {
        if (token != _requestToken) return;
        state = UsernameCheckState(input: trimmed, errorMessage: f.message);
      }
    });
  }

  void reset() {
    _debounce?.cancel();
    _requestToken++;
    state = const UsernameCheckState();
  }
}

final usernameCheckControllerProvider =
    NotifierProvider<UsernameCheckController, UsernameCheckState>(
  UsernameCheckController.new,
);

class UserSearchState {
  const UserSearchState({
    this.query = '',
    this.isLoading = false,
    this.results = const [],
    this.errorMessage,
  });

  final String query;
  final bool isLoading;
  final List<UserProfile> results;
  final String? errorMessage;
}

class UserSearchController extends Notifier<UserSearchState> {
  Timer? _debounce;
  int _requestToken = 0;

  @override
  UserSearchState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const UserSearchState();
  }

  void onQueryChanged(String raw) {
    _debounce?.cancel();
    final query = raw.trim();
    if (query.isEmpty) {
      _requestToken++;
      state = const UserSearchState();
      return;
    }

    final token = ++_requestToken;
    state = UserSearchState(
      query: query,
      isLoading: true,
      results: state.results,
    );

    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final items =
            await ref.read(profileRepositoryProvider).searchProfiles(query);
        if (token != _requestToken) return;
        state = UserSearchState(query: query, results: items);
      } on Failure catch (f) {
        if (token != _requestToken) return;
        state = UserSearchState(query: query, errorMessage: f.message);
      }
    });
  }
}

final userSearchControllerProvider =
    NotifierProvider<UserSearchController, UserSearchState>(
  UserSearchController.new,
);

class BlockedUsersNotifier extends AsyncNotifier<List<BlockedUserEntry>> {
  @override
  Future<List<BlockedUserEntry>> build() async {
    final authState = ref.watch(authControllerProvider);
    if (authState.user == null) return const [];
    return ref.read(profileRepositoryProvider).getBlockedUsers();
  }

  Future<void> unblock(String userId) async {
    await ref.read(profileRepositoryProvider).unblockUser(userId);
    final current = state.asData?.value ?? const [];
    state = AsyncData(
      current.where((entry) => entry.userId != userId).toList(),
    );
    ref.invalidate(discoverProfilesProvider);
  }
}

final blockedUsersProvider =
    AsyncNotifierProvider<BlockedUsersNotifier, List<BlockedUserEntry>>(
  BlockedUsersNotifier.new,
);

class _MissingConfigProfileRepository implements ProfileRepository {
  static const _failure = ValidationFailure(
    'Supabase config missing. Run with --dart-define-from-file=env.json.',
  );

  @override
  Future<void> blockUser(String userId) => Future.error(_failure);

  @override
  Future<UsernameAvailability> checkUsernameAvailable(String username) =>
      Future.error(_failure);

  @override
  Future<List<UserProfile>> discoverProfiles({int limit = 25, int offset = 0}) =>
      Future.value(const []);

  @override
  Future<List<BlockedUserEntry>> getBlockedUsers() => Future.value(const []);

  @override
  Future<UserProfile?> getMyProfile() => Future.value(null);

  @override
  Future<UserProfile?> getProfileByHandle(String handle) => Future.value(null);

  @override
  Future<bool> isUserBlocked(String userId) => Future.value(false);

  @override
  Future<void> reportUser({
    required String userId,
    required String reason,
    String details = '',
  }) =>
      Future.error(_failure);

  @override
  Future<UserProfile> reserveUsername(String username) =>
      Future.error(_failure);

  @override
  Future<List<UserProfile>> searchProfiles(String query, {int limit = 25}) =>
      Future.value(const []);

  @override
  Future<void> unblockUser(String userId) => Future.error(_failure);

  @override
  Future<UserProfile> updateProfile({
    required String displayName,
    required String bio,
  }) =>
      Future.error(_failure);

  @override
  Future<String> uploadAvatar({
    required List<int> bytes,
    required String fileExtension,
  }) =>
      Future.error(_failure);
}
