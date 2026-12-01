import '../entities/user_profile.dart';

/// Contract for unique handles, public profiles, user discovery, and blocking.
abstract interface class ProfileRepository {
  Future<UserProfile?> getMyProfile();

  Future<UserProfile?> getProfileByHandle(String handle);

  Future<List<UserProfile>> discoverProfiles({int limit = 25, int offset = 0});

  Future<List<UserProfile>> searchProfiles(String query, {int limit = 25});

  Future<UsernameAvailability> checkUsernameAvailable(String username);

  Future<UserProfile> reserveUsername(String username);

  Future<UserProfile> updateProfile({
    required String displayName,
    required String bio,
  });

  Future<String> uploadAvatar({
    required List<int> bytes,
    required String fileExtension,
  });

  Future<List<BlockedUserEntry>> getBlockedUsers();

  Future<bool> isUserBlocked(String userId);

  Future<void> blockUser(String userId);

  Future<void> unblockUser(String userId);

  Future<void> reportUser({
    required String userId,
    required String reason,
    String details = '',
  });
}
