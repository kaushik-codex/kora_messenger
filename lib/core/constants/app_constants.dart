/// Brand, spacing, layout, and validation constants shared across Kora.
abstract final class AppConstants {
  static const String appName = 'Kora';
  static const String appTagline = 'Handles, chats, and meetings — unified.';
  static const String customUriScheme = 'kora';
  static const String authCallbackUrl = 'kora://auth-callback';

  static const int minUsernameLength = 3;
  static const int maxUsernameLength = 24;
  static const int usernameChangeCooldownDays = 14;
  static const int chatPageSize = 30;
}

/// Canonical route paths used by GoRouter and deep-link handlers.
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String register = '/register';
  static const String verifyEmail = '/verify-email';
  static const String forgotPassword = '/forgot-password';
  static const String updatePassword = '/update-password';
  static const String setupUsername = '/setup-username';

  static const String chats = '/chats';
  static const String discover = '/discover';
  static const String meetings = '/meetings';
  static const String notifications = '/notifications';

  static const String search = '/search';
  static const String profilePattern = '/u/:handle';
  static const String newGroup = '/chats/new-group';
  static const String directChatPattern = '/chats/dm/:conversationId';
  static const String groupChatPattern = '/chats/group/:conversationId';
  static const String groupInfoPattern = '/chats/group/:conversationId/info';

  static const String createMeeting = '/meetings/create';
  static const String meetingPreviewPattern = '/meeting/:roomId';
  static const String meetingPrejoinPattern = '/meeting/:roomId/prejoin';
  static const String meetingRoomPattern = '/meeting/:roomId/room';
  static const String meetingParticipantsPattern =
      '/meeting/:roomId/participants';
  static const String directCallPattern = '/call/:callId';

  static const String settings = '/settings';
  static const String editProfile = '/settings/edit-profile';
  static const String privacySettings = '/settings/privacy';
  static const String blockedUsers = '/settings/privacy/blocked';

  static String profile(String handle) => '/u/$handle';
  static String directChat(String conversationId) =>
      '/chats/dm/$conversationId';
  static String groupChat(String conversationId) =>
      '/chats/group/$conversationId';
  static String groupInfo(String conversationId) =>
      '/chats/group/$conversationId/info';
  static String meetingPreview(String roomId) => '/meeting/$roomId';
  static String meetingPrejoin(String roomId) => '/meeting/$roomId/prejoin';
  static String meetingRoom(String roomId) => '/meeting/$roomId/room';
  static String meetingParticipants(String roomId) =>
      '/meeting/$roomId/participants';
  static String directCall(String callId) => '/call/$callId';
}
