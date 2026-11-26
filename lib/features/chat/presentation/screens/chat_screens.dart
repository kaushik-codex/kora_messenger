import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_state_views.dart';

class ConversationListScreen extends StatelessWidget {
  const ConversationListScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
      body: KoraEmptyState(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No conversations yet',
        subtitle:
            'Real-time private and group conversations powered by Supabase Realtime will be connected in Phases 4 & 5.',
        actionLabel: 'Search users to chat',
        onAction: () => context.push(AppRoutes.search),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.newGroup),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('New chat'),
      ),
    );
  }
}

class PrivateChatScreen extends StatelessWidget {
  const PrivateChatScreen({super.key, required this.conversationId});

  final String conversationId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Chat · $conversationId'),
        actions: [
          IconButton(
            tooltip: 'Start video call',
            icon: const Icon(Icons.videocam_outlined),
            onPressed: () =>
                context.push(AppRoutes.meetingPreview(conversationId)),
          ),
        ],
      ),
      body: const KoraEmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Private conversation ready',
        subtitle:
            'Paginated history, typing indicators, replies, reactions, and attachments are implemented in Phase 4.',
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
