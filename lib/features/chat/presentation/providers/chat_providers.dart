import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/constants/app_constants.dart';
import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/repositories/supabase_chat_repository.dart';
import '../../domain/entities/chat_models.dart';
import '../../domain/repositories/chat_repository.dart';

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.hasSupabaseConfig) {
    return _MissingConfigChatRepository();
  }
  return SupabaseChatRepository(sb.Supabase.instance.client);
});

class ConversationsNotifier extends AsyncNotifier<List<ConversationSummary>> {
  StreamSubscription<void>? _listSub;
  Timer? _refreshDebounce;

  @override
  Future<List<ConversationSummary>> build() async {
    final auth = ref.watch(authControllerProvider);
    _listSub?.cancel();
    _refreshDebounce?.cancel();

    if (auth.user == null) return const [];

    final repo = ref.read(chatRepositoryProvider);
    _listSub = repo.watchConversationListChanges().listen((_) {
      _refreshDebounce?.cancel();
      _refreshDebounce = Timer(const Duration(milliseconds: 250), refresh);
    });
    ref.onDispose(() {
      _listSub?.cancel();
      _refreshDebounce?.cancel();
    });

    return repo.getConversations();
  }

  Future<void> refresh() async {
    final repo = ref.read(chatRepositoryProvider);
    final updated = await AsyncValue.guard(repo.getConversations);
    if (updated.hasValue) {
      state = updated;
    } else if (!state.hasValue) {
      state = updated;
    }
  }
}

final conversationsProvider =
    AsyncNotifierProvider<ConversationsNotifier, List<ConversationSummary>>(
  ConversationsNotifier.new,
);

final onlineUserIdsProvider = StreamProvider<Set<String>>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (auth.user == null) return Stream.value(const <String>{});
  return ref.read(chatRepositoryProvider).watchOnlineUserIds();
});

class PrivacySettingsNotifier extends AsyncNotifier<PrivacySettings> {
  @override
  Future<PrivacySettings> build() async {
    final auth = ref.watch(authControllerProvider);
    if (auth.user == null) return const PrivacySettings();
    return ref.read(chatRepositoryProvider).getPrivacySettings();
  }

  Future<void> updateSettings(PrivacySettings updated) async {
    final previous = state.asData?.value ?? const PrivacySettings();
    state = AsyncData(updated);
    try {
      final saved =
          await ref.read(chatRepositoryProvider).updatePrivacySettings(updated);
      state = AsyncData(saved);
      ref.invalidate(conversationsProvider);
      ref.invalidate(onlineUserIdsProvider);
    } catch (e, st) {
      state = AsyncData(previous);
      Error.throwWithStackTrace(e, st);
    }
  }
}

final privacySettingsProvider =
    AsyncNotifierProvider<PrivacySettingsNotifier, PrivacySettings>(
  PrivacySettingsNotifier.new,
);

class ChatRoomState {
  const ChatRoomState({
    this.isLoading = true,
    this.isLoadingMore = false,
    this.isSending = false,
    this.hasMore = true,
    this.messages = const [],
    this.replyTo,
    this.isPeerTyping = false,
    this.peerLastReadAt,
    this.errorMessage,
  });

  final bool isLoading;
  final bool isLoadingMore;
  final bool isSending;
  final bool hasMore;
  final List<ChatMessage> messages;
  final ChatMessage? replyTo;
  final bool isPeerTyping;
  final DateTime? peerLastReadAt;
  final String? errorMessage;

  ChatRoomState copyWith({
    bool? isLoading,
    bool? isLoadingMore,
    bool? isSending,
    bool? hasMore,
    List<ChatMessage>? messages,
    ChatMessage? replyTo,
    bool clearReplyTo = false,
    bool? isPeerTyping,
    DateTime? peerLastReadAt,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ChatRoomState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isSending: isSending ?? this.isSending,
      hasMore: hasMore ?? this.hasMore,
      messages: messages ?? this.messages,
      replyTo: clearReplyTo ? null : (replyTo ?? this.replyTo),
      isPeerTyping: isPeerTyping ?? this.isPeerTyping,
      peerLastReadAt: peerLastReadAt ?? this.peerLastReadAt,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ChatRoomNotifier extends Notifier<ChatRoomState> {
  ChatRoomNotifier(this.conversationId);

  final String conversationId;
  StreamSubscription<ChatRealtimeEvent>? _sub;
  Timer? _typingIdleTimer;
  Timer? _peerTypingExpiryTimer;
  bool _sentTypingTrue = false;

  @override
  ChatRoomState build() {
    ref.onDispose(() {
      _sub?.cancel();
      _typingIdleTimer?.cancel();
      _peerTypingExpiryTimer?.cancel();
    });

    Future.microtask(_initialize);
    return const ChatRoomState();
  }

  ChatRepository get _repo => ref.read(chatRepositoryProvider);
  String? get _myUserId => ref.read(authControllerProvider).user?.id;

  Future<void> _initialize() async {
    _sub?.cancel();
    _sub = _repo.watchConversation(conversationId).listen(_onRealtimeEvent);

    try {
      final page = await _repo.getMessages(
        conversationId: conversationId,
        limit: AppConstants.chatPageSize,
      );
      final convSummary = ref
          .read(conversationsProvider)
          .asData
          ?.value
          .where((c) => c.id == conversationId)
          .firstOrNull;

      state = ChatRoomState(
        isLoading: false,
        hasMore: page.length >= AppConstants.chatPageSize,
        messages: page,
        peerLastReadAt: convSummary?.peerLastReadAt,
      );

      if (page.isNotEmpty) {
        await _repo.markConversationRead(
          conversationId: conversationId,
          messageId: page.first.id,
        );
        unawaited(ref.read(conversationsProvider.notifier).refresh());
      }
    } on Failure catch (f) {
      state = ChatRoomState(isLoading: false, errorMessage: f.message);
    }
  }

  Future<void> reload() async {
    state = state.copyWith(isLoading: true, clearError: true);
    await _initialize();
  }

  Future<void> loadOlderMessages() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    if (state.messages.isEmpty) return;

    state = state.copyWith(isLoadingMore: true);
    try {
      final oldest = state.messages.last.createdAt;
      final older = await _repo.getMessages(
        conversationId: conversationId,
        before: oldest,
        limit: AppConstants.chatPageSize,
      );
      final merged = _mergeMessages(state.messages, older);
      state = state.copyWith(
        isLoadingMore: false,
        hasMore: older.length >= AppConstants.chatPageSize,
        messages: merged,
      );
    } on Failure catch (f) {
      state = state.copyWith(isLoadingMore: false, errorMessage: f.message);
    }
  }

  Future<void> sendText(String rawBody) async {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty || state.isSending) return;

    final replyId = state.replyTo?.id;
    state = state.copyWith(isSending: true, clearError: true);
    _stopTypingNow();

    try {
      final sent = await _repo.sendTextMessage(
        conversationId: conversationId,
        body: trimmed,
        replyToMessageId: replyId,
      );
      state = state.copyWith(
        isSending: false,
        clearReplyTo: true,
        messages: _mergeMessages(state.messages, [sent]),
      );
      unawaited(ref.read(conversationsProvider.notifier).refresh());
    } on Failure catch (f) {
      state = state.copyWith(isSending: false, errorMessage: f.message);
    }
  }

  Future<void> sendAttachment({
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required MessageType type,
    String caption = '',
  }) async {
    if (state.isSending) return;
    final replyId = state.replyTo?.id;
    state = state.copyWith(isSending: true, clearError: true);
    try {
      final sent = await _repo.sendAttachmentMessage(
        conversationId: conversationId,
        bytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        type: type,
        caption: caption,
        replyToMessageId: replyId,
      );
      state = state.copyWith(
        isSending: false,
        clearReplyTo: true,
        messages: _mergeMessages(state.messages, [sent]),
      );
      unawaited(ref.read(conversationsProvider.notifier).refresh());
    } on Failure catch (f) {
      state = state.copyWith(isSending: false, errorMessage: f.message);
    }
  }

  Future<void> toggleReaction(String messageId, String emoji) async {
    try {
      await _repo.toggleReaction(messageId: messageId, emoji: emoji);
      final uid = _myUserId;
      if (uid != null) {
        final exists = state.messages
            .where((m) => m.id == messageId)
            .expand((m) => m.reactions)
            .any((r) => r.userId == uid && r.emoji == emoji);
        _applyReactionChange(
          messageId: messageId,
          userId: uid,
          emoji: emoji,
          added: !exists,
        );
      }
    } on Failure catch (f) {
      state = state.copyWith(errorMessage: f.message);
    }
  }

  Future<void> deleteMessage(String messageId) async {
    try {
      await _repo.deleteMessage(messageId);
      final now = DateTime.now().toUtc();
      state = state.copyWith(
        messages: state.messages.map((m) {
          if (m.id != messageId) return m;
          return m.copyWith(
            body: '',
            deletedAt: now,
            attachments: const [],
          );
        }).toList(),
      );
      unawaited(ref.read(conversationsProvider.notifier).refresh());
    } on Failure catch (f) {
      state = state.copyWith(errorMessage: f.message);
    }
  }

  void setReplyTo(ChatMessage? message) {
    if (message == null) {
      state = state.copyWith(clearReplyTo: true);
    } else {
      state = state.copyWith(replyTo: message);
    }
  }

  void onComposerTextChanged(String text) {
    final hasText = text.trim().isNotEmpty;
    if (!hasText) {
      _stopTypingNow();
      return;
    }
    if (!_sentTypingTrue) {
      _sentTypingTrue = true;
      unawaited(_repo.sendTyping(conversationId: conversationId, isTyping: true));
    }
    _typingIdleTimer?.cancel();
    _typingIdleTimer = Timer(const Duration(seconds: 2), _stopTypingNow);
  }

  void _stopTypingNow() {
    _typingIdleTimer?.cancel();
    if (_sentTypingTrue) {
      _sentTypingTrue = false;
      unawaited(
        _repo.sendTyping(conversationId: conversationId, isTyping: false),
      );
    }
  }

  void _onRealtimeEvent(ChatRealtimeEvent event) {
    switch (event) {
      case MessageUpsertedEvent(:final message):
        state = state.copyWith(
          messages: _mergeMessages(state.messages, [message]),
          isPeerTyping:
              message.senderId != _myUserId ? false : state.isPeerTyping,
        );
        if (message.senderId != _myUserId) {
          unawaited(
            _repo.markConversationRead(
              conversationId: conversationId,
              messageId: message.id,
            ),
          );
          unawaited(ref.read(conversationsProvider.notifier).refresh());
        }
      case ReactionChangedEvent(
          :final messageId,
          :final userId,
          :final emoji,
          :final added,
        ):
        _applyReactionChange(
          messageId: messageId,
          userId: userId,
          emoji: emoji,
          added: added,
        );
      case TypingChangedEvent(:final isTyping):
        _peerTypingExpiryTimer?.cancel();
        state = state.copyWith(isPeerTyping: isTyping);
        if (isTyping) {
          _peerTypingExpiryTimer = Timer(
            const Duration(seconds: 4),
            () => state = state.copyWith(isPeerTyping: false),
          );
        }
      case ReadReceiptUpdatedEvent(:final readAt):
        state = state.copyWith(peerLastReadAt: readAt);
    }
  }

  void _applyReactionChange({
    required String messageId,
    required String userId,
    required String emoji,
    required bool added,
  }) {
    state = state.copyWith(
      messages: state.messages.map((m) {
        if (m.id != messageId) return m;
        final filtered = m.reactions
            .where((r) => !(r.userId == userId && r.emoji == emoji))
            .toList();
        if (added) {
          filtered.add(
            MessageReaction(messageId: messageId, userId: userId, emoji: emoji),
          );
        }
        return m.copyWith(reactions: filtered);
      }).toList(),
    );
  }

  List<ChatMessage> _mergeMessages(
    List<ChatMessage> existing,
    List<ChatMessage> incoming,
  ) {
    final byId = <String, ChatMessage>{for (final m in existing) m.id: m};
    for (final m in incoming) {
      byId[m.id] = m;
    }
    final sorted = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }
}

final chatRoomProvider =
    NotifierProvider.autoDispose.family<ChatRoomNotifier, ChatRoomState, String>(
  ChatRoomNotifier.new,
);

final groupDetailsProvider =
    FutureProvider.autoDispose.family<GroupDetails, String>(
  (ref, conversationId) {
    return ref.read(chatRepositoryProvider).getGroupDetails(conversationId);
  },
);

class _MissingConfigChatRepository implements ChatRepository {
  static const _failure = ValidationFailure(
    'Supabase config missing. Run with --dart-define-from-file=env.json.',
  );

  @override
  Future<void> addGroupMembers({
    required String conversationId,
    required List<String> userIds,
  }) =>
      Future.error(_failure);

  @override
  Future<String> createGroup({
    required String title,
    List<String> memberIds = const [],
  }) =>
      Future.error(_failure);

  @override
  Future<GroupDetails> getGroupDetails(String conversationId) =>
      Future.error(_failure);

  @override
  Future<void> leaveGroup(String conversationId) => Future.error(_failure);

  @override
  Future<void> removeGroupMember({
    required String conversationId,
    required String targetUserId,
  }) =>
      Future.error(_failure);

  @override
  Future<void> setGroupMemberRole({
    required String conversationId,
    required String targetUserId,
    required GroupRole role,
  }) =>
      Future.error(_failure);

  @override
  Future<void> updateGroupProfile({
    required String conversationId,
    String? title,
    String? avatarUrl,
  }) =>
      Future.error(_failure);

  @override
  Future<String> uploadGroupAvatar({
    required String conversationId,
    required List<int> bytes,
    required String fileExtension,
  }) =>
      Future.error(_failure);

  @override
  Future<void> deleteMessage(String messageId) => Future.error(_failure);

  @override
  Future<List<ConversationSummary>> getConversations() =>
      Future.value(const []);

  @override
  Future<List<ChatMessage>> getMessages({
    required String conversationId,
    DateTime? before,
    int limit = 30,
  }) =>
      Future.value(const []);

  @override
  Future<String> getOrCreateDirectConversation(String peerUserId) =>
      Future.error(_failure);

  @override
  Future<PrivacySettings> getPrivacySettings() =>
      Future.value(const PrivacySettings());

  @override
  Future<String> getSignedAttachmentUrl(String bucketPath) =>
      Future.error(_failure);

  @override
  Future<void> heartbeatLastSeen() async {}

  @override
  Future<void> markConversationRead({
    required String conversationId,
    String? messageId,
  }) async {}

  @override
  Future<ChatMessage> sendAttachmentMessage({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required MessageType type,
    String caption = '',
    String? replyToMessageId,
  }) =>
      Future.error(_failure);

  @override
  Future<ChatMessage> sendTextMessage({
    required String conversationId,
    required String body,
    String? replyToMessageId,
  }) =>
      Future.error(_failure);

  @override
  Future<void> sendTyping({
    required String conversationId,
    required bool isTyping,
  }) async {}

  @override
  Future<void> toggleReaction({
    required String messageId,
    required String emoji,
  }) =>
      Future.error(_failure);

  @override
  Future<PrivacySettings> updatePrivacySettings(PrivacySettings settings) =>
      Future.error(_failure);

  @override
  Stream<ChatRealtimeEvent> watchConversation(String conversationId) =>
      const Stream.empty();

  @override
  Stream<void> watchConversationListChanges() => const Stream.empty();

  @override
  Stream<Set<String>> watchOnlineUserIds() =>
      Stream.value(const <String>{});
}
