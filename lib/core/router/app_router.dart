import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/presentation/providers/auth_providers.dart';
import '../../features/auth/presentation/screens/auth_screens.dart';
import '../../features/chat/presentation/screens/chat_screens.dart';
import '../../features/meetings/presentation/providers/direct_call_provider.dart';
import '../../features/meetings/presentation/screens/meeting_screens.dart';
import '../../features/notifications/presentation/screens/notifications_screen.dart';
import '../../features/profile/presentation/screens/profile_screens.dart';
import '../../features/settings/presentation/screens/settings_screens.dart';
import '../constants/app_constants.dart';
import '../widgets/app_shell_scaffold.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Exposes a GoRouter instance wired to Riverpod authentication state.
final goRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      if (authState.status == AuthSessionStatus.initializing) {
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }

      if (authState.status == AuthSessionStatus.passwordRecovery) {
        return location == AppRoutes.updatePassword
            ? null
            : AppRoutes.updatePassword;
      }

      if (authState.status == AuthSessionStatus.emailUnverified) {
        return location == AppRoutes.verifyEmail ? null : AppRoutes.verifyEmail;
      }

      const publicAuthRoutes = {
        AppRoutes.onboarding,
        AppRoutes.login,
        AppRoutes.register,
        AppRoutes.forgotPassword,
      };

      if (authState.status == AuthSessionStatus.unauthenticated) {
        if (publicAuthRoutes.contains(location)) return null;
        return AppRoutes.onboarding;
      }

      if (authState.status == AuthSessionStatus.needsUsername) {
        return location == AppRoutes.setupUsername
            ? null
            : AppRoutes.setupUsername;
      }

      const authGateRoutes = {
        AppRoutes.splash,
        AppRoutes.onboarding,
        AppRoutes.login,
        AppRoutes.register,
        AppRoutes.verifyEmail,
        AppRoutes.forgotPassword,
        AppRoutes.setupUsername,
      };

      if (authGateRoutes.contains(location)) {
        return AppRoutes.chats;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (context, state) => const VerifyEmailScreen(),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (context, state) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.updatePassword,
        builder: (context, state) => const UpdatePasswordScreen(),
      ),
      GoRoute(
        path: AppRoutes.setupUsername,
        builder: (context, state) => const UsernameSetupScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShellScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.chats,
                builder: (context, state) => const ConversationListScreen(),
                routes: [
                  GoRoute(
                    path: 'new-group',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const CreateGroupScreen(),
                  ),
                  GoRoute(
                    path: 'dm/:conversationId',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => PrivateChatScreen(
                      conversationId:
                          state.pathParameters['conversationId'] ?? '',
                    ),
                  ),
                  GoRoute(
                    path: 'group/:conversationId',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => GroupChatScreen(
                      conversationId:
                          state.pathParameters['conversationId'] ?? '',
                    ),
                    routes: [
                      GoRoute(
                        path: 'info',
                        parentNavigatorKey: _rootNavigatorKey,
                        builder: (context, state) => GroupInfoScreen(
                          conversationId:
                              state.pathParameters['conversationId'] ?? '',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.discover,
                builder: (context, state) => const DiscoverScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.meetings,
                builder: (context, state) => const MeetingDashboardScreen(),
                routes: [
                  GoRoute(
                    path: 'create',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const CreateMeetingScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.notifications,
                builder: (context, state) => const NotificationsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.search,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const SearchUsersScreen(),
      ),
      GoRoute(
        path: AppRoutes.profilePattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => UserProfileScreen(
          handle: state.pathParameters['handle'] ?? '',
        ),
      ),
      GoRoute(
        path: AppRoutes.meetingPreviewPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => MeetingInvitationPreviewScreen(
          roomId: state.pathParameters['roomId'] ?? '',
        ),
        routes: [
          GoRoute(
            path: 'prejoin',
            parentNavigatorKey: _rootNavigatorKey,
            builder: (context, state) => MeetingPreJoinScreen(
              roomId: state.pathParameters['roomId'] ?? '',
            ),
          ),
          GoRoute(
            path: 'room',
            parentNavigatorKey: _rootNavigatorKey,
            builder: (context, state) => ActiveVideoConferenceScreen(
              roomId: state.pathParameters['roomId'] ?? '',
            ),
          ),
          GoRoute(
            path: 'participants',
            parentNavigatorKey: _rootNavigatorKey,
            builder: (context, state) => ParticipantManagementScreen(
              roomId: state.pathParameters['roomId'] ?? '',
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.directCallPattern,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final callId = state.pathParameters['callId'] ?? '';
          final extra = state.extra;
          final args = extra is DirectCallArgs
              ? extra
              : DirectCallArgs(
                  callId: callId,
                  roomId: callId,
                  peerName: 'Call',
                  isVideo: true,
                  isCaller: false,
                );
          return DirectCallScreen(callId: callId, args: args);
        },
      ),
      GoRoute(
        path: AppRoutes.settings,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AccountSettingsScreen(),
        routes: [
          GoRoute(
            path: 'edit-profile',
            parentNavigatorKey: _rootNavigatorKey,
            builder: (context, state) => const EditProfileScreen(),
          ),
          GoRoute(
            path: 'privacy',
            parentNavigatorKey: _rootNavigatorKey,
            builder: (context, state) => const PrivacySettingsScreen(),
            routes: [
              GoRoute(
                path: 'blocked',
                parentNavigatorKey: _rootNavigatorKey,
                builder: (context, state) => const BlockedUsersScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class _RouterRefreshNotifier extends ChangeNotifier {
  _RouterRefreshNotifier(Ref ref) {
    _sub = ref.listen<AuthControllerState>(
      authControllerProvider,
      (prev, next) {
        if (prev?.status != next.status) {
          notifyListeners();
        }
      },
    );
  }

  late final ProviderSubscription<AuthControllerState> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}
