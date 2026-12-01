import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/di/app_providers.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/kora_avatar.dart';
import '../../../../core/widgets/kora_state_views.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../chat/domain/entities/chat_models.dart';
import '../../../chat/presentation/providers/chat_providers.dart';
import '../../../profile/presentation/providers/profile_providers.dart';

class AccountSettingsScreen extends ConsumerWidget {
  const AccountSettingsScreen({super.key});

  Future<void> _showChangePasswordDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final formKey = GlobalKey<FormState>();
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change password'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: passwordController,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
                validator: AppValidators.password,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: confirmController,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Confirm new password'),
                validator: (value) => value == passwordController.text
                    ? null
                    : 'Passwords do not match.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final ok = await ref
          .read(authControllerProvider.notifier)
          .updatePassword(newPassword: passwordController.text);
      if (context.mounted) {
        final msg = ok
            ? 'Password updated.'
            : (ref.read(authControllerProvider).errorMessage ??
                'Failed to update password.');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    }

    passwordController.dispose();
    confirmController.dispose();
  }

  Future<void> _confirmDeleteAccount(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final confirmController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete account permanently?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This removes your profile, handle, and session permanently. Type DELETE to confirm.',
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: confirmController,
              decoration: const InputDecoration(hintText: 'DELETE'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () {
              if (confirmController.text.trim() == 'DELETE') {
                Navigator.of(dialogContext).pop(true);
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    confirmController.dispose();

    if (confirmed == true) {
      final deleted =
          await ref.read(authControllerProvider.notifier).deleteAccount();
      if (!deleted && context.mounted) {
        final error = ref.read(authControllerProvider).errorMessage ??
            'Account deletion failed.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final user = authState.user;
    final themeMode = ref.watch(themeModeProvider);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Account settings')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          ListTile(
            leading: const Icon(Icons.alternate_email_rounded),
            title: Text('@${user?.username ?? 'unset'}'),
            subtitle: Text(
              user?.displayName.isNotEmpty == true
                  ? user!.displayName
                  : 'Public social handle',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.mail_outline_rounded),
            title: Text(user?.email ?? 'Private email'),
            subtitle: Text(
              user?.emailConfirmed == true
                  ? 'Private · Email verified (never shown publicly)'
                  : 'Private · Verification pending',
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Edit profile & @handle'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.editProfile),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Privacy settings'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.privacySettings),
          ),
          ListTile(
            leading: const Icon(Icons.password_rounded),
            title: const Text('Change password'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: authState.isBusy
                ? null
                : () => _showChangePasswordDialog(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Appearance'),
            trailing: DropdownButton<ThemeMode>(
              value: themeMode,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(
                  value: ThemeMode.system,
                  child: Text('System'),
                ),
                DropdownMenuItem(
                  value: ThemeMode.light,
                  child: Text('Light'),
                ),
                DropdownMenuItem(
                  value: ThemeMode.dark,
                  child: Text('Dark'),
                ),
              ],
              onChanged: (mode) {
                if (mode != null) {
                  ref.read(themeModeProvider.notifier).setThemeMode(mode);
                }
              },
            ),
          ),
          const Divider(),
          ListTile(
            leading: Icon(Icons.logout_rounded, color: colorScheme.error),
            title: Text(
              'Sign out',
              style: TextStyle(color: colorScheme.error),
            ),
            onTap: authState.isBusy
                ? null
                : () => ref.read(authControllerProvider.notifier).signOut(),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever_rounded, color: colorScheme.error),
            title: Text(
              'Delete account',
              style: TextStyle(color: colorScheme.error),
            ),
            subtitle: const Text('Permanently delete your Kora account'),
            onTap: authState.isBusy
                ? null
                : () => _confirmDeleteAccount(context, ref),
          ),
        ],
      ),
    );
  }
}

class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(privacySettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Privacy settings')),
      body: settingsAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 3),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.invalidate(privacySettingsProvider),
        ),
        data: (settings) {
          final notifier = ref.read(privacySettingsProvider.notifier);
          return ListView(
            children: [
              SwitchListTile(
                title: const Text('Read receipts'),
                subtitle: const Text(
                  'Let contacts see when you have read their messages',
                ),
                value: settings.readReceiptsEnabled,
                onChanged: (value) => notifier.updateSettings(
                  settings.copyWith(readReceiptsEnabled: value),
                ),
              ),
              ListTile(
                title: const Text('Last seen & online presence'),
                subtitle: Text(
                  switch (settings.lastSeenVisibility) {
                    LastSeenVisibility.everyone => 'Everyone',
                    LastSeenVisibility.contacts => 'Contacts only',
                    LastSeenVisibility.nobody => 'Nobody',
                  },
                ),
                trailing: DropdownButton<LastSeenVisibility>(
                  value: settings.lastSeenVisibility,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(
                      value: LastSeenVisibility.everyone,
                      child: Text('Everyone'),
                    ),
                    DropdownMenuItem(
                      value: LastSeenVisibility.contacts,
                      child: Text('Contacts'),
                    ),
                    DropdownMenuItem(
                      value: LastSeenVisibility.nobody,
                      child: Text('Nobody'),
                    ),
                  ],
                  onChanged: (vis) {
                    if (vis != null) {
                      notifier.updateSettings(
                        settings.copyWith(lastSeenVisibility: vis),
                      );
                    }
                  },
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.block_rounded),
                title: const Text('Blocked users'),
                subtitle: const Text('Manage accounts you have blocked'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push(AppRoutes.blockedUsers),
              ),
            ],
          );
        },
      ),
    );
  }
}

class BlockedUsersScreen extends ConsumerWidget {
  const BlockedUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blockedAsync = ref.watch(blockedUsersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked users')),
      body: blockedAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 4),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.invalidate(blockedUsersProvider),
        ),
        data: (entries) {
          if (entries.isEmpty) {
            return const KoraEmptyState(
              icon: Icons.verified_user_outlined,
              title: 'No blocked users',
              subtitle: 'Accounts you block will appear here.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final entry = entries[index];
              return Card(
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: ListTile(
                  leading: KoraAvatar(
                    displayName: entry.label,
                    avatarUrl: entry.avatarUrl,
                  ),
                  title: Text(entry.label),
                  subtitle: entry.displayName.isNotEmpty
                      ? Text(entry.displayName)
                      : null,
                  trailing: TextButton(
                    onPressed: () => ref
                        .read(blockedUsersProvider.notifier)
                        .unblock(entry.userId),
                    child: const Text('Unblock'),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
