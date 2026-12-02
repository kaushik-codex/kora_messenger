import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/meetings/domain/entities/meeting_models.dart';
import '../../features/meetings/presentation/providers/direct_call_provider.dart';
import '../../features/meetings/presentation/providers/meeting_providers.dart';
import '../constants/app_constants.dart';
import '../theme/app_spacing.dart';

/// Persistent Material 3 bottom navigation shell with incoming-call overlay.
class AppShellScaffold extends ConsumerWidget {
  const AppShellScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incomingCall = ref.watch(incomingCallProvider).asData?.value;

    return Scaffold(
      body: Stack(
        children: [
          navigationShell,
          if (incomingCall != null)
            Positioned(
              top: MediaQuery.of(context).padding.top + AppSpacing.xs,
              left: AppSpacing.md,
              right: AppSpacing.md,
              child: _IncomingCallBanner(call: incomingCall),
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline_rounded),
            selectedIcon: Icon(Icons.chat_bubble_rounded),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: 'Discover',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_call_outlined),
            selectedIcon: Icon(Icons.video_call_rounded),
            label: 'Meetings',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications_rounded),
            label: 'Alerts',
          ),
        ],
      ),
    );
  }
}

class _IncomingCallBanner extends ConsumerWidget {
  const _IncomingCallBanner({required this.call});

  final CallRecord call;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final callerLabel = call.callerHandle?.isNotEmpty == true
        ? '@${call.callerHandle}'
        : (call.callerName?.isNotEmpty == true ? call.callerName! : 'Caller');

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      color: theme.colorScheme.inverseSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(
              call.callType == CallType.video
                  ? Icons.videocam_rounded
                  : Icons.call_rounded,
              color: theme.colorScheme.onInverseSurface,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    callerLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onInverseSurface,
                    ),
                  ),
                  Text(
                    'Incoming ${call.callType.name} call...',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onInverseSurface
                          .withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Decline',
              onPressed: () => ref
                  .read(meetingRepositoryProvider)
                  .updateCallStatus(callId: call.id, status: CallStatus.rejected),
              icon: Icon(Icons.call_end_rounded, color: theme.colorScheme.error),
            ),
            FilledButton(
              onPressed: () {
                context.push(
                  AppRoutes.directCall(call.id),
                  extra: DirectCallArgs(
                    callId: call.id,
                    roomId: call.roomId,
                    peerName: callerLabel,
                    isVideo: call.callType == CallType.video,
                    isCaller: false,
                  ),
                );
              },
              child: const Text('Accept'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Standard top app bar actions shared across primary shell tabs.
List<Widget> buildShellTopActions(BuildContext context) {
  return [
    IconButton(
      tooltip: 'Search users',
      icon: const Icon(Icons.search_rounded),
      onPressed: () => context.push(AppRoutes.search),
    ),
    IconButton(
      tooltip: 'Account settings',
      icon: const Icon(Icons.settings_outlined),
      onPressed: () => context.push(AppRoutes.settings),
    ),
  ];
}
