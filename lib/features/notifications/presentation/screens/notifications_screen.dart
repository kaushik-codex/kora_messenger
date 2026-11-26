import 'package:material_ui/material_ui.dart';

import '../../../../core/widgets/app_shell_scaffold.dart';
import '../../../../core/widgets/kora_state_views.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: buildShellTopActions(context),
      ),
      body: const KoraEmptyState(
        icon: Icons.notifications_none_rounded,
        title: 'You are all caught up',
        subtitle:
            'Incoming call alerts, meeting invitations, and message notifications arrive in Phase 8.',
      ),
    );
  }
}
