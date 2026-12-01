import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/chat/domain/entities/chat_models.dart';
import 'package:kora/features/chat/domain/repositories/chat_repository.dart';
import 'package:kora/features/chat/presentation/providers/chat_providers.dart';

import 'auth_controller_test.dart';

class MockChatRepository implements ChatRepository {
  final StreamController<void> _listChanges = StreamController<void>.broadcast();
  final StreamController<ChatRealtimeEvent> _roomEvents =
      StreamController<ChatRealtimeEvent>.broadcast();

  final List<ConversationSummary> conversations = [
    ConversationSummary(
      id: 'conv-1',
      type: ConversationType.direct,
      peerId: 'user-2',
      peerUsername: 'ananya',
      peerDisplayName: 'Ananya Rao',
      lastMessagePreview: 'Hey!',
      lastMessageAt: DateTime.utc(2026, 12, 1, 10, 0),
      unreadCount: 1,
    ),
  ];

  final List<ChatMessage> storedMessages = List.generate(
    35,
    (index) => ChatMessage(
      id: 'msg-${35 - index}',
      conversationId: 'conv-1',
      senderId: index.isEven ? 'user-2' : 'user-1',
      type: MessageType.text,
      body: 'Message ${35 - index}',
      createdAt: DateTime.utc(2026, 12, 1, 9, 0).add(
        Duration(minutes: 35 - index),
      ),
    ),
  );

  PrivacySettings privacySettings = const PrivacySettings();
  bool markedRead = false;

  GroupDetails groupDetails = const GroupDetails(
    id: 'group-1',
    title: 'Product Engineering',
    createdBy: 'user-1',
    myRole: GroupRole.owner,
    members: [
      GroupMember(
        userId: 'user-1',
        username: 'kaushik',
        displayName: 'Kaushik Kalyan',
        role: GroupRole.owner,
      ),
      GroupMember(
        userId: 'user-2',
        username: 'ananya',
        displayName: 'Ananya Rao',
        role: GroupRole.member,
      ),
    ],
  );

  void emitRoomEvent(ChatRealtimeEvent event) => _roomEvents.add(event);

  @override
  Future<String> createGroup({
    required String title,
    List<String> memberIds = const [],
  }) async {
    final members = <GroupMember>[
      const GroupMember(
        userId: 'user-1',
        username: 'kaushik',
        displayName: 'Kaushik Kalyan',
        role: GroupRole.owner,
      ),
      for (final id in memberIds)
        GroupMember(userId: id, displayName: 'Member $id', role: GroupRole.member),
    ];
    groupDetails = GroupDetails(
      id: 'group-1',
      title: title,
      createdBy: 'user-1',
      myRole: GroupRole.owner,
      members: members,
    );
    conversations.insert(
      0,
      ConversationSummary(
        id: 'group-1',
        type: ConversationType.group,
        title: title,
        lastMessagePreview: 'Group "$title" created',
        lastMessageAt: DateTime.now().toUtc(),
      ),
    );
    return 'group-1';
  }

  @override
  Future<GroupDetails> getGroupDetails(String conversationId) async =>
      groupDetails;

  @override
  Future<void> updateGroupProfile({
    required String conversationId,
    String? title,
    String? avatarUrl,
  }) async {
    groupDetails = GroupDetails(
      id: groupDetails.id,
      title: title ?? groupDetails.title,
      avatarUrl: avatarUrl ?? groupDetails.avatarUrl,
      createdBy: groupDetails.createdBy,
      myRole: groupDetails.myRole,
      members: groupDetails.members,
    );
  }

  @override
  Future<String> uploadGroupAvatar({
    required String conversationId,
    required List<int> bytes,
    required String fileExtension,
  }) async =>
      'https://example.com/group.jpg';

  @override
  Future<void> addGroupMembers({
    required String conversationId,
    required List<String> userIds,
  }) async {
    groupDetails = GroupDetails(
      id: groupDetails.id,
      title: groupDetails.title,
      avatarUrl: groupDetails.avatarUrl,
      createdBy: groupDetails.createdBy,
      myRole: groupDetails.myRole,
      members: [
        ...groupDetails.members,
        for (final id in userIds)
          GroupMember(
            userId: id,
            displayName: 'Added $id',
            role: GroupRole.member,
          ),
      ],
    );
  }

  @override
  Future<void> removeGroupMember({
    required String conversationId,
    required String targetUserId,
  }) async {
    groupDetails = GroupDetails(
      id: groupDetails.id,
      title: groupDetails.title,
      avatarUrl: groupDetails.avatarUrl,
      createdBy: groupDetails.createdBy,
      myRole: groupDetails.myRole,
      members: groupDetails.members
          .where((m) => m.userId != targetUserId)
          .toList(),
    );
  }

  @override
  Future<void> setGroupMemberRole({
    required String conversationId,
    required String targetUserId,
    required GroupRole role,
  }) async {
    groupDetails = GroupDetails(
      id: groupDetails.id,
      title: groupDetails.title,
      avatarUrl: groupDetails.avatarUrl,
      createdBy: groupDetails.createdBy,
      myRole: groupDetails.myRole,
      members: groupDetails.members
          .map(
            (m) => m.userId == targetUserId
                ? GroupMember(
                    userId: m.userId,
                    username: m.username,
                    displayName: m.displayName,
                    role: role,
                  )
                : m,
          )
          .toList(),
    );
  }

  @override
  Future<void> leaveGroup(String conversationId) async {
    conversations.removeWhere((c) => c.id == conversationId);
  }

  @override
  Future<List<ConversationSummary>> getConversations() async =>
      List.of(conversations);

  @override
  Stream<void> watchConversationListChanges() => _listChanges.stream;

  @override
  Future<String> getOrCreateDirectConversation(String peerUserId) async =>
      'conv-1';

  @override
  Future<List<ChatMessage>> getMessages({
    required String conversationId,
    DateTime? before,
    int limit = 30,
  }) async {
    final filtered = storedMessages
        .where((m) => before == null || m.createdAt.isBefore(before))
        .take(limit)
        .toList();
    return filtered;
  }

  @override
  Future<ChatMessage> sendTextMessage({
    required String conversationId,
    required String body,
    String? replyToMessageId,
  }) async {
    final msg = ChatMessage(
      id: 'msg-${storedMessages.length + 1}',
      conversationId: conversationId,
      senderId: 'user-1',
      replyToMessageId: replyToMessageId,
      type: MessageType.text,
      body: body,
      createdAt: DateTime.now().toUtc(),
    );
    storedMessages.insert(0, msg);
    return msg;
  }

  @override
  Future<ChatMessage> sendAttachmentMessage({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required MessageType type,
    String caption = '',
    String? replyToMessageId,
  }) async {
    return sendTextMessage(
      conversationId: conversationId,
      body: caption.isEmpty ? fileName : caption,
      replyToMessageId: replyToMessageId,
    );
  }

  @override
  Future<void> toggleReaction({
    required String messageId,
    required String emoji,
  }) async {}

  @override
  Future<void> deleteMessage(String messageId) async {}

  @override
  Future<void> markConversationRead({
    required String conversationId,
    String? messageId,
  }) async {
    markedRead = true;
  }

  @override
  Stream<ChatRealtimeEvent> watchConversation(String conversationId) =>
      _roomEvents.stream;

  @override
  Future<void> sendTyping({
    required String conversationId,
    required bool isTyping,
  }) async {}

  @override
  Future<String> getSignedAttachmentUrl(String bucketPath) async =>
      'https://example.com/$bucketPath';

  @override
  Stream<Set<String>> watchOnlineUserIds() =>
      Stream.value(const {'user-2'});

  @override
  Future<void> heartbeatLastSeen() async {}

  @override
  Future<PrivacySettings> getPrivacySettings() async => privacySettings;

  @override
  Future<PrivacySettings> updatePrivacySettings(PrivacySettings settings) async {
    privacySettings = settings;
    return privacySettings;
  }

  void dispose() {
    _listChanges.close();
    _roomEvents.close();
  }
}

void main() {
  group('Chat providers (mocked ChatRepository)', () {
    late MockAuthRepository authRepo;
    late MockChatRepository chatRepo;
    late ProviderContainer container;

    setUp(() {
      authRepo = MockAuthRepository();
      chatRepo = MockChatRepository();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          chatRepositoryProvider.overrideWithValue(chatRepo),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      authRepo.dispose();
      chatRepo.dispose();
    });

    test('paginates messages, sends replies, toggles reactions, and deletes',
        () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final sub = container.listen(chatRoomProvider('conv-1'), (_, _) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      var room = container.read(chatRoomProvider('conv-1'));
      expect(room.isLoading, isFalse);
      expect(room.messages.length, 30);
      expect(room.hasMore, isTrue);
      expect(chatRepo.markedRead, isTrue);

      await container
          .read(chatRoomProvider('conv-1').notifier)
          .loadOlderMessages();
      room = container.read(chatRoomProvider('conv-1'));
      expect(room.messages.length, 35);
      expect(room.hasMore, isFalse);

      final notifier = container.read(chatRoomProvider('conv-1').notifier);
      notifier.setReplyTo(room.messages.first);
      await notifier.sendText('Replying in real time');
      room = container.read(chatRoomProvider('conv-1'));
      expect(room.messages.first.body, 'Replying in real time');
      expect(room.messages.first.replyToMessageId, 'msg-35');

      await notifier.toggleReaction(room.messages.first.id, '❤️');
      room = container.read(chatRoomProvider('conv-1'));
      expect(room.messages.first.reactions.single.emoji, '❤️');

      await notifier.deleteMessage(room.messages.first.id);
      room = container.read(chatRoomProvider('conv-1'));
      expect(room.messages.first.isDeleted, isTrue);
    });

    test('updates typing indicator and privacy settings', () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final sub = container.listen(chatRoomProvider('conv-1'), (_, _) {});
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      chatRepo.emitRoomEvent(
        const TypingChangedEvent(userId: 'user-2', isTyping: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(chatRoomProvider('conv-1')).isPeerTyping, isTrue);

      await container
          .read(privacySettingsProvider.notifier)
          .updateSettings(
            const PrivacySettings(
              lastSeenVisibility: LastSeenVisibility.nobody,
              readReceiptsEnabled: false,
            ),
          );
      final saved = container.read(privacySettingsProvider).asData?.value;
      expect(saved?.lastSeenVisibility, LastSeenVisibility.nobody);
      expect(saved?.readReceiptsEnabled, isFalse);
    });

    test('creates groups and manages member roles and leaving', () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final groupId = await chatRepo.createGroup(
        title: 'Kora Core',
        memberIds: const ['user-2'],
      );
      expect(groupId, 'group-1');

      await chatRepo.setGroupMemberRole(
        conversationId: groupId,
        targetUserId: 'user-2',
        role: GroupRole.admin,
      );
      final details = await container.read(groupDetailsProvider(groupId).future);
      expect(details.isOwner, isTrue);
      expect(
        details.members.firstWhere((m) => m.userId == 'user-2').role,
        GroupRole.admin,
      );

      await chatRepo.removeGroupMember(
        conversationId: groupId,
        targetUserId: 'user-2',
      );
      expect(
        (await chatRepo.getGroupDetails(groupId)).members.length,
        1,
      );

      await chatRepo.leaveGroup(groupId);
      expect(
        chatRepo.conversations.any((c) => c.id == groupId),
        isFalse,
      );
    });
  });
}
