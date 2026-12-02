import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/utils/validators.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_avatar.dart';
import '../../../../core/widgets/kora_state_views.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../chat/presentation/providers/chat_providers.dart';
import '../../../meetings/domain/entities/meeting_models.dart';
import '../../../meetings/presentation/providers/direct_call_provider.dart';
import '../../../meetings/presentation/providers/meeting_providers.dart';
import '../../domain/entities/user_profile.dart';
import '../providers/profile_providers.dart';

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeHandle =
        ref.watch(authControllerProvider).user?.username ?? 'me';
    final myProfileAsync = ref.watch(myProfileProvider);
    final directoryAsync = ref.watch(discoverProfilesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: buildShellTopActions(context),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(myProfileProvider.notifier).refresh();
          await ref.read(discoverProfilesProvider.notifier).refresh();
        },
        child: directoryAsync.when(
          loading: () => const KoraSkeletonList(),
          error: (error, _) => KoraErrorState(
            message: error.toString(),
            onRetry: () =>
                ref.read(discoverProfilesProvider.notifier).refresh(),
          ),
          data: (profiles) {
            final myProfile = myProfileAsync.asData?.value;
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                Card(
                  child: ListTile(
                    leading: KoraAvatar(
                      displayName: myProfile?.effectiveName ?? activeHandle,
                      avatarUrl: myProfile?.avatarUrl,
                      isOnline: true,
                    ),
                    title: Text(myProfile?.effectiveName ?? '@$activeHandle'),
                    subtitle: Text(
                      myProfile?.hasUsername == true
                          ? '@${myProfile!.username} · Tap to view profile'
                          : '@$activeHandle',
                    ),
                    trailing: IconButton(
                      tooltip: 'Edit profile',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => context.push(AppRoutes.editProfile),
                    ),
                    onTap: () => context.push(
                      AppRoutes.profile(myProfile?.username ?? activeHandle),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  'People on ${AppConstants.appName}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AppSpacing.xs),
                if (profiles.isEmpty)
                  KoraEmptyState(
                    icon: Icons.person_search_rounded,
                    title: 'No other handles found yet',
                    subtitle:
                        'Search by @handle or display name once more users join.',
                    actionLabel: 'Search directory',
                    onAction: () => context.push(AppRoutes.search),
                  )
                else
                  ...profiles.map(
                    (profile) => _ProfileListTile(profile: profile),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class SearchUsersScreen extends ConsumerStatefulWidget {
  const SearchUsersScreen({super.key});

  @override
  ConsumerState<SearchUsersScreen> createState() => _SearchUsersScreenState();
}

class _SearchUsersScreenState extends ConsumerState<SearchUsersScreen> {
  final _queryController = TextEditingController();

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searchState = ref.watch(userSearchControllerProvider);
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
          onChanged: (value) => ref
              .read(userSearchControllerProvider.notifier)
              .onQueryChanged(value),
        ),
        actions: [
          if (searchState.query.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close_rounded),
              onPressed: () {
                _queryController.clear();
                ref.read(userSearchControllerProvider.notifier).onQueryChanged(
                      '',
                    );
              },
            ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (searchState.query.isEmpty) {
            return const KoraEmptyState(
              icon: Icons.alternate_email_rounded,
              title: 'Search Kora',
              subtitle:
                  'Type a @handle (like @kaushik) or a display name to find people.',
            );
          }
          if (searchState.isLoading && searchState.results.isEmpty) {
            return const KoraSkeletonList(itemCount: 5);
          }
          if (searchState.errorMessage != null) {
            return KoraErrorState(
              message: searchState.errorMessage!,
              onRetry: () => ref
                  .read(userSearchControllerProvider.notifier)
                  .onQueryChanged(searchState.query),
            );
          }
          if (searchState.results.isEmpty) {
            return KoraEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No users found for "${searchState.query}"',
              subtitle: 'Check the spelling of the @handle or display name.',
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: searchState.results.length,
            itemBuilder: (context, index) =>
                _ProfileListTile(profile: searchState.results[index]),
          );
        },
      ),
    );
  }
}

class UserProfileScreen extends ConsumerWidget {
  const UserProfileScreen({super.key, required this.handle});

  final String handle;

  Future<void> _copyLink(BuildContext context, String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied $url')),
      );
    }
  }

  Future<void> _blockUser(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Block @${profile.username ?? handle}?'),
        content: const Text(
          'Blocked users will be hidden from discovery and search and prevented from contacting you.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Block'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await ref.read(profileRepositoryProvider).blockUser(profile.id);
      ref.invalidate(discoverProfilesProvider);
      ref.invalidate(blockedUsersProvider);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Blocked @${profile.username ?? handle}')),
        );
        context.pop();
      }
    } on Failure catch (f) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    }
  }

  Future<void> _reportUser(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    String selectedReason = 'Spam or unwanted contact';
    final detailsController = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Report @${profile.username ?? handle}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedReason,
                items: const [
                  DropdownMenuItem(
                    value: 'Spam or unwanted contact',
                    child: Text('Spam or unwanted contact'),
                  ),
                  DropdownMenuItem(
                    value: 'Harassment or abuse',
                    child: Text('Harassment or abuse'),
                  ),
                  DropdownMenuItem(
                    value: 'Impersonation',
                    child: Text('Impersonation'),
                  ),
                  DropdownMenuItem(
                    value: 'Other',
                    child: Text('Other'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => selectedReason = value);
                  }
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: detailsController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Details (optional)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );

    final details = detailsController.text;
    detailsController.dispose();
    if (submitted != true) return;

    try {
      await ref.read(profileRepositoryProvider).reportUser(
            userId: profile.id,
            reason: selectedReason,
            details: details,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report submitted. Thank you.')),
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final config = ref.watch(appConfigProvider);
    final authUser = ref.watch(authControllerProvider).user;
    final profileAsync = ref.watch(profileByHandleProvider(handle));

    return Scaffold(
      appBar: AppBar(title: Text('@$handle')),
      body: profileAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 3),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.invalidate(profileByHandleProvider(handle)),
        ),
        data: (profile) {
          if (profile == null) {
            return KoraEmptyState(
              icon: Icons.person_off_outlined,
              title: '@$handle not found',
              subtitle:
                  'This handle has not been claimed yet or is unavailable.',
            );
          }

          final isSelf = authUser?.id == profile.id;
          final shareUrl = profile.shareableProfileUrl(config.appLinkHost);

          return ListView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              Center(
                child: KoraAvatar(
                  displayName: profile.effectiveName,
                  avatarUrl: profile.avatarUrl,
                  radius: 44,
                  isOnline: true,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                profile.effectiveName,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                '@${profile.username ?? handle}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
                textAlign: TextAlign.center,
              ),
              if (profile.bio.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  profile.bio,
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(shareUrl),
                  subtitle: const Text('Shareable profile link'),
                  trailing: Wrap(
                    spacing: 4,
                    children: [
                      IconButton(
                        tooltip: 'Copy profile link',
                        icon: const Icon(Icons.copy_rounded),
                        onPressed: () => _copyLink(context, shareUrl),
                      ),
                      IconButton(
                        tooltip: 'Share profile',
                        icon: const Icon(Icons.share_outlined),
                        onPressed: () => SharePlus.instance.share(
                          ShareParams(
                            text: 'Connect with me on Kora: $shareUrl',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (isSelf)
                KoraPrimaryButton(
                  label: 'Edit profile',
                  icon: Icons.edit_outlined,
                  onPressed: () => context.push(AppRoutes.editProfile),
                )
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          try {
                            final convId = await ref
                                .read(chatRepositoryProvider)
                                .getOrCreateDirectConversation(profile.id);
                            ref.invalidate(conversationsProvider);
                            if (context.mounted) {
                              context.push(AppRoutes.directChat(convId));
                            }
                          } on Failure catch (f) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(f.message)),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.chat_rounded),
                        label: const Text('Message'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            final call = await ref
                                .read(meetingRepositoryProvider)
                                .startDirectCall(
                                  calleeId: profile.id,
                                  callType: CallType.video,
                                );
                            if (context.mounted) {
                              context.push(
                                AppRoutes.directCall(call.id),
                                extra: DirectCallArgs(
                                  callId: call.id,
                                  roomId: call.roomId,
                                  peerName: profile.effectiveName,
                                  isVideo: true,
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
                        },
                        icon: const Icon(Icons.videocam_outlined),
                        label: const Text('Call'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => _blockUser(context, ref, profile),
                      icon: Icon(
                        Icons.block_rounded,
                        color: theme.colorScheme.error,
                      ),
                      label: Text(
                        'Block',
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    TextButton.icon(
                      onPressed: () => _reportUser(context, ref, profile),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Report'),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _displayNameController = TextEditingController();
  final _bioController = TextEditingController();
  final _handleController = TextEditingController();
  bool _initialized = false;
  bool _isSaving = false;
  bool _isUploadingAvatar = false;

  @override
  void dispose() {
    _displayNameController.dispose();
    _bioController.dispose();
    _handleController.dispose();
    super.dispose();
  }

  void _populateOnce(UserProfile? profile) {
    if (_initialized || profile == null) return;
    _displayNameController.text = profile.displayName;
    _bioController.text = profile.bio;
    _handleController.text = profile.username ?? '';
    _initialized = true;
  }

  Future<void> _pickAvatar() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;

    setState(() => _isUploadingAvatar = true);
    try {
      final bytes = await picked.readAsBytes();
      final parts = picked.name.split('.');
      final ext = parts.length > 1 ? parts.last : 'jpg';
      await ref.read(myProfileProvider.notifier).uploadAvatar(
            bytes: bytes,
            fileExtension: ext,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile photo updated.')),
        );
      }
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
      }
    }
  }

  Future<void> _save(UserProfile? current) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSaving = true);
    try {
      final notifier = ref.read(myProfileProvider.notifier);
      final requestedHandle =
          AppValidators.normalizeHandle(_handleController.text);
      if (requestedHandle.isNotEmpty &&
          requestedHandle != (current?.username ?? '')) {
        await notifier.reserveUsername(requestedHandle);
      }
      await notifier.updateProfile(
        displayName: _displayNameController.text,
        bio: _bioController.text,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile saved.')),
        );
        context.pop();
      }
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(myProfileProvider);
    final checkState = ref.watch(usernameCheckControllerProvider);
    final profile = profileAsync.asData?.value;
    _populateOnce(profile);

    final now = DateTime.now().toUtc();
    final canChangeHandle = profile?.canChangeUsernameAt(now) ?? true;
    final cooldownDays = profile?.daysUntilUsernameChange(now) ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: profileAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 3),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.read(myProfileProvider.notifier).refresh(),
        ),
        data: (loaded) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          KoraAvatar(
                            displayName: loaded?.effectiveName ?? 'Kora',
                            avatarUrl: loaded?.avatarUrl,
                            radius: 44,
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _isUploadingAvatar ? null : _pickAvatar,
                            icon: _isUploadingAvatar
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.camera_alt_outlined, size: 16),
                            label: const Text('Photo'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextFormField(
                      controller: _displayNameController,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      validator: (v) => (v?.trim().length ?? 0) < 2
                          ? 'Enter at least 2 characters.'
                          : null,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _bioController,
                      maxLines: 3,
                      maxLength: 200,
                      decoration: const InputDecoration(
                        labelText: 'Bio',
                        hintText: 'Tell people what you are working on',
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextFormField(
                      controller: _handleController,
                      enabled: canChangeHandle,
                      onChanged: (value) => ref
                          .read(usernameCheckControllerProvider.notifier)
                          .onInputChanged(value),
                      decoration: InputDecoration(
                        labelText: 'Username',
                        prefixText: '@',
                        helperText: canChangeHandle
                            ? 'Changes are limited to once every ${AppConstants.usernameChangeCooldownDays} days.'
                            : 'You can change your handle again in $cooldownDays day(s).',
                      ),
                      validator: AppValidators.username,
                    ),
                    if (checkState.availability != null &&
                        _handleController.text.trim() !=
                            (loaded?.username ?? '')) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        checkState.availability!.available
                            ? '@${checkState.availability!.normalized} is available'
                            : (checkState.availability!.reason ??
                                'Handle unavailable'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: checkState.availability!.available
                                  ? const Color(0xFF16A34A)
                                  : Theme.of(context).colorScheme.error,
                            ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    KoraPrimaryButton(
                      label: 'Save changes',
                      isLoading: _isSaving,
                      onPressed: () => _save(loaded),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ProfileListTile extends StatelessWidget {
  const _ProfileListTile({required this.profile});

  final UserProfile profile;

  @override
  Widget build(BuildContext context) {
    final handle = profile.username ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: ListTile(
        leading: KoraAvatar(
          displayName: profile.effectiveName,
          avatarUrl: profile.avatarUrl,
        ),
        title: Text(profile.effectiveName),
        subtitle: Text(
          handle.isNotEmpty ? '@$handle' : profile.bio,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: handle.isEmpty
            ? null
            : () => context.push(AppRoutes.profile(handle)),
      ),
    );
  }
}
