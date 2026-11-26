import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_constants.dart';

/// Persistent Material 3 bottom navigation shell for primary app tabs.
class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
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
