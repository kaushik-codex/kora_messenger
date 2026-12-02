import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/error/failures.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/services/zego_rtc_service.dart';
import '../../domain/entities/meeting_models.dart';
import '../../domain/repositories/meeting_repository.dart';
import 'meeting_providers.dart';

class DirectCallArgs {
  const DirectCallArgs({
    required this.callId,
    required this.roomId,
    required this.peerName,
    required this.isVideo,
    required this.isCaller,
  });

  final String callId;
  final String roomId;
  final String peerName;
  final bool isVideo;
  final bool isCaller;

  @override
  bool operator ==(Object other) =>
      other is DirectCallArgs &&
      other.callId == callId &&
      other.roomId == roomId &&
      other.isVideo == isVideo &&
      other.isCaller == isCaller;

  @override
  int get hashCode => Object.hash(callId, roomId, isVideo, isCaller);
}

class DirectCallState {
  const DirectCallState({
    this.callStatus = CallStatus.ringing,
    this.connectionStatus = RtcConnectionStatus.connecting,
    this.micEnabled = true,
    this.cameraEnabled = true,
    this.speakerEnabled = true,
    this.useFrontCamera = true,
    this.elapsedSeconds = 0,
    this.tiles = const [],
    this.endedReason,
    this.errorMessage,
  });

  final CallStatus callStatus;
  final RtcConnectionStatus connectionStatus;
  final bool micEnabled;
  final bool cameraEnabled;
  final bool speakerEnabled;
  final bool useFrontCamera;
  final int elapsedSeconds;
  final List<RtcParticipantTile> tiles;
  final String? endedReason;
  final String? errorMessage;

  DirectCallState copyWith({
    CallStatus? callStatus,
    RtcConnectionStatus? connectionStatus,
    bool? micEnabled,
    bool? cameraEnabled,
    bool? speakerEnabled,
    bool? useFrontCamera,
    int? elapsedSeconds,
    List<RtcParticipantTile>? tiles,
    String? endedReason,
    String? errorMessage,
  }) {
    return DirectCallState(
      callStatus: callStatus ?? this.callStatus,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      micEnabled: micEnabled ?? this.micEnabled,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      speakerEnabled: speakerEnabled ?? this.speakerEnabled,
      useFrontCamera: useFrontCamera ?? this.useFrontCamera,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      tiles: tiles ?? this.tiles,
      endedReason: endedReason ?? this.endedReason,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class DirectCallController extends Notifier<DirectCallState> {
  DirectCallController(this.args);

  final DirectCallArgs args;
  StreamSubscription<CallStatus>? _callStatusSub;
  StreamSubscription<RtcRoomSnapshot>? _rtcSub;
  Timer? _durationTimer;
  bool _hasEnded = false;

  @override
  DirectCallState build() {
    ref.onDispose(() {
      _durationTimer?.cancel();
      _callStatusSub?.cancel();
      _rtcSub?.cancel();
    });

    Future.microtask(_connect);
    return DirectCallState(
      cameraEnabled: args.isVideo,
      speakerEnabled: args.isVideo,
    );
  }

  MeetingRepository get _repo => ref.read(meetingRepositoryProvider);
  RtcService get _rtc => ref.read(rtcServiceProvider);

  Future<void> _connect() async {
    final user = ref.read(authControllerProvider).user;
    if (user == null) {
      state = state.copyWith(endedReason: 'You must be signed in.');
      return;
    }

    try {
      final perms = await [
        Permission.microphone,
        if (args.isVideo) Permission.camera,
      ].request();

      final micOk = perms[Permission.microphone]?.isGranted ?? false;
      final camOk =
          !args.isVideo || (perms[Permission.camera]?.isGranted ?? false);
      if (!micOk) {
        await _repo.updateCallStatus(
          callId: args.callId,
          status: CallStatus.failed,
        );
        state = state.copyWith(
          callStatus: CallStatus.failed,
          endedReason: 'Microphone permission is required for calls.',
        );
        return;
      }

      if (!args.isCaller) {
        await _repo.updateCallStatus(
          callId: args.callId,
          status: CallStatus.accepted,
        );
      }

      final grant = await _repo.fetchZegoToken(roomId: args.roomId, isCall: true);

      _callStatusSub = _repo.watchCallStatus(args.callId).listen((status) {
        if (status == CallStatus.accepted) {
          _startTimerIfNeeded();
          state = state.copyWith(callStatus: CallStatus.accepted);
        } else if (status == CallStatus.rejected ||
            status == CallStatus.missed ||
            status == CallStatus.ended ||
            status == CallStatus.failed) {
          unawaited(
            endCall(
              remoteReason: switch (status) {
                CallStatus.rejected => 'Call declined.',
                CallStatus.missed => 'No answer.',
                CallStatus.failed => 'Call connection failed.',
                _ => 'Call ended.',
              },
            ),
          );
        }
      });

      _rtcSub = _rtc.snapshots.listen((snap) {
        state = state.copyWith(
          connectionStatus: snap.connectionStatus,
          tiles: snap.tiles,
          errorMessage: snap.errorMessage,
        );
      });

      await _rtc.joinRoom(
        appId: grant.appId,
        roomId: args.roomId,
        userId: user.id,
        userName: user.username?.isNotEmpty == true
            ? '@${user.username}'
            : user.displayName,
        token: grant.token,
        micEnabled: true,
        cameraEnabled: args.isVideo && camOk,
        speakerEnabled: args.isVideo,
        onTokenWillExpire: () async {
          final fresh =
              await _repo.fetchZegoToken(roomId: args.roomId, isCall: true);
          return fresh.token;
        },
      );

      if (!args.isCaller) {
        _startTimerIfNeeded();
        state = state.copyWith(callStatus: CallStatus.accepted);
      }
    } on Failure catch (f) {
      state = state.copyWith(
        callStatus: CallStatus.failed,
        connectionStatus: RtcConnectionStatus.failed,
        errorMessage: f.message,
      );
    } catch (e) {
      state = state.copyWith(
        callStatus: CallStatus.failed,
        connectionStatus: RtcConnectionStatus.failed,
        errorMessage: e.toString(),
      );
    }
  }

  void _startTimerIfNeeded() {
    if (_durationTimer != null) return;
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 1);
    });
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

  Future<void> endCall({String? remoteReason}) async {
    if (_hasEnded) return;
    _hasEnded = true;
    _durationTimer?.cancel();
    await _rtc.leaveRoom();
    if (remoteReason == null) {
      await _repo.updateCallStatus(
        callId: args.callId,
        status: CallStatus.ended,
      );
    }
    state = state.copyWith(
      callStatus: CallStatus.ended,
      endedReason: remoteReason ?? 'Call ended.',
    );
  }
}

final directCallProvider = NotifierProvider.autoDispose
    .family<DirectCallController, DirectCallState, DirectCallArgs>(
  DirectCallController.new,
);
