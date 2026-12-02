import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_avatar.dart';
import '../../../../core/widgets/kora_state_views.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../profile/presentation/providers/profile_providers.dart';
import '../../data/services/zego_rtc_service.dart';
import '../../domain/entities/meeting_models.dart';
import '../providers/direct_call_provider.dart';
import '../providers/meeting_providers.dart';

String formatCallDuration(int seconds) {
  final mins = (seconds ~/ 60).toString().padLeft(2, '0');
  final secs = (seconds % 60).toString().padLeft(2, '0');
  return '$mins:$secs';
}

class MeetingDashboardScreen extends ConsumerStatefulWidget {
  const MeetingDashboardScreen({super.key});

  @override
  ConsumerState<MeetingDashboardScreen> createState() =>
      _MeetingDashboardScreenState();
}

class _MeetingDashboardScreenState
    extends ConsumerState<MeetingDashboardScreen> {
  final _roomCodeController = TextEditingController();
  bool _creatingInstant = false;

  @override
  void dispose() {
    _roomCodeController.dispose();
    super.dispose();
  }

  String _extractRoomCode(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.last;
    }
    return trimmed;
  }

  Future<void> _startInstantMeeting() async {
    setState(() => _creatingInstant = true);
    try {
      final meeting = await ref.read(meetingRepositoryProvider).createMeeting(
            title: 'Instant Meeting',
          );
      ref.invalidate(myMeetingsProvider);
      if (mounted) {
        context.push(AppRoutes.meetingPreview(meeting.roomCode));
      }
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _creatingInstant = false);
    }
  }

  void _openRoomPreview() {
    final code = _extractRoomCode(_roomCodeController.text);
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a meeting code or link to preview.'),
        ),
      );
      return;
    }
    context.push(AppRoutes.meetingPreview(code));
  }

  @override
  Widget build(BuildContext context) {
    final meetingsAsync = ref.watch(myMeetingsProvider);
    final host = ref.watch(appConfigProvider).appLinkHost;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Meetings'),
        actions: buildShellTopActions(context),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(myMeetingsProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Row(
              children: [
                Expanded(
                  child: KoraPrimaryButton(
                    label: 'Instant meeting',
                    icon: Icons.bolt_rounded,
                    isLoading: _creatingInstant,
                    onPressed: _startInstantMeeting,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.push(AppRoutes.createMeeting),
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Customize'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _roomCodeController,
              decoration: const InputDecoration(
                labelText: 'Join with meeting code or link',
                hintText: 'kora-abc12345 or https://kora.app/meeting/...',
                prefixIcon: Icon(Icons.link_rounded),
              ),
              onSubmitted: (_) => _openRoomPreview(),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: _openRoomPreview,
              child: const Text('Open meeting preview'),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Your meetings',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            meetingsAsync.when(
              loading: () => const SizedBox(
                height: 180,
                child: KoraSkeletonList(itemCount: 3),
              ),
              error: (error, _) => KoraErrorState(
                message: error.toString(),
                onRetry: () => ref.read(myMeetingsProvider.notifier).refresh(),
              ),
              data: (meetings) {
                if (meetings.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Text(
                      'No meetings created yet. Start an instant meeting above.',
                    ),
                  );
                }
                return Column(
                  children: meetings.map((meeting) {
                    final ended = meeting.status == MeetingStatus.ended;
                    return Card(
                      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: ListTile(
                        leading: CircleAvatar(
                          child: Icon(
                            ended
                                ? Icons.videocam_off_outlined
                                : Icons.video_camera_front_rounded,
                          ),
                        ),
                        title: Text(meeting.title),
                        subtitle: Text(
                          '${meeting.roomCode} · ${meeting.status.name}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Share invite',
                          icon: const Icon(Icons.share_outlined),
                          onPressed: () => SharePlus.instance.share(
                            ShareParams(
                              text:
                                  'Join "${meeting.title}" on Kora: ${meeting.shareableUrl(host)}',
                            ),
                          ),
                        ),
                        onTap: () => context
                            .push(AppRoutes.meetingPreview(meeting.roomCode)),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class CreateMeetingScreen extends ConsumerStatefulWidget {
  const CreateMeetingScreen({super.key});

  @override
  ConsumerState<CreateMeetingScreen> createState() =>
      _CreateMeetingScreenState();
}

class _CreateMeetingScreenState extends ConsumerState<CreateMeetingScreen> {
  final _titleController = TextEditingController();
  MeetingAccessMode _accessMode = MeetingAccessMode.openLink;
  final _invitedIds = <String>{};
  bool _isCreating = false;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _isCreating = true);
    try {
      final meeting = await ref.read(meetingRepositoryProvider).createMeeting(
            title: _titleController.text.trim().isEmpty
                ? 'Kora Meeting'
                : _titleController.text.trim(),
            accessMode: _accessMode,
            invitedUserIds: _invitedIds.toList(),
          );
      ref.invalidate(myMeetingsProvider);
      if (mounted) {
        context.pushReplacement(AppRoutes.meetingPreview(meeting.roomCode));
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
      appBar: AppBar(title: const Text('Create meeting')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Meeting title',
              hintText: 'Weekly design review',
              prefixIcon: Icon(Icons.title_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<MeetingAccessMode>(
            initialValue: _accessMode,
            decoration: const InputDecoration(
              labelText: 'Access control',
              prefixIcon: Icon(Icons.security_rounded),
            ),
            items: const [
              DropdownMenuItem(
                value: MeetingAccessMode.openLink,
                child: Text('Anyone with the link (authenticated)'),
              ),
              DropdownMenuItem(
                value: MeetingAccessMode.inviteOnly,
                child: Text('Restricted · Invited users only'),
              ),
            ],
            onChanged: (mode) {
              if (mode != null) setState(() => _accessMode = mode);
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Invite participants (${_invitedIds.length} selected)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          directoryAsync.when(
            loading: () => const SizedBox(
              height: 120,
              child: KoraSkeletonList(itemCount: 2),
            ),
            error: (e, _) => Text(e.toString()),
            data: (profiles) => Column(
              children: profiles
                  .map(
                    (p) => CheckboxListTile(
                      value: _invitedIds.contains(p.id),
                      secondary: KoraAvatar(
                        displayName: p.effectiveName,
                        avatarUrl: p.avatarUrl,
                      ),
                      title: Text(p.effectiveName),
                      subtitle: Text('@${p.username ?? ''}'),
                      onChanged: (checked) {
                        setState(() {
                          if (checked == true) {
                            _invitedIds.add(p.id);
                          } else {
                            _invitedIds.remove(p.id);
                          }
                        });
                      },
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          KoraPrimaryButton(
            label: 'Create & get invitation link',
            isLoading: _isCreating,
            onPressed: _create,
          ),
        ],
      ),
    );
  }
}

class MeetingInvitationPreviewScreen extends ConsumerWidget {
  const MeetingInvitationPreviewScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final host = ref.watch(appConfigProvider).appLinkHost;
    final previewAsync = ref.watch(meetingPreviewProvider(roomId));
    final shareUrl = 'https://$host/meeting/$roomId';

    return Scaffold(
      appBar: AppBar(title: const Text('Meeting invitation')),
      body: previewAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 3),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.invalidate(meetingPreviewProvider(roomId)),
        ),
        data: (preview) {
          if (!preview.exists) {
            return KoraEmptyState(
              icon: Icons.link_off_rounded,
              title: 'Meeting not found',
              subtitle: preview.reason ?? 'Check the meeting code or link.',
            );
          }

          return Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(preview.title, style: theme.textTheme.titleLarge),
                        const SizedBox(height: AppSpacing.xs),
                        Text('Room code: ${preview.roomCode}'),
                        if (preview.hostUsername != null)
                          Text('Host: @${preview.hostUsername}'),
                        Text(
                          'Access: ${preview.accessMode == MeetingAccessMode.inviteOnly ? 'Invite only' : 'Open link'}',
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (preview.canJoin)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.link_rounded),
                      title: Text(shareUrl),
                      subtitle: const Text('Shareable meeting URL'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            tooltip: 'Copy link',
                            icon: const Icon(Icons.copy_rounded),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: shareUrl),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Meeting link copied.'),
                                  ),
                                );
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'Share link',
                            icon: const Icon(Icons.share_outlined),
                            onPressed: () => SharePlus.instance.share(
                              ShareParams(
                                text:
                                    'Join "${preview.title}" on Kora: $shareUrl',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            color: theme.colorScheme.onErrorContainer,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              preview.reason ??
                                  'You are not authorized to join this meeting.',
                              style: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                const Spacer(),
                KoraPrimaryButton(
                  label: preview.canJoin
                      ? 'Prepare camera & microphone'
                      : 'Access restricted',
                  icon: Icons.videocam_rounded,
                  onPressed: preview.canJoin
                      ? () => context.push(AppRoutes.meetingPrejoin(roomId))
                      : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class MeetingPreJoinScreen extends ConsumerStatefulWidget {
  const MeetingPreJoinScreen({super.key, required this.roomId});

  final String roomId;

  @override
  ConsumerState<MeetingPreJoinScreen> createState() =>
      _MeetingPreJoinScreenState();
}

class _MeetingPreJoinScreenState extends ConsumerState<MeetingPreJoinScreen> {
  Widget? _previewWidget;
  String? _permissionMessage;

  @override
  void initState() {
    super.initState();
    Future.microtask(_initPreview);
  }

  Future<void> _initPreview() async {
    final config = ref.read(appConfigProvider);
    final user = ref.read(authControllerProvider).user;
    if (!config.hasZegoConfig || user == null) {
      if (mounted) {
        setState(() {
          _permissionMessage = 'ZEGO_APP_ID missing in env configuration.';
        });
      }
      return;
    }

    final perms = await [
      Permission.camera,
      Permission.microphone,
    ].request();
    final camGranted = perms[Permission.camera]?.isGranted ?? false;
    final micGranted = perms[Permission.microphone]?.isGranted ?? false;

    if (!camGranted && !micGranted) {
      if (mounted) {
        setState(() {
          _permissionMessage =
              'Grant camera or microphone permission to preview audio/video.';
        });
      }
      return;
    }

    if (camGranted) {
      try {
        final widget = await ref.read(rtcServiceProvider).startLocalPreview(
              appId: config.zegoAppId!,
              userId: user.id,
              userName: user.username ?? user.displayName,
            );
        if (mounted) {
          setState(() => _previewWidget = widget);
        }
      } catch (e) {
        if (mounted) {
          setState(() => _permissionMessage = e.toString());
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(preJoinOptionsProvider);
    final notifier = ref.read(preJoinOptionsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: Text('Pre-join · ${widget.roomId}')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                child: Container(
                  width: double.infinity,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: (options.cameraEnabled && _previewWidget != null)
                      ? _previewWidget!
                      : Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                options.cameraEnabled
                                    ? Icons.videocam_rounded
                                    : Icons.videocam_off_rounded,
                                size: 52,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                _permissionMessage ??
                                    (options.cameraEnabled
                                        ? 'Starting camera preview...'
                                        : 'Camera muted'),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              alignment: WrapAlignment.center,
              children: [
                FilterChip(
                  selected: options.micEnabled,
                  label: Text(options.micEnabled ? 'Mic on' : 'Mic muted'),
                  avatar: Icon(
                    options.micEnabled
                        ? Icons.mic_rounded
                        : Icons.mic_off_rounded,
                  ),
                  onSelected: notifier.setMic,
                ),
                FilterChip(
                  selected: options.cameraEnabled,
                  label: Text(options.cameraEnabled ? 'Camera on' : 'Camera off'),
                  avatar: Icon(
                    options.cameraEnabled
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                  ),
                  onSelected: notifier.setCamera,
                ),
                FilterChip(
                  selected: options.speakerEnabled,
                  label: Text(
                    options.speakerEnabled ? 'Speaker' : 'Earpiece',
                  ),
                  avatar: Icon(
                    options.speakerEnabled
                        ? Icons.volume_up_rounded
                        : Icons.hearing_rounded,
                  ),
                  onSelected: notifier.setSpeaker,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            KoraPrimaryButton(
              label: 'Join meeting now',
              onPressed: () =>
                  context.pushReplacement(AppRoutes.meetingRoom(widget.roomId)),
            ),
          ],
        ),
      ),
    );
  }
}

class ActiveVideoConferenceScreen extends ConsumerWidget {
  const ActiveVideoConferenceScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conf = ref.watch(activeConferenceProvider(roomId));
    final notifier = ref.read(activeConferenceProvider(roomId).notifier);

    ref.listen<ActiveConferenceState>(
      activeConferenceProvider(roomId),
      (prev, next) {
        if (next.endedReason != null && prev?.endedReason == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(next.endedReason!)),
          );
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AppRoutes.meetings);
          }
        }
      },
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          await notifier.leave();
          if (context.mounted) context.go(AppRoutes.meetings);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1120),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                conf.meetingTitle,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: Colors.white),
              ),
              Text(
                '${formatCallDuration(conf.elapsedSeconds)} · ${conf.connectionStatus.name}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Colors.white70),
              ),
            ],
          ),
          actions: [
            if (conf.meetingId != null)
              IconButton(
                tooltip: 'Participants',
                icon: const Icon(Icons.people_outline_rounded),
                onPressed: () => context.push(
                  AppRoutes.meetingParticipants(conf.meetingId!),
                ),
              ),
            IconButton(
              tooltip: 'Flip camera',
              icon: const Icon(Icons.cameraswitch_outlined),
              onPressed: notifier.flipCamera,
            ),
          ],
        ),
        body: Column(
          children: [
            if (conf.connectionStatus == RtcConnectionStatus.reconnecting)
              Container(
                width: double.infinity,
                color: Colors.amber.shade800,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: const Text(
                  'Connection interrupted — reconnecting...',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
              ),
            if (conf.errorMessage != null)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Text(
                  conf.errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            Expanded(
              child: conf.isJoining
                  ? const Center(child: CircularProgressIndicator())
                  : conf.tiles.isEmpty
                      ? const Center(
                          child: Text(
                            'Waiting for video streams...',
                            style: TextStyle(color: Colors.white70),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: conf.tiles.length <= 2 ? 1 : 2,
                            crossAxisSpacing: AppSpacing.xs,
                            mainAxisSpacing: AppSpacing.xs,
                            childAspectRatio: conf.tiles.length <= 2 ? 1.1 : 0.78,
                          ),
                          itemCount: conf.tiles.length,
                          itemBuilder: (context, index) =>
                              _VideoTileCard(tile: conf.tiles[index]),
                        ),
            ),
            SafeArea(
              top: false,
              child: _RtcControlBar(
                micEnabled: conf.micEnabled,
                cameraEnabled: conf.cameraEnabled,
                speakerEnabled: conf.speakerEnabled,
                isScreenSharing: conf.isScreenSharing,
                onToggleMic: notifier.toggleMic,
                onToggleCamera: notifier.toggleCamera,
                onToggleSpeaker: notifier.toggleSpeaker,
                onToggleScreenShare: notifier.toggleScreenShare,
                onLeave: () async {
                  if (conf.isHost) {
                    final action = await showModalBottomSheet<String>(
                      context: context,
                      builder: (sheetCtx) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.exit_to_app_rounded),
                              title: const Text('Leave meeting'),
                              onTap: () => Navigator.of(sheetCtx).pop('leave'),
                            ),
                            ListTile(
                              leading: Icon(
                                Icons.call_end_rounded,
                                color: Theme.of(sheetCtx).colorScheme.error,
                              ),
                              title: Text(
                                'End meeting for everyone',
                                style: TextStyle(
                                  color: Theme.of(sheetCtx).colorScheme.error,
                                ),
                              ),
                              onTap: () => Navigator.of(sheetCtx).pop('end'),
                            ),
                          ],
                        ),
                      ),
                    );
                    if (action == 'end') {
                      await notifier.endMeetingForAll();
                    } else if (action == 'leave') {
                      await notifier.leave();
                      if (context.mounted) context.go(AppRoutes.meetings);
                    }
                  } else {
                    await notifier.leave();
                    if (context.mounted) context.go(AppRoutes.meetings);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ParticipantManagementScreen extends ConsumerWidget {
  const ParticipantManagementScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final myUserId = ref.watch(authControllerProvider).user?.id;
    final participantsAsync = ref.watch(meetingParticipantsProvider(roomId));

    return Scaffold(
      appBar: AppBar(title: const Text('Participants')),
      body: participantsAsync.when(
        loading: () => const KoraSkeletonList(itemCount: 4),
        error: (error, _) => KoraErrorState(
          message: error.toString(),
          onRetry: () => ref.invalidate(meetingParticipantsProvider(roomId)),
        ),
        data: (participants) {
          final isHost = participants.any(
            (p) => p.userId == myUserId && p.role == MeetingParticipantRole.host,
          );
          return ListView.builder(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: participants.length,
            itemBuilder: (context, index) {
              final participant = participants[index];
              final isSelf = participant.userId == myUserId;
              return Card(
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: ListTile(
                  leading: KoraAvatar(
                    displayName: participant.effectiveName,
                    avatarUrl: participant.avatarUrl,
                  ),
                  title: Text(
                    isSelf
                        ? '${participant.effectiveName} (You)'
                        : participant.effectiveName,
                  ),
                  subtitle: Text(
                    '${participant.role.name.toUpperCase()} · ${participant.inviteStatus}',
                  ),
                  trailing: (isHost &&
                          !isSelf &&
                          participant.inviteStatus != 'kicked')
                      ? TextButton(
                          onPressed: () async {
                            await ref
                                .read(meetingRepositoryProvider)
                                .removeMeetingParticipant(
                                  meetingId: roomId,
                                  targetUserId: participant.userId,
                                );
                            ref.invalidate(meetingParticipantsProvider(roomId));
                          },
                          child: Text(
                            'Remove',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        )
                      : null,
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class DirectCallScreen extends ConsumerWidget {
  const DirectCallScreen({
    super.key,
    required this.callId,
    required this.args,
  });

  final String callId;
  final DirectCallArgs args;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final callState = ref.watch(directCallProvider(args));
    final notifier = ref.read(directCallProvider(args).notifier);

    ref.listen<DirectCallState>(directCallProvider(args), (prev, next) {
      if (next.endedReason != null && prev?.endedReason == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.endedReason!)),
        );
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRoutes.chats);
        }
      }
    });

    final remoteTile =
        callState.tiles.where((t) => !t.isLocal).firstOrNull;
    final localTile =
        callState.tiles.where((t) => t.isLocal).firstOrNull;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          await notifier.endCall();
          if (context.mounted) context.pop();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B1120),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                args.peerName,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: Colors.white),
              ),
              Text(
                callState.callStatus == CallStatus.accepted
                    ? formatCallDuration(callState.elapsedSeconds)
                    : callState.callStatus.name,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Colors.white70),
              ),
            ],
          ),
          actions: [
            if (args.isVideo)
              IconButton(
                tooltip: 'Flip camera',
                icon: const Icon(Icons.cameraswitch_outlined),
                onPressed: notifier.flipCamera,
              ),
          ],
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: remoteTile != null
                  ? _VideoTileCard(tile: remoteTile)
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          KoraAvatar(displayName: args.peerName, radius: 44),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            callState.errorMessage ??
                                (callState.callStatus == CallStatus.ringing
                                    ? 'Ringing ${args.peerName}...'
                                    : 'Connecting...'),
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
            ),
            if (args.isVideo && localTile != null)
              Positioned(
                right: AppSpacing.md,
                bottom: 96,
                width: 112,
                height: 156,
                child: _VideoTileCard(tile: localTile),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: _RtcControlBar(
                  micEnabled: callState.micEnabled,
                  cameraEnabled: callState.cameraEnabled,
                  speakerEnabled: callState.speakerEnabled,
                  isScreenSharing: false,
                  onToggleMic: notifier.toggleMic,
                  onToggleCamera: args.isVideo ? notifier.toggleCamera : null,
                  onToggleSpeaker: notifier.toggleSpeaker,
                  onLeave: () async {
                    await notifier.endCall();
                    if (context.mounted && context.canPop()) context.pop();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoTileCard extends StatelessWidget {
  const _VideoTileCard({required this.tile});

  final RtcParticipantTile tile;

  @override
  Widget build(BuildContext context) {
    final borderColor = tile.isSpeaking
        ? Theme.of(context).colorScheme.primary
        : Colors.white12;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: borderColor,
          width: tile.isSpeaking ? 2.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (tile.viewWidget != null)
            tile.viewWidget!
          else
            Center(
              child: KoraAvatar(displayName: tile.userName, radius: 32),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                tile.isScreenShare
                    ? '${tile.userName} (Screen)'
                    : (tile.isLocal ? '${tile.userName} (You)' : tile.userName),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RtcControlBar extends StatelessWidget {
  const _RtcControlBar({
    required this.micEnabled,
    required this.cameraEnabled,
    required this.speakerEnabled,
    required this.isScreenSharing,
    required this.onToggleMic,
    required this.onToggleSpeaker,
    required this.onLeave,
    this.onToggleCamera,
    this.onToggleScreenShare,
  });

  final bool micEnabled;
  final bool cameraEnabled;
  final bool speakerEnabled;
  final bool isScreenSharing;
  final VoidCallback onToggleMic;
  final VoidCallback? onToggleCamera;
  final VoidCallback onToggleSpeaker;
  final VoidCallback? onToggleScreenShare;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      color: const Color(0xFF0F172A),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton.filledTonal(
            tooltip: micEnabled ? 'Mute mic' : 'Unmute mic',
            onPressed: onToggleMic,
            icon: Icon(micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded),
          ),
          if (onToggleCamera != null)
            IconButton.filledTonal(
              tooltip: cameraEnabled ? 'Disable camera' : 'Enable camera',
              onPressed: onToggleCamera,
              icon: Icon(
                cameraEnabled
                    ? Icons.videocam_rounded
                    : Icons.videocam_off_rounded,
              ),
            ),
          IconButton.filledTonal(
            tooltip: speakerEnabled ? 'Speaker on' : 'Earpiece',
            onPressed: onToggleSpeaker,
            icon: Icon(
              speakerEnabled ? Icons.volume_up_rounded : Icons.hearing_rounded,
            ),
          ),
          if (onToggleScreenShare != null)
            IconButton.filledTonal(
              tooltip: isScreenSharing ? 'Stop screen share' : 'Share screen',
              onPressed: onToggleScreenShare,
              icon: Icon(
                isScreenSharing
                    ? Icons.stop_screen_share_rounded
                    : Icons.screen_share_outlined,
              ),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: onLeave,
            icon: const Icon(Icons.call_end_rounded),
            label: const Text('End'),
          ),
        ],
      ),
    );
  }
}
