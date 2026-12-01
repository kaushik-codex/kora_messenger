import '../entities/chat_models.dart';

/// Contract for 1:1 & group messaging, pagination, media, presence, and privacy.
abstract interface class ChatRepository {
  Future<List<ConversationSummary>> getConversations();

  Stream<void> watchConversationListChanges();

  Future<String> getOrCreateDirectConversation(String peerUserId);

  Future<String> createGroup({
    required String title,
    List<String> memberIds = const [],
  });

  Future<GroupDetails> getGroupDetails(String conversationId);

  Future<void> updateGroupProfile({
    required String conversationId,
    String? title,
    String? avatarUrl,
  });

  Future<String> uploadGroupAvatar({
    required String conversationId,
    required List<int> bytes,
    required String fileExtension,
  });

  Future<void> addGroupMembers({
    required String conversationId,
    required List<String> userIds,
  });

  Future<void> removeGroupMember({
    required String conversationId,
    required String targetUserId,
  });

  Future<void> setGroupMemberRole({
    required String conversationId,
    required String targetUserId,
    required GroupRole role,
  });

  Future<void> leaveGroup(String conversationId);

  Future<List<ChatMessage>> getMessages({
    required String conversationId,
    DateTime? before,
    int limit = 30,
  });

  Future<ChatMessage> sendTextMessage({
    required String conversationId,
    required String body,
    String? replyToMessageId,
  });

  Future<ChatMessage> sendAttachmentMessage({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required MessageType type,
    String caption = '',
    String? replyToMessageId,
  });

  Future<void> toggleReaction({
    required String messageId,
    required String emoji,
  });

  Future<void> deleteMessage(String messageId);

  Future<void> markConversationRead({
    required String conversationId,
    String? messageId,
  });

  Stream<ChatRealtimeEvent> watchConversation(String conversationId);

  Future<void> sendTyping({
    required String conversationId,
    required bool isTyping,
  });

  Future<String> getSignedAttachmentUrl(String bucketPath);

  Stream<Set<String>> watchOnlineUserIds();

  Future<void> heartbeatLastSeen();

  Future<PrivacySettings> getPrivacySettings();

  Future<PrivacySettings> updatePrivacySettings(PrivacySettings settings);
}
