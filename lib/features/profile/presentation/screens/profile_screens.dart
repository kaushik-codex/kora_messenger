import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_avatar.dart';
import '../../../../core/widgets/kora_state_views.dart';
import '../../../auth/presentation/providers/auth_providers.dart';

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeHandle =
        ref.watch(authControllerProvider).user?.username ?? 'me';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: buildShellTopActions(context),
      ),
      body: KoraEmptyState(
        icon: Icons.person_search_rounded,
        title: 'Find people by @handle',
        subtitle:
            'Directory search and user discovery will connect to Supabase profiles in Phase 3.',
        actionLabel: 'View my profile (@$activeHandle)',
        onAction: () => context.push(AppRoutes.profile(activeHandle)),
      ),
    );
  }
}

class SearchUsersScreen extends StatefulWidget {
  const SearchUsersScreen({super.key});

  @override
  State<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends State<SearchUsersScreen> {
  final _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _queryController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Search @handle or display name...',
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onChanged: (value) => setState(() => _query = value.trim()),
        ),
      ),
      body: KoraEmptyState(
        icon: Icons.alternate_email_rounded,
        title: _query.isEmpty ? 'Search Kora' : 'No live results for "$_query"',
        subtitle:
            'Case-insensitive handle lookup and display-name indexing arrive in Phase 3.',
      ),
    );
  }
}

class UserProfileScreen extends StatelessWidget {
  const UserProfileScreen({super.key, required this.handle});

  final String handle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text('@$handle')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Center(
            child: KoraAvatar(
              displayName: handle,
              radius: 40,
              isOnline: true,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '@$handle',
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Profile URL: /u/$handle',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push(AppRoutes.directChat('dm-$handle')),
                  icon: const Icon(Icons.chat_rounded),
                  label: const Text('Message'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      context.push(AppRoutes.meetingPreview('call-$handle')),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Call'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
