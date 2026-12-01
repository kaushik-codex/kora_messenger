enum ConversationType { direct, group }

enum GroupRole { owner, admin, member }

enum MessageType { text, image, file, meetingInvite, system }

enum LastSeenVisibility { everyone, contacts, nobody }

/// Summary row shown in ConversationListScreen.
class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.type,
    this.title,
    this.avatarUrl,
    this.lastMessageId,
    this.lastMessagePreview,
    this.lastMessageAt,
    this.myLastReadAt,
    this.peerId,
    this.peerUsername,
    this.peerDisplayName,
    this.peerAvatarUrl,
    this.peerLastSeenAt,
    this.peerLastReadAt,
    this.unreadCount = 0,
  });

  final String id;
  final ConversationType type;
  final String? title;
  final String? avatarUrl;
  final String? lastMessageId;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;
  final DateTime? myLastReadAt;
  final String? peerId;
  final String? peerUsername;
  final String? peerDisplayName;
  final String? peerAvatarUrl;
  final DateTime? peerLastSeenAt;
  final DateTime? peerLastReadAt;
  final int unreadCount;

  String get displayTitle {
    if (type == ConversationType.group) {
      return (title?.trim().isNotEmpty == true) ? title!.trim() : 'Group';
    }
    if (peerDisplayName?.trim().isNotEmpty == true) {
      return peerDisplayName!.trim();
    }
    if (peerUsername?.isNotEmpty == true) {
      return '@$peerUsername';
    }
    return 'Direct chat';
  }

  String? get displayAvatarUrl =>
      type == ConversationType.group ? avatarUrl : peerAvatarUrl;

  factory ConversationSummary.fromRpc(Map<String, dynamic> json) {
    final typeStr = (json['conversation_type'] as String?) ?? 'direct';
    return ConversationSummary(
      id: json['conversation_id'] as String,
      type: typeStr == 'group' ? ConversationType.group : ConversationType.direct,
      title: json['title'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      lastMessageId: json['last_message_id'] as String?,
      lastMessagePreview: json['last_message_preview'] as String?,
      lastMessageAt: _parseDate(json['last_message_at']),
      myLastReadAt: _parseDate(json['my_last_read_at']),
      peerId: json['peer_id'] as String?,
      peerUsername: json['peer_username'] as String?,
      peerDisplayName: json['peer_display_name'] as String?,
      peerAvatarUrl: json['peer_avatar_url'] as String?,
      peerLastSeenAt: _parseDate(json['peer_last_seen_at']),
      peerLastReadAt: _parseDate(json['peer_last_read_at']),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.messageId,
    required this.bucketPath,
    required this.mimeType,
    required this.fileName,
    required this.sizeBytes,
    this.signedUrl,
  });

  final String id;
  final String messageId;
  final String bucketPath;
  final String mimeType;
  final String fileName;
  final int sizeBytes;
  final String? signedUrl;

  bool get isImage => mimeType.startsWith('image/');

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    return ChatAttachment(
      id: json['id'] as String,
      messageId: json['message_id'] as String,
      bucketPath: json['bucket_path'] as String,
      mimeType: json['mime_type'] as String,
      fileName: json['file_name'] as String,
      sizeBytes: (json['size_bytes'] as num).toInt(),
    );
  }

  ChatAttachment copyWith({String? signedUrl}) {
    return ChatAttachment(
      id: id,
      messageId: messageId,
      bucketPath: bucketPath,
      mimeType: mimeType,
      fileName: fileName,
      sizeBytes: sizeBytes,
      signedUrl: signedUrl ?? this.signedUrl,
    );
  }
}

class MessageReaction {
  const MessageReaction({
    required this.messageId,
    required this.userId,
    required this.emoji,
  });

  final String messageId;
  final String userId;
  final String emoji;

  factory MessageReaction.fromJson(Map<String, dynamic> json) {
    return MessageReaction(
      messageId: json['message_id'] as String,
      userId: json['user_id'] as String,
      emoji: json['emoji'] as String,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.type,
    required this.body,
    required this.createdAt,
    this.replyToMessageId,
    this.metadata = const {},
    this.deletedAt,
    this.editedAt,
    this.attachments = const [],
    this.reactions = const [],
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String? replyToMessageId;
  final MessageType type;
  final String body;
  final Map<String, dynamic> metadata;
  final DateTime? deletedAt;
  final DateTime? editedAt;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;
  final List<MessageReaction> reactions;

  bool get isDeleted => deletedAt != null;

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final typeRaw = (json['type'] as String?) ?? 'text';
    final rawAttachments = json['attachments'] as List<dynamic>? ?? const [];
    final rawReactions =
        json['message_reactions'] as List<dynamic>? ?? const [];

    return ChatMessage(
      id: json['id'] as String,
      conversationId: json['conversation_id'] as String,
      senderId: json['sender_id'] as String,
      replyToMessageId: json['reply_to_message_id'] as String?,
      type: _parseMessageType(typeRaw),
      body: (json['body'] as String?) ?? '',
      metadata: (json['metadata'] as Map<String, dynamic>?) ?? const {},
      deletedAt: _parseDate(json['deleted_at']),
      editedAt: _parseDate(json['edited_at']),
      createdAt: _parseDate(json['created_at']) ?? DateTime.now().toUtc(),
      attachments: rawAttachments
          .whereType<Map<String, dynamic>>()
          .map(ChatAttachment.fromJson)
          .toList(),
      reactions: rawReactions
          .whereType<Map<String, dynamic>>()
          .map(MessageReaction.fromJson)
          .toList(),
    );
  }

  ChatMessage copyWith({
    String? body,
    DateTime? deletedAt,
    List<ChatAttachment>? attachments,
    List<MessageReaction>? reactions,
  }) {
    return ChatMessage(
      id: id,
      conversationId: conversationId,
      senderId: senderId,
      replyToMessageId: replyToMessageId,
      type: type,
      body: body ?? this.body,
      metadata: metadata,
      deletedAt: deletedAt ?? this.deletedAt,
      editedAt: editedAt,
      createdAt: createdAt,
      attachments: attachments ?? this.attachments,
      reactions: reactions ?? this.reactions,
    );
  }
}

class PrivacySettings {
  const PrivacySettings({
    this.lastSeenVisibility = LastSeenVisibility.everyone,
    this.readReceiptsEnabled = true,
    this.pushEnabled = true,
  });

  final LastSeenVisibility lastSeenVisibility;
  final bool readReceiptsEnabled;
  final bool pushEnabled;

  String get lastSeenDbValue => switch (lastSeenVisibility) {
        LastSeenVisibility.everyone => 'everyone',
        LastSeenVisibility.contacts => 'contacts',
        LastSeenVisibility.nobody => 'nobody',
      };

  factory PrivacySettings.fromJson(Map<String, dynamic> json) {
    final visRaw = (json['last_seen_visibility'] as String?) ?? 'everyone';
    final visibility = switch (visRaw) {
      'contacts' => LastSeenVisibility.contacts,
      'nobody' => LastSeenVisibility.nobody,
      _ => LastSeenVisibility.everyone,
    };
    return PrivacySettings(
      lastSeenVisibility: visibility,
      readReceiptsEnabled: json['read_receipts_enabled'] as bool? ?? true,
      pushEnabled: json['push_enabled'] as bool? ?? true,
    );
  }

  PrivacySettings copyWith({
    LastSeenVisibility? lastSeenVisibility,
    bool? readReceiptsEnabled,
    bool? pushEnabled,
  }) {
    return PrivacySettings(
      lastSeenVisibility: lastSeenVisibility ?? this.lastSeenVisibility,
      readReceiptsEnabled: readReceiptsEnabled ?? this.readReceiptsEnabled,
      pushEnabled: pushEnabled ?? this.pushEnabled,
    );
  }
}

sealed class ChatRealtimeEvent {
  const ChatRealtimeEvent();
}

final class MessageUpsertedEvent extends ChatRealtimeEvent {
  const MessageUpsertedEvent(this.message);
  final ChatMessage message;
}

final class ReactionChangedEvent extends ChatRealtimeEvent {
  const ReactionChangedEvent({
    required this.messageId,
    required this.userId,
    required this.emoji,
    required this.added,
  });

  final String messageId;
  final String userId;
  final String emoji;
  final bool added;
}

final class TypingChangedEvent extends ChatRealtimeEvent {
  const TypingChangedEvent({required this.userId, required this.isTyping});
  final String userId;
  final bool isTyping;
}

final class ReadReceiptUpdatedEvent extends ChatRealtimeEvent {
  const ReadReceiptUpdatedEvent({
    required this.userId,
    required this.readAt,
  });

  final String userId;
  final DateTime readAt;
}

DateTime? _parseDate(Object? value) {
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value)?.toUtc();
  }
  return null;
}

MessageType _parseMessageType(String raw) {
  return switch (raw) {
    'image' => MessageType.image,
    'file' => MessageType.file,
    'meeting_invite' => MessageType.meetingInvite,
    'system' => MessageType.system,
    _ => MessageType.text,
  };
}

GroupRole parseGroupRole(String raw) {
  return switch (raw) {
    'owner' => GroupRole.owner,
    'admin' => GroupRole.admin,
    _ => GroupRole.member,
  };
}

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.role,
    this.username,
    this.displayName = '',
    this.avatarUrl,
    this.joinedAt,
  });

  final String userId;
  final String? username;
  final String displayName;
  final String? avatarUrl;
  final GroupRole role;
  final DateTime? joinedAt;

  String get effectiveName {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    if (username != null && username!.isNotEmpty) return '@$username';
    return 'Member';
  }

  factory GroupMember.fromJson(Map<String, dynamic> json) {
    return GroupMember(
      userId: json['user_id'] as String,
      username: json['username'] as String?,
      displayName: (json['display_name'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
      role: parseGroupRole((json['role'] as String?) ?? 'member'),
      joinedAt: _parseDate(json['joined_at']),
    );
  }
}

class GroupDetails {
  const GroupDetails({
    required this.id,
    required this.title,
    required this.createdBy,
    required this.myRole,
    this.avatarUrl,
    this.members = const [],
  });

  final String id;
  final String title;
  final String? avatarUrl;
  final String createdBy;
  final GroupRole myRole;
  final List<GroupMember> members;

  bool get isOwner => myRole == GroupRole.owner;
  bool get isAdmin => myRole == GroupRole.owner || myRole == GroupRole.admin;

  factory GroupDetails.fromJson(Map<String, dynamic> json) {
    final rawMembers = json['members'] as List<dynamic>? ?? const [];
    return GroupDetails(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? 'Group',
      avatarUrl: json['avatar_url'] as String?,
      createdBy: json['created_by'] as String,
      myRole: parseGroupRole((json['my_role'] as String?) ?? 'member'),
      members: rawMembers
          .whereType<Map<String, dynamic>>()
          .map(GroupMember.fromJson)
          .toList(),
    );
  }
}
