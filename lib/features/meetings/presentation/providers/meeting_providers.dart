import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/di/app_providers.dart';
import '../../../../core/error/failures.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/repositories/supabase_meeting_repository.dart';
import '../../data/services/zego_rtc_service.dart';
import '../../domain/entities/meeting_models.dart';
import '../../domain/repositories/meeting_repository.dart';

final meetingRepositoryProvider = Provider<MeetingRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  if (!config.hasSupabaseConfig) {
    return _MissingConfigMeetingRepository();
  }
  return SupabaseMeetingRepository(sb.Supabase.instance.client);
});

final rtcServiceProvider = Provider.autoDispose<RtcService>((ref) {
  final service = ZegoRtcService();
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

class MyMeetingsNotifier extends AsyncNotifier<List<MeetingSummary>> {
  @override
  Future<List<MeetingSummary>> build() async {
    final auth = ref.watch(authControllerProvider);
    if (auth.user == null) return const [];
    return ref.read(meetingRepositoryProvider).getMyMeetings();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(meetingRepositoryProvider).getMyMeetings(),
    );
  }
}

final myMeetingsProvider =
    AsyncNotifierProvider<MyMeetingsNotifier, List<MeetingSummary>>(
  MyMeetingsNotifier.new,
);

final meetingPreviewProvider =
    FutureProvider.autoDispose.family<MeetingPreview, String>((ref, roomCode) {
  return ref.read(meetingRepositoryProvider).getMeetingPreview(roomCode);
});

final meetingParticipantsProvider = FutureProvider.autoDispose
    .family<List<MeetingParticipantInfo>, String>((ref, meetingId) {
  return ref.read(meetingRepositoryProvider).getMeetingParticipants(meetingId);
});

final incomingCallProvider = StreamProvider<CallRecord?>((ref) {
  final auth = ref.watch(authControllerProvider);
  if (auth.user == null) return Stream.value(null);
  return ref.read(meetingRepositoryProvider).watchIncomingCalls();
});

class PreJoinOptions {
  const PreJoinOptions({
    this.micEnabled = true,
    this.cameraEnabled = true,
    this.speakerEnabled = true,
  });

  final bool micEnabled;
  final bool cameraEnabled;
  final bool speakerEnabled;

  PreJoinOptions copyWith({
    bool? micEnabled,
    bool? cameraEnabled,
    bool? speakerEnabled,
  }) {
    return PreJoinOptions(
      micEnabled: micEnabled ?? this.micEnabled,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      speakerEnabled: speakerEnabled ?? this.speakerEnabled,
    );
  }
}

class PreJoinOptionsNotifier extends Notifier<PreJoinOptions> {
  @override
  PreJoinOptions build() => const PreJoinOptions();

  void setMic(bool enabled) => state = state.copyWith(micEnabled: enabled);
  void setCamera(bool enabled) =>
      state = state.copyWith(cameraEnabled: enabled);
  void setSpeaker(bool enabled) =>
      state = state.copyWith(speakerEnabled: enabled);
}

final preJoinOptionsProvider =
    NotifierProvider<PreJoinOptionsNotifier, PreJoinOptions>(
  PreJoinOptionsNotifier.new,
);

class ActiveConferenceState {
  const ActiveConferenceState({
    this.isJoining = true,
    this.isHost = false,
    this.meetingId,
    this.meetingTitle = 'Meeting',
    this.micEnabled = true,
    this.cameraEnabled = true,
    this.speakerEnabled = true,
    this.useFrontCamera = true,
    this.isScreenSharing = false,
    this.elapsedSeconds = 0,
    this.connectionStatus = RtcConnectionStatus.connecting,
    this.tiles = const [],
    this.endedReason,
    this.errorMessage,
  });

  final bool isJoining;
  final bool isHost;
  final String? meetingId;
  final String meetingTitle;
  final bool micEnabled;
  final bool cameraEnabled;
  final bool speakerEnabled;
  final bool useFrontCamera;
  final bool isScreenSharing;
  final int elapsedSeconds;
  final RtcConnectionStatus connectionStatus;
  final List<RtcParticipantTile> tiles;
  final String? endedReason;
  final String? errorMessage;

  ActiveConferenceState copyWith({
    bool? isJoining,
    bool? isHost,
    String? meetingId,
    String? meetingTitle,
    bool? micEnabled,
    bool? cameraEnabled,
    bool? speakerEnabled,
    bool? useFrontCamera,
    bool? isScreenSharing,
    int? elapsedSeconds,
    RtcConnectionStatus? connectionStatus,
    List<RtcParticipantTile>? tiles,
    String? endedReason,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ActiveConferenceState(
      isJoining: isJoining ?? this.isJoining,
      isHost: isHost ?? this.isHost,
      meetingId: meetingId ?? this.meetingId,
      meetingTitle: meetingTitle ?? this.meetingTitle,
      micEnabled: micEnabled ?? this.micEnabled,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      speakerEnabled: speakerEnabled ?? this.speakerEnabled,
      useFrontCamera: useFrontCamera ?? this.useFrontCamera,
      isScreenSharing: isScreenSharing ?? this.isScreenSharing,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      tiles: tiles ?? this.tiles,
      endedReason: endedReason ?? this.endedReason,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ActiveConferenceController extends Notifier<ActiveConferenceState> {
  ActiveConferenceController(this.roomCode);

  final String roomCode;
  StreamSubscription<RtcRoomSnapshot>? _rtcSub;
  StreamSubscription<MeetingStatus>? _meetingStatusSub;
  StreamSubscription<bool>? _kickedSub;
  Timer? _durationTimer;

  @override
  ActiveConferenceState build() {
    final preJoin = ref.read(preJoinOptionsProvider);
    ref.onDispose(() {
      _durationTimer?.cancel();
      _rtcSub?.cancel();
      _meetingStatusSub?.cancel();
      _kickedSub?.cancel();
    });

    Future.microtask(_connect);
    return ActiveConferenceState(
      micEnabled: preJoin.micEnabled,
      cameraEnabled: preJoin.cameraEnabled,
      speakerEnabled: preJoin.speakerEnabled,
    );
  }

  MeetingRepository get _repo => ref.read(meetingRepositoryProvider);
  RtcService get _rtc => ref.read(rtcServiceProvider);

  Future<void> _connect() async {
    final authUser = ref.read(authControllerProvider).user;
    if (authUser == null) {
      state = state.copyWith(
        isJoining: false,
        errorMessage: 'You must be signed in.',
      );
      return;
    }

    try {
      final permissions = await [
        Permission.microphone,
        Permission.camera,
      ].request();
      final micGranted = permissions[Permission.microphone]?.isGranted ?? false;
      final camGranted = permissions[Permission.camera]?.isGranted ?? false;
      if (!micGranted && !camGranted) {
        state = state.copyWith(
          isJoining: false,
          errorMessage: 'Camera or microphone permission is required.',
        );
        return;
      }

      final preview = await _repo.getMeetingPreview(roomCode);
      if (!preview.exists || !preview.canJoin || preview.id == null) {
        state = state.copyWith(
          isJoining: false,
          endedReason: preview.reason ?? 'Not authorized to join this meeting.',
        );
        return;
      }

      final grant = await _repo.fetchZegoToken(roomId: roomCode, isCall: false);

      _rtcSub = _rtc.snapshots.listen((snap) {
        state = state.copyWith(
          connectionStatus: snap.connectionStatus,
          tiles: snap.tiles,
          errorMessage: snap.errorMessage,
        );
      });

      _meetingStatusSub = _repo.watchMeetingStatus(preview.id!).listen((status) {
        if (status == MeetingStatus.ended) {
          unawaited(leave(reason: 'The host ended this meeting.'));
        }
      });

      _kickedSub = _repo
          .watchWasKicked(meetingId: preview.id!, userId: authUser.id)
          .listen((kicked) {
        if (kicked) {
          unawaited(leave(reason: 'You were removed by the host.'));
        }
      });

      final displayLabel = authUser.username?.isNotEmpty == true
          ? '@${authUser.username}'
          : (authUser.displayName.isNotEmpty ? authUser.displayName : 'User');

      await _rtc.joinRoom(
        appId: grant.appId,
        roomId: roomCode,
        userId: authUser.id,
        userName: displayLabel,
        token: grant.token,
        micEnabled: state.micEnabled && micGranted,
        cameraEnabled: state.cameraEnabled && camGranted,
        speakerEnabled: state.speakerEnabled,
        onTokenWillExpire: () async {
          final fresh =
              await _repo.fetchZegoToken(roomId: roomCode, isCall: false);
          return fresh.token;
        },
      );

      _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 1);
      });

      state = state.copyWith(
        isJoining: false,
        isHost: preview.isHost,
        meetingId: preview.id,
        meetingTitle: preview.title,
        micEnabled: state.micEnabled && micGranted,
        cameraEnabled: state.cameraEnabled && camGranted,
        connectionStatus: RtcConnectionStatus.connected,
      );
    } on Failure catch (f) {
      state = state.copyWith(
        isJoining: false,
        connectionStatus: RtcConnectionStatus.failed,
        errorMessage: f.message,
      );
    } catch (e) {
      state = state.copyWith(
        isJoining: false,
        connectionStatus: RtcConnectionStatus.failed,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> toggleMic() async {
    final next = !state.micEnabled;
    await _rtc.setMicrophoneMuted(!next);
    state = state.copyWith(micEnabled: next);
  }

  Future<void> toggleCamera() async {
    final next = !state.cameraEnabled;
    await _rtc.setCameraEnabled(next);
    state = state.copyWith(cameraEnabled: next);
  }

  Future<void> toggleSpeaker() async {
    final next = !state.speakerEnabled;
    await _rtc.setSpeakerEnabled(next);
    state = state.copyWith(speakerEnabled: next);
  }

  Future<void> flipCamera() async {
    final next = !state.useFrontCamera;
    await _rtc.switchFrontCamera(next);
    state = state.copyWith(useFrontCamera: next);
  }

  Future<void> toggleScreenShare() async {
    final userId = ref.read(authControllerProvider).user?.id;
    if (userId == null) return;
    try {
      if (state.isScreenSharing) {
        await _rtc.stopScreenShare();
        state = state.copyWith(isScreenSharing: false);
      } else {
        await _rtc.startScreenShare(roomCode, userId);
        state = state.copyWith(isScreenSharing: true);
      }
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    }
  }

  Future<void> endMeetingForAll() async {
    final id = state.meetingId;
    if (id == null) return;
    await _repo.endMeetingForAll(id);
    await leave(reason: 'You ended the meeting for everyone.');
  }

  Future<void> leave({String? reason}) async {
    _durationTimer?.cancel();
    await _rtc.leaveRoom();
    if (reason != null) {
      state = state.copyWith(endedReason: reason);
    }
  }
}

final activeConferenceProvider = NotifierProvider.autoDispose
    .family<ActiveConferenceController, ActiveConferenceState, String>(
  ActiveConferenceController.new,
);

class _MissingConfigMeetingRepository implements MeetingRepository {
  static const _failure = ValidationFailure(
    'Supabase config missing. Run with --dart-define-from-file=env.json.',
  );

  @override
  Future<MeetingSummary> createMeeting({
    required String title,
    MeetingAccessMode accessMode = MeetingAccessMode.openLink,
    List<String> invitedUserIds = const [],
  }) =>
      Future.error(_failure);

  @override
  Future<void> endMeetingForAll(String meetingId) => Future.error(_failure);

  @override
  Future<ZegoTokenGrant> fetchZegoToken({
    required String roomId,
    required bool isCall,
  }) =>
      Future.error(_failure);

  @override
  Future<List<MeetingParticipantInfo>> getMeetingParticipants(
    String meetingId,
  ) =>
      Future.value(const []);

  @override
  Future<MeetingPreview> getMeetingPreview(String roomCode) =>
      Future.error(_failure);

  @override
  Future<List<MeetingSummary>> getMyMeetings() => Future.value(const []);

  @override
  Future<void> removeMeetingParticipant({
    required String meetingId,
    required String targetUserId,
  }) =>
      Future.error(_failure);

  @override
  Future<CallRecord> startDirectCall({
    required String calleeId,
    required CallType callType,
    String? conversationId,
  }) =>
      Future.error(_failure);

  @override
  Future<void> updateCallStatus({
    required String callId,
    required CallStatus status,
  }) =>
      Future.error(_failure);

  @override
  Stream<CallStatus> watchCallStatus(String callId) => const Stream.empty();

  @override
  Stream<CallRecord?> watchIncomingCalls() => Stream.value(null);

  @override
  Stream<MeetingStatus> watchMeetingStatus(String meetingId) =>
      const Stream.empty();

  @override
  Stream<bool> watchWasKicked({
    required String meetingId,
    required String userId,
  }) =>
      const Stream.empty();
}
