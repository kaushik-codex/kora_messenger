import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_state_views.dart';

class MeetingDashboardScreen extends StatefulWidget {
  const MeetingDashboardScreen({super.key});

  @override
  State<MeetingDashboardScreen> createState() => _MeetingDashboardScreenState();
}

class _MeetingDashboardScreenState extends State<MeetingDashboardScreen> {
  final _roomCodeController = TextEditingController();

  @override
  void dispose() {
    _roomCodeController.dispose();
    super.dispose();
  }

  void _openRoomPreview() {
    final code = _roomCodeController.text.trim();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a meeting room ID to preview.')),
      );
      return;
    }
    context.push(AppRoutes.meetingPreview(code));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meetings'),
        actions: buildShellTopActions(context),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          KoraPrimaryButton(
            label: 'New meeting',
            icon: Icons.video_call_rounded,
            onPressed: () => context.push(AppRoutes.createMeeting),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _roomCodeController,
            decoration: const InputDecoration(
              labelText: 'Join with meeting code',
              hintText: 'e.g. kora-sync-101',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: _openRoomPreview,
            child: const Text('Open meeting preview'),
          ),
        ],
      ),
    );
  }
}

class CreateMeetingScreen extends StatefulWidget {
  const CreateMeetingScreen({super.key});

  @override
  State<CreateMeetingScreen> createState() => _CreateMeetingScreenState();
}

class _CreateMeetingScreenState extends State<CreateMeetingScreen> {
  final _titleController = TextEditingController();

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create meeting')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Meeting title',
                hintText: 'Weekly design review',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            KoraPrimaryButton(
              label: 'Continue to invitation preview',
              onPressed: () {
                final id = _titleController.text.trim().isEmpty
                    ? 'instant-room'
                    : _titleController.text
                        .trim()
                        .toLowerCase()
                        .replaceAll(RegExp(r'\s+'), '-');
                context.pushReplacement(AppRoutes.meetingPreview(id));
              },
            ),
          ],
        ),
      ),
    );
  }
}

class MeetingInvitationPreviewScreen extends StatelessWidget {
  const MeetingInvitationPreviewScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Meeting invitation')),
      body: Padding(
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
                    Text('Room ID: $roomId', style: theme.textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Server-side meeting authorization and ZEGOCLOUD token verification connect in Phases 6 & 7.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            KoraPrimaryButton(
              label: 'Check camera & microphone',
              icon: Icons.videocam_rounded,
              onPressed: () => context.push(AppRoutes.meetingPrejoin(roomId)),
            ),
          ],
        ),
      ),
    );
  }
}

class MeetingPreJoinScreen extends StatefulWidget {
  const MeetingPreJoinScreen({super.key, required this.roomId});

  final String roomId;

  @override
  State<MeetingPreJoinScreen> createState() => _MeetingPreJoinScreenState();
}

class _MeetingPreJoinScreenState extends State<MeetingPreJoinScreen> {
  bool _micEnabled = true;
  bool _cameraEnabled = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Pre-join · ${widget.roomId}')),
      body: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            Expanded(
              child: Card(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _cameraEnabled
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        size: 52,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _cameraEnabled
                            ? 'Camera preview ready (Phase 6 ZEGOCLOUD)'
                            : 'Camera muted',
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FilterChip(
                  selected: _micEnabled,
                  label: Text(_micEnabled ? 'Mic on' : 'Mic muted'),
                  avatar: Icon(
                    _micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                  ),
                  onSelected: (value) => setState(() => _micEnabled = value),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilterChip(
                  selected: _cameraEnabled,
                  label: Text(_cameraEnabled ? 'Camera on' : 'Camera off'),
                  avatar: Icon(
                    _cameraEnabled
                        ? Icons.videocam_rounded
                        : Icons.videocam_off_rounded,
                  ),
                  onSelected: (value) => setState(() => _cameraEnabled = value),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            KoraPrimaryButton(
              label: 'Join room',
              onPressed: () =>
                  context.pushReplacement(AppRoutes.meetingRoom(widget.roomId)),
            ),
          ],
        ),
      ),
    );
  }
}

class ActiveVideoConferenceScreen extends StatelessWidget {
  const ActiveVideoConferenceScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Room · $roomId'),
        actions: [
          IconButton(
            tooltip: 'Participants',
            icon: const Icon(Icons.people_outline_rounded),
            onPressed: () =>
                context.push(AppRoutes.meetingParticipants(roomId)),
          ),
        ],
      ),
      body: KoraEmptyState(
        icon: Icons.video_camera_front_rounded,
        title: 'Conference stage shell',
        subtitle:
            'ZEGOCLOUD multi-participant video grid, screen share, and active speaker detection attach here in Phase 6.',
        actionLabel: 'Leave room',
        onAction: () => context.pop(),
      ),
    );
  }
}

class ParticipantManagementScreen extends StatelessWidget {
  const ParticipantManagementScreen({super.key, required this.roomId});

  final String roomId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Participants · $roomId')),
      body: const KoraEmptyState(
        icon: Icons.admin_panel_settings_outlined,
        title: 'Participant & host controls',
        subtitle:
            'Host mute, participant removal, and end-meeting-for-all controls connect in Phase 6.',
      ),
    );
  }
}
