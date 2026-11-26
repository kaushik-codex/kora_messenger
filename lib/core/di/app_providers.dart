import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../storage/secure_storage_service.dart';

/// Provides build-time environment configuration.
final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});

/// Provides encrypted local key-value storage.
final secureStorageProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

/// Controls the active app ThemeMode (system by default).
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void setThemeMode(ThemeMode mode) => state = mode;
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Represents the high-level session gate evaluated by GoRouter.
enum SessionGateStatus {
  initializing,
  unauthenticated,
  needsUsername,
  authenticated,
}

class SessionGateState {
  const SessionGateState({
    required this.status,
    this.activeHandle,
  });

  final SessionGateStatus status;
  final String? activeHandle;

  SessionGateState copyWith({
    SessionGateStatus? status,
    String? activeHandle,
  }) {
    return SessionGateState(
      status: status ?? this.status,
      activeHandle: activeHandle ?? this.activeHandle,
    );
  }
}

/// Manages session gating across Splash, Auth, Username Setup, and App Shell.
///
/// Phase 2 will back this notifier with real Supabase Auth + Profile streams.
class SessionGateNotifier extends Notifier<SessionGateState> {
  @override
  SessionGateState build() => const SessionGateState(
        status: SessionGateStatus.initializing,
      );

  Future<void> initialize() async {
    if (state.status != SessionGateStatus.initializing) return;
    // Brief non-blocking yield so first frame settles cleanly before redirect.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    state = const SessionGateState(status: SessionGateStatus.unauthenticated);
  }

  void setUnauthenticated() {
    state = const SessionGateState(status: SessionGateStatus.unauthenticated);
  }

  void setNeedsUsername() {
    state = const SessionGateState(status: SessionGateStatus.needsUsername);
  }

  void setAuthenticated(String handle) {
    state = SessionGateState(
      status: SessionGateStatus.authenticated,
      activeHandle: handle,
    );
  }
}

final sessionGateProvider =
    NotifierProvider<SessionGateNotifier, SessionGateState>(
  SessionGateNotifier.new,
);
