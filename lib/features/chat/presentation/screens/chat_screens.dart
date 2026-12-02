import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_avatar.dart';
import '../../../../core/widgets/kora_state_views.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../meetings/domain/entities/meeting_models.dart';
import '../../../meetings/presentation/providers/direct_call_provider.dart';
import '../../../meetings/presentation/providers/meeting_providers.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import '../../domain/entities/chat_models.dart';
import '../providers/chat_providers.dart';

class ConversationListScreen extends ConsumerWidget {
  const ConversationListScreen({super.key});

  String _formatTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    return '${local.month}/${local.day}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conversationsAsync = ref.watch(conversationsProvider);
    final onlineIds =
        ref.watch(onlineUserIdsProvider).asData?.value ?? const <String>{};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          IconButton(
            tooltip: 'New group',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => context.push(AppRoutes.newGroup),
          ),
          ...buildShellTopActions(context),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(conversationsProvider.notifier).refresh(),
        child: conversationsAsync.when(
          loading: () => const KoraSkeletonList(),
          error: (error, _) => KoraErrorState(
            message: error.toString(),
            onRetry: () => ref.read(conversationsProvider.notifier).refresh(),
          ),
          data: (conversations) {
            if (conversations.isEmpty) {
              return ListView(
                children: [
                  SizedBox(
                    height: MediaQuery.of(context).size.height * 0.65,
                    child: KoraEmptyState(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: 'No conversations yet',
                      subtitle:
                          'Start a 1:1 chat via search or create a group conversation.',
                      actionLabel: 'Create group',
                      onAction: () => context.push(AppRoutes.newGroup),
                    ),
                  ),
                ],
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              itemCount: conversations.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
              itemBuilder: (context, index) {
                final conv = conversations[index];
                final isOnline = conv.type == ConversationType.direct &&
                    conv.peerId != null &&
                    onlineIds.contains(conv.peerId) &&
                    conv.peerLastSeenAt != null;

                return ListTile(
                  leading: KoraAvatar(
                    displayName: conv.displayTitle,
                    avatarUrl: conv.displayAvatarUrl,
                    isOnline: isOnline,
                  ),
                  title: Text(
                    conv.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: conv.unreadCount > 0
                          ? FontWeight.w700
                          : FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    conv.lastMessagePreview ?? 'No messages yet',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _formatTime(conv.lastMessageAt),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (conv.unreadCount > 0) ...[
                        const SizedBox(height: 4),
                        Badge.count(count: conv.unreadCount),
                      ],
                    ],
                  ),
                  onTap: () {
                    final route = conv.type == ConversationType.group
                        ? AppRoutes.groupChat(conv.id)
                        : AppRoutes.directChat(conv.id);
                    context.push(route);
                  },
                );
              },
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.search),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New chat'),
      ),
    );
  }
}

class PrivateChatScreen extends ConsumerWidget {
  const PrivateChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conv = ref
        .watch(conversationsProvider)
        .asData
        ?.value
        .where((c) => c.id == conversationId)
        .firstOrNull;
    final onlineIds =
        ref.watch(onlineUserIdsProvider).asData?.value ?? const <String>{};
    final roomState = ref.watch(chatRoomProvider(conversationId));

    final isOnline = conv?.peerId != null &&
        onlineIds.contains(conv!.peerId) &&
        conv.peerLastSeenAt != null;

    final subtitle = roomState.isPeerTyping
        ? 'typing...'
        : isOnline
            ? 'Online'
            : (conv?.peerUsername != null ? '@${conv!.peerUsername}' : null);

    return _ConversationRoomScaffold(
      conversationId: conversationId,
      title: conv?.displayTitle ?? 'Private chat',
      subtitle: subtitle,
      highlightSubtitle: roomState.isPeerTyping || isOnline,
      isGroup: false,
      actions: [
        IconButton(
          tooltip: 'Start voice call',
          icon: const Icon(Icons.call_outlined),
          onPressed: conv?.peerId == null
              ? null
              : () => _startCall(
                    context,
                    ref,
                    peerId: conv!.peerId!,
                    peerName: conv.displayTitle,
                    isVideo: false,
                  ),
        ),
        IconButton(
          tooltip: 'Start video call',
          icon: const Icon(Icons.videocam_outlined),
          onPressed: conv?.peerId == null
              ? null
              : () => _startCall(
                    context,
                    ref,
                    peerId: conv!.peerId!,
                    peerName: conv.displayTitle,
                    isVideo: true,
                  ),
        ),
      ],
    );
  }

  Future<void> _startCall(
    BuildContext context,
    WidgetRef ref, {
    required String peerId,
    required String peerName,
    required bool isVideo,
  }) async {
    try {
      final call = await ref.read(meetingRepositoryProvider).startDirectCall(
            calleeId: peerId,
            callType: isVideo ? CallType.video : CallType.audio,
            conversationId: conversationId,
          );
      if (context.mounted) {
        context.push(
          AppRoutes.directCall(call.id),
          extra: DirectCallArgs(
            callId: call.id,
            roomId: call.roomId,
            peerName: peerName,
            isVideo: isVideo,
            isCaller: true,
          ),
        );
      }
    } on Failure catch (f) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    }
  }
}

class GroupChatScreen extends ConsumerWidget {
  const GroupChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailsAsync = ref.watch(groupDetailsProvider(conversationId));
    final conv = ref
        .watch(conversationsProvider)
        .asData
        ?.value
        .where((c) => c.id == conversationId)
        .firstOrNull;
    final roomState = ref.watch(chatRoomProvider(conversationId));
    final details = detailsAsync.asData?.value;

    final senderLabels = <String, String>{
      if (details != null)
        for (final m in details.members)
          m.userId: m.username?.isNotEmpty == true
              ? '@${m.username}'
              : m.effectiveName,
    };

    final title = details?.title ?? conv?.displayTitle ?? 'Group chat';
    final subtitle = roomState.isPeerTyping
        ? 'Someone is typing...'
        : details != null
            ? '${details.members.length} member(s)'
            : null;

    return _ConversationRoomScaffold(
      conversationId: conversationId,
      title: title,
      subtitle: subtitle,
      highlightSubtitle: roomState.isPeerTyping,
      isGroup: true,
      senderLabels: senderLabels,
      onTapTitle: () => context.push(AppRoutes.groupInfo(conversationId)),
      actions: [
        IconButton(
          tooltip: 'Group info',
          icon: const Icon(Icons.info_outline_rounded),
          onPressed: () => context.push(AppRoutes.groupInfo(conversationId)),
        ),
      ],
    );
  }
}

/// Shared real-time conversation UI used by both 1:1 and group chats.
class _ConversationRoomScaffold extends ConsumerStatefulWidget {
  const _ConversationRoomScaffold({
    required this.conversationId,
    required this.title,
    required this.isGroup,
    required this.actions,
    this.subtitle,
    this.highlightSubtitle = false,
    this.senderLabels = const {},
    this.onTapTitle,
  });

  final String conversationId;
  final String title;
  final String? subtitle;
  final bool highlightSubtitle;
  final bool isGroup;
  final Map<String, String> senderLabels;
  final VoidCallback? onTapTitle;
  final List<Widget> actions;

  @override
  ConsumerState<_ConversationRoomScaffold> createState() =>
      _ConversationRoomScaffoldState();
}

class _ConversationRoomScaffoldState
    extends ConsumerState<_ConversationRoomScaffold> {
  final _composerController = TextEditingController();
  final _scrollController = ScrollController();

  static const _quickEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _composerController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      ref
          .read(chatRoomProvider(widget.conversationId).notifier)
          .loadOlderMessages();
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (image == null) return;
    final bytes = await image.readAsBytes();
    final ext = image.name.split('.').last.toLowerCase();
    final mime = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    await ref
        .read(chatRoomProvider(widget.conversationId).notifier)
        .sendAttachment(
          bytes: bytes,
          fileName: image.name,
          mimeType: mime,
          type: MessageType.image,
          caption: _composerController.text,
        );
    _composerController.clear();
  }

  Future<void> _pickFile() async {
    final picked = await FilePicker.pickFile();
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 25 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File exceeds the 25 MB attachment limit.'),
          ),
        );
      }
      return;
    }
    await ref
        .read(chatRoomProvider(widget.conversationId).notifier)
        .sendAttachment(
          bytes: bytes,
          fileName: picked.name,
          mimeType: 'application/octet-stream',
          type: MessageType.file,
          caption: _composerController.text,
        );
    _composerController.clear();
  }

  Future<void> _openAttachment(ChatAttachment attachment) async {
    try {
      final url = attachment.signedUrl ??
          await ref
              .read(chatRepositoryProvider)
              .getSignedAttachmentUrl(attachment.bucketPath);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    }
  }

  void _showMessageActions(ChatMessage message, bool isMine) {
    final notifier = ref.read(chatRoomProvider(widget.conversationId).notifier);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!message.isDeleted)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: _quickEmojis
                      .map(
                        (emoji) => InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            notifier.toggleReaction(message.id, emoji);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 24),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (!message.isDeleted)
              ListTile(
                leading: const Icon(Icons.reply_rounded),
                title: const Text('Reply'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  notifier.setReplyTo(message);
                },
              ),
            if (!message.isDeleted && message.body.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy text'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: message.body));
                },
              ),
            if (isMine && !message.isDeleted)
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  'Delete message',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  notifier.deleteMessage(message.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final myUserId = ref.watch(authControllerProvider).user?.id;
    final roomState = ref.watch(chatRoomProvider(widget.conversationId));
    final byId = {for (final m in roomState.messages) m.id: m};

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: widget.onTapTitle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (widget.subtitle != null)
                Text(
                  widget.subtitle!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: widget.highlightSubtitle
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
            ],
          ),
        ),
        actions: widget.actions,
      ),
      body: Column(
        children: [
          if (roomState.errorMessage != null)
            MaterialBanner(
              content: Text(roomState.errorMessage!),
              actions: [
                TextButton(
                  onPressed: () => ref
                      .read(chatRoomProvider(widget.conversationId).notifier)
                      .reload(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          Expanded(
            child: roomState.isLoading
                ? const KoraSkeletonList(itemCount: 8)
                : roomState.messages.isEmpty
                    ? const KoraEmptyState(
                        icon: Icons.waving_hand_outlined,
                        title: 'Say hello',
                        subtitle:
                            'Messages are delivered in real time via Supabase Realtime.',
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.all(AppSpacing.md),
                        itemCount: roomState.messages.length +
                            (roomState.isLoadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= roomState.messages.length) {
                            return const Padding(
                              padding: EdgeInsets.all(AppSpacing.sm),
                              child: Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            );
                          }
                          final message = roomState.messages[index];
                          if (message.type == MessageType.system) {
                            return Center(
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.xs,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  message.body,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            );
                          }

                          final isMine = message.senderId == myUserId;
                          final replyTarget = message.replyToMessageId != null
                              ? byId[message.replyToMessageId]
                              : null;
                          final isReadByPeer = !widget.isGroup &&
                              isMine &&
                              roomState.peerLastReadAt != null &&
                              !message.createdAt
                                  .isAfter(roomState.peerLastReadAt!);

                          return _MessageBubble(
                            message: message,
                            isMine: isMine,
                            showReadReceipt: !widget.isGroup,
                            isReadByPeer: isReadByPeer,
                            senderLabel: (!isMine && widget.isGroup)
                                ? widget.senderLabels[message.senderId]
                                : null,
                            replyTarget: replyTarget,
                            onLongPress: () =>
                                _showMessageActions(message, isMine),
                            onTapAttachment: _openAttachment,
                            onTapReaction: (emoji) => ref
                                .read(
                                  chatRoomProvider(widget.conversationId)
                                      .notifier,
                                )
                                .toggleReaction(message.id, emoji),
                          );
                        },
                      ),
          ),
          if (roomState.replyTo != null)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Row(
                children: [
                  const Icon(Icons.reply_rounded, size: 18),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      roomState.replyTo!.body.isNotEmpty
                          ? roomState.replyTo!.body
                          : 'Attachment',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => ref
                        .read(chatRoomProvider(widget.conversationId).notifier)
                        .setReplyTo(null),
                  ),
                ],
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.xs,
                AppSpacing.sm,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  PopupMenuButton<String>(
                    tooltip: 'Attach media or file',
                    icon: const Icon(Icons.attach_file_rounded),
                    onSelected: (choice) {
                      if (choice == 'image') {
                        _pickImage();
                      } else if (choice == 'file') {
                        _pickFile();
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'image',
                        child: ListTile(
                          leading: Icon(Icons.image_outlined),
                          title: Text('Photo'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'file',
                        child: ListTile(
                          leading: Icon(Icons.insert_drive_file_outlined),
                          title: Text('Document / File'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: TextField(
                      controller: _composerController,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (value) => ref
                          .read(
                            chatRoomProvider(widget.conversationId).notifier,
                          )
                          .onComposerTextChanged(value),
                      decoration: const InputDecoration(
                        hintText: 'Message...',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: roomState.isSending
                        ? null
                        : () {
                            final text = _composerController.text;
                            _composerController.clear();
                            ref
                                .read(
                                  chatRoomProvider(widget.conversationId)
                                      .notifier,
                                )
                                .sendText(text);
                          },
                    icon: roomState.isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMine,
    required this.showReadReceipt,
    required this.isReadByPeer,
    required this.replyTarget,
    required this.onLongPress,
    required this.onTapAttachment,
    required this.onTapReaction,
    this.senderLabel,
  });

  final ChatMessage message;
  final bool isMine;
  final bool showReadReceipt;
  final bool isReadByPeer;
  final String? senderLabel;
  final ChatMessage? replyTarget;
  final VoidCallback onLongPress;
  final ValueChanged<ChatAttachment> onTapAttachment;
  final ValueChanged<String> onTapReaction;

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bubbleColor =
        isMine ? colorScheme.primaryContainer : colorScheme.surfaceContainerHigh;
    final textColor =
        isMine ? colorScheme.onPrimaryContainer : colorScheme.onSurface;

    final groupedReactions = <String, int>{};
    for (final r in message.reactions) {
      groupedReactions[r.emoji] = (groupedReactions[r.emoji] ?? 0) + 1;
    }

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.78,
          ),
          child: Column(
            crossAxisAlignment:
                isMine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: bubbleColor,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (senderLabel != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          senderLabel!,
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                    if (replyTarget != null && !message.isDeleted)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: colorScheme.surface.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          replyTarget!.isDeleted
                              ? 'Original message deleted'
                              : (replyTarget!.body.isNotEmpty
                                  ? replyTarget!.body
                                  : 'Attachment'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (message.isDeleted)
                      Text(
                        'Message deleted',
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: textColor.withValues(alpha: 0.7),
                        ),
                      )
                    else ...[
                      for (final attachment in message.attachments) ...[
                        if (attachment.isImage && attachment.signedUrl != null)
                          GestureDetector(
                            onTap: () => onTapAttachment(attachment),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(
                                attachment.signedUrl!,
                                height: 180,
                                fit: BoxFit.cover,
                              ),
                            ),
                          )
                        else
                          InkWell(
                            onTap: () => onTapAttachment(attachment),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.insert_drive_file_outlined),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    attachment.fileName,
                                    style: TextStyle(
                                      color: textColor,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 6),
                      ],
                      if (message.body.isNotEmpty)
                        Text(message.body, style: TextStyle(color: textColor)),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _formatTimestamp(message.createdAt),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: textColor.withValues(alpha: 0.7),
                                  ),
                        ),
                        if (isMine && showReadReceipt && !message.isDeleted) ...[
                          const SizedBox(width: 4),
                          Icon(
                            Icons.done_all_rounded,
                            size: 14,
                            color: isReadByPeer
                                ? colorScheme.primary
                                : textColor.withValues(alpha: 0.55),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (groupedReactions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Wrap(
                    spacing: 4,
                    children: groupedReactions.entries
                        .map(
                          (entry) => ActionChip(
                            label: Text('${entry.key} ${entry.value}'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => onTapReaction(entry.key),
                          ),
                        )
                        .toList(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _selectedMemberIds = <String>{};
  Uint8List? _avatarBytes;
  String? _avatarExt;
  bool _isCreating = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final parts = picked.name.split('.');
    setState(() {
      _avatarBytes = bytes;
      _avatarExt = parts.length > 1 ? parts.last : 'jpg';
    });
  }

  Future<void> _createGroup() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isCreating = true);
    try {
      final repo = ref.read(chatRepositoryProvider);
      final convId = await repo.createGroup(
        title: _nameController.text,
        memberIds: _selectedMemberIds.toList(),
      );
      if (_avatarBytes != null && _avatarExt != null) {
        await repo.uploadGroupAvatar(
          conversationId: convId,
          bytes: _avatarBytes!,
          fileExtension: _avatarExt!,
        );
      }
      ref.invalidate(conversationsProvider);
      if (mounted) {
        context.pushReplacement(AppRoutes.groupChat(convId));
      }
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _isCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final directoryAsync = ref.watch(discoverProfilesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('New group')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(44),
                onTap: _pickAvatar,
                child: CircleAvatar(
                  radius: 40,
                  backgroundColor:
                      Theme.of(context).colorScheme.primaryContainer,
                  backgroundImage:
                      _avatarBytes != null ? MemoryImage(_avatarBytes!) : null,
                  child: _avatarBytes == null
                      ? const Icon(Icons.add_a_photo_outlined, size: 28)
                      : null,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Group name',
                hintText: 'Product Engineering',
                prefixIcon: Icon(Icons.groups_outlined),
              ),
              validator: (v) {
                final len = v?.trim().length ?? 0;
                if (len < 2 || len > 80) {
                  return 'Enter 2–80 characters for the group name.';
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Add members (${_selectedMemberIds.length} selected)',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            directoryAsync.when(
              loading: () => const KoraSkeletonList(itemCount: 3),
              error: (e, _) => Text(e.toString()),
              data: (profiles) {
                if (profiles.isEmpty) {
                  return Text(
                    'No other users found yet. You can create the group now and invite members later.',
                    style: Theme.of(context).textTheme.bodySmall,
                  );
                }
                return Column(
                  children: profiles
                      .map(
                        (profile) => CheckboxListTile(
                          value: _selectedMemberIds.contains(profile.id),
                          secondary: KoraAvatar(
                            displayName: profile.effectiveName,
                            avatarUrl: profile.avatarUrl,
                          ),
                          title: Text(profile.effectiveName),
                          subtitle: Text('@${profile.username ?? ''}'),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _selectedMemberIds.add(profile.id);
                              } else {
                                _selectedMemberIds.remove(profile.id);
                              }
                            });
                          },
                        ),
                      )
                      .toList(),
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
            KoraPrimaryButton(
              label: 'Create group',
              isLoading: _isCreating,
              onPressed: _createGroup,
            ),
          ],
        ),
      ),
    );
  }
}

class GroupInfoScreen extends ConsumerStatefulWidget {
  const GroupInfoScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  ConsumerState<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends ConsumerState<GroupInfoScreen> {
  bool _busy = false;

  Future<void> _editTitle(GroupDetails details) async {
    final controller = TextEditingController(text: details.title);
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename group'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Group name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null || updated.isEmpty) return;

    await _runAction(() async {
      await ref.read(chatRepositoryProvider).updateGroupProfile(
            conversationId: widget.conversationId,
            title: updated,
          );
    });
  }

  Future<void> _changeAvatar() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final parts = picked.name.split('.');
    final ext = parts.length > 1 ? parts.last : 'jpg';

    await _runAction(() async {
      await ref.read(chatRepositoryProvider).uploadGroupAvatar(
            conversationId: widget.conversationId,
            bytes: bytes,
            fileExtension: ext,
          );
    });
  }

  Future<void> _addMembersDialog(GroupDetails details) async {
    final existingIds = details.members.map((m) => m.userId).toSet();
    final candidates = (await ref.read(discoverProfilesProvider.future))
        .where((p) => !existingIds.contains(p.id))
        .toList();

    if (!mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No additional users available to add.')),
      );
      return;
    }

    final selected = <String>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Add members'),
          content: SizedBox(
            width: 320,
            child: ListView(
              shrinkWrap: true,
              children: candidates
                  .map(
                    (UserProfile profile) => CheckboxListTile(
                      value: selected.contains(profile.id),
                      title: Text(profile.effectiveName),
                      subtitle: Text('@${profile.username ?? ''}'),
                      onChanged: (checked) {
                        setDialogState(() {
                          if (checked == true) {
                            selected.add(profile.id);
                          } else {
                            selected.remove(profile.id);
                          }
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || selected.isEmpty) return;
    await _runAction(() async {
      await ref.read(chatRepositoryProvider).addGroupMembers(
            conversationId: widget.conversationId,
            userIds: selected.toList(),
          );
    });
  }

  Future<void> _leaveGroup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave group?'),
        content: const Text(
          'You will stop receiving messages from this group.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _runAction(() async {
      await ref
          .read(chatRepositoryProvider)
          .leaveGroup(widget.conversationId);
      ref.invalidate(conversationsProvider);
      if (mounted) {
        context.go(AppRoutes.chats);
      }
    });
  }

  Future<void> _runAction(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(groupDetailsProvider(widget.conversationId));
      ref.invalidate(conversationsProvider);
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myUserId = ref.watch(authControllerProvider).user?.id;
    final detailsAsync = ref.watch(groupDetailsProvider(widget.conversationId));

    return Scaffold(
      appBar: AppBar(title: const Text('Group info')),
      body: detailsAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 4),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () =>
              ref.invalidate(groupDetailsProvider(widget.conversationId)),
        ),
        data: (details) {
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Center(
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    KoraAvatar(
                      displayName: details.title,
                      avatarUrl: details.avatarUrl,
                      radius: 44,
                    ),
                    if (details.isAdmin)
                      IconButton.filledTonal(
                        tooltip: 'Change group photo',
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        onPressed: _busy ? null : _changeAvatar,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      details.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (details.isAdmin)
                    IconButton(
                      tooltip: 'Rename group',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: _busy ? null : () => _editTitle(details),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Members (${details.members.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (details.isAdmin)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _addMembersDialog(details),
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: const Text('Add'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              ...details.members.map((member) {
                final isSelf = member.userId == myUserId;
                final canRemove = !isSelf &&
                    ((details.isOwner && member.role != GroupRole.owner) ||
                        (details.myRole == GroupRole.admin &&
                            member.role == GroupRole.member));
                final canToggleAdmin =
                    details.isOwner && !isSelf && member.role != GroupRole.owner;

                return Card(
                  margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: ListTile(
                    leading: KoraAvatar(
                      displayName: member.effectiveName,
                      avatarUrl: member.avatarUrl,
                    ),
                    title: Text(
                      isSelf
                          ? '${member.effectiveName} (You)'
                          : member.effectiveName,
                    ),
                    subtitle: Text(
                      '${member.username != null ? '@${member.username} · ' : ''}'
                      '${member.role.name.toUpperCase()}',
                    ),
                    trailing: (canRemove || canToggleAdmin)
                        ? PopupMenuButton<String>(
                            onSelected: (action) async {
                              final repo = ref.read(chatRepositoryProvider);
                              if (action == 'promote') {
                                await _runAction(
                                  () => repo.setGroupMemberRole(
                                    conversationId: widget.conversationId,
                                    targetUserId: member.userId,
                                    role: GroupRole.admin,
                                  ),
                                );
                              } else if (action == 'demote') {
                                await _runAction(
                                  () => repo.setGroupMemberRole(
                                    conversationId: widget.conversationId,
                                    targetUserId: member.userId,
                                    role: GroupRole.member,
                                  ),
                                );
                              } else if (action == 'remove') {
                                await _runAction(
                                  () => repo.removeGroupMember(
                                    conversationId: widget.conversationId,
                                    targetUserId: member.userId,
                                  ),
                                );
                              }
                            },
                            itemBuilder: (_) => [
                              if (canToggleAdmin &&
                                  member.role == GroupRole.member)
                                const PopupMenuItem(
                                  value: 'promote',
                                  child: Text('Make admin'),
                                ),
                              if (canToggleAdmin &&
                                  member.role == GroupRole.admin)
                                const PopupMenuItem(
                                  value: 'demote',
                                  child: Text('Remove admin'),
                                ),
                              if (canRemove)
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove from group'),
                                ),
                            ],
                          )
                        : null,
                  ),
                );
              }),
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _busy ? null : _leaveGroup,
                icon: const Icon(Icons.exit_to_app_rounded),
                label: const Text('Leave group'),
              ),
            ],
          );
        },
      ),
    );
  }
}
