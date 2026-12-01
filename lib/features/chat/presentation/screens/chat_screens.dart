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
                          'Find someone by their @handle to start a real-time private chat.',
                      actionLabel: 'Search users to chat',
                      onAction: () => context.push(AppRoutes.search),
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
                final isOnline = conv.peerId != null &&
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

class PrivateChatScreen extends ConsumerStatefulWidget {
  const PrivateChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  ConsumerState<PrivateChatScreen> createState() => _PrivateChatScreenState();
}

class _PrivateChatScreenState extends ConsumerState<PrivateChatScreen> {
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
          const SnackBar(content: Text('File exceeds the 25 MB attachment limit.')),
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
    final conv = ref
        .watch(conversationsProvider)
        .asData
        ?.value
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    final onlineIds =
        ref.watch(onlineUserIdsProvider).asData?.value ?? const <String>{};

    final isOnline = conv?.peerId != null &&
        onlineIds.contains(conv!.peerId) &&
        conv.peerLastSeenAt != null;

    final subtitle = roomState.isPeerTyping
        ? 'typing...'
        : isOnline
            ? 'Online'
            : (conv?.peerUsername != null ? '@${conv!.peerUsername}' : null);

    final byId = {for (final m in roomState.messages) m.id: m};

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              conv?.displayTitle ?? 'Private chat',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: roomState.isPeerTyping || isOnline
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Start video call',
            icon: const Icon(Icons.videocam_outlined),
            onPressed: () =>
                context.push(AppRoutes.meetingPreview(widget.conversationId)),
          ),
        ],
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
                          final isMine = message.senderId == myUserId;
                          final replyTarget = message.replyToMessageId != null
                              ? byId[message.replyToMessageId]
                              : null;
                          final isReadByPeer = isMine &&
                              roomState.peerLastReadAt != null &&
                              !message.createdAt
                                  .isAfter(roomState.peerLastReadAt!);

                          return _MessageBubble(
                            message: message,
                            isMine: isMine,
                            isReadByPeer: isReadByPeer,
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
    required this.isReadByPeer,
    required this.replyTarget,
    required this.onLongPress,
    required this.onTapAttachment,
    required this.onTapReaction,
  });

  final ChatMessage message;
  final bool isMine;
  final bool isReadByPeer;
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
                        if (isMine && !message.isDeleted) ...[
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

class GroupChatScreen extends StatelessWidget {
  const GroupChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Group · $conversationId')),
      body: const KoraEmptyState(
        icon: Icons.groups_outlined,
        title: 'Group conversation ready',
        subtitle:
            'Group membership, admin permissions, and group media sharing are implemented in Phase 5.',
      ),
    );
  }
}

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New group')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Group name',
                hintText: 'Product Engineering',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            KoraPrimaryButton(
              label: 'Preview group chat',
              onPressed: () {
                final slug = _nameController.text.trim().isEmpty
                    ? 'draft-group'
                    : _nameController.text
                        .trim()
                        .toLowerCase()
                        .replaceAll(RegExp(r'\s+'), '-');
                context.pushReplacement(AppRoutes.groupChat(slug));
              },
            ),
          ],
        ),
      ),
    );
  }
}
