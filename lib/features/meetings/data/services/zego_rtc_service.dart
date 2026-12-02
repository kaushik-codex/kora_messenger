import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:zego_express_engine/zego_express_engine.dart';

enum RtcConnectionStatus {
  idle,
  connecting,
  connected,
  reconnecting,
  disconnected,
  failed,
}

class RtcParticipantTile {
  const RtcParticipantTile({
    required this.streamId,
    required this.userId,
    required this.userName,
    required this.isLocal,
    this.isScreenShare = false,
    this.viewWidget,
    this.viewId,
    this.soundLevel = 0,
  });

  final String streamId;
  final String userId;
  final String userName;
  final bool isLocal;
  final bool isScreenShare;
  final Widget? viewWidget;
  final int? viewId;
  final double soundLevel;

  bool get isSpeaking => soundLevel >= 5.0;

  RtcParticipantTile copyWith({
    Widget? viewWidget,
    int? viewId,
    double? soundLevel,
  }) {
    return RtcParticipantTile(
      streamId: streamId,
      userId: userId,
      userName: userName,
      isLocal: isLocal,
      isScreenShare: isScreenShare,
      viewWidget: viewWidget ?? this.viewWidget,
      viewId: viewId ?? this.viewId,
      soundLevel: soundLevel ?? this.soundLevel,
    );
  }
}

class RtcRoomSnapshot {
  const RtcRoomSnapshot({
    this.connectionStatus = RtcConnectionStatus.idle,
    this.tiles = const [],
    this.errorMessage,
  });

  final RtcConnectionStatus connectionStatus;
  final List<RtcParticipantTile> tiles;
  final String? errorMessage;
}

/// Abstraction over real-time audio/video engine for testability.
abstract interface class RtcService {
  Stream<RtcRoomSnapshot> get snapshots;

  Future<Widget?> startLocalPreview({
    required int appId,
    required String userId,
    required String userName,
  });

  Future<void> stopLocalPreview();

  Future<void> joinRoom({
    required int appId,
    required String roomId,
    required String userId,
    required String userName,
    required String token,
    required bool micEnabled,
    required bool cameraEnabled,
    required bool speakerEnabled,
    required Future<String> Function() onTokenWillExpire,
  });

  Future<void> setMicrophoneMuted(bool muted);

  Future<void> setCameraEnabled(bool enabled);

  Future<void> setSpeakerEnabled(bool enabled);

  Future<void> switchFrontCamera(bool useFront);

  Future<void> startScreenShare(String roomId, String userId);

  Future<void> stopScreenShare();

  Future<void> leaveRoom();
}

/// ZEGOCLOUD Express SDK implementation using Token04 authentication only.
class ZegoRtcService implements RtcService {
  final StreamController<RtcRoomSnapshot> _controller =
      StreamController<RtcRoomSnapshot>.broadcast();

  bool _engineCreated = false;
  String? _activeRoomId;
  String? _localUserId;
  String? _localUserName;
  String? _localStreamId;
  int? _localViewId;
  Widget? _localViewWidget;
  RtcConnectionStatus _status = RtcConnectionStatus.idle;
  String? _lastError;

  final Map<String, RtcParticipantTile> _remoteTiles = {};
  double _localSoundLevel = 0;

  ZegoScreenCaptureSource? _screenSource;
  bool _isScreenSharing = false;
  Future<String> Function()? _tokenRefreshCallback;

  @override
  Stream<RtcRoomSnapshot> get snapshots => _controller.stream;

  Future<void> _ensureEngine(int appId) async {
    if (_engineCreated) return;
    await ZegoExpressEngine.createEngineWithProfile(
      ZegoEngineProfile(
        appId,
        ZegoScenario.StandardVideoCall,
        enablePlatformView: false,
      ),
    );
    _engineCreated = true;
    _attachCallbacks();
  }

  void _attachCallbacks() {
    ZegoExpressEngine.onRoomStateChanged =
        (roomID, reason, errorCode, extendedData) {
      if (roomID != _activeRoomId) return;
      _status = switch (reason) {
        ZegoRoomStateChangedReason.Logining => RtcConnectionStatus.connecting,
        ZegoRoomStateChangedReason.Logined => RtcConnectionStatus.connected,
        ZegoRoomStateChangedReason.Reconnecting =>
          RtcConnectionStatus.reconnecting,
        ZegoRoomStateChangedReason.Reconnected => RtcConnectionStatus.connected,
        ZegoRoomStateChangedReason.LoginFailed => RtcConnectionStatus.failed,
        ZegoRoomStateChangedReason.ReconnectFailed =>
          RtcConnectionStatus.failed,
        ZegoRoomStateChangedReason.KickOut => RtcConnectionStatus.disconnected,
        ZegoRoomStateChangedReason.Logout => RtcConnectionStatus.disconnected,
        ZegoRoomStateChangedReason.LogoutFailed => RtcConnectionStatus.failed,
      };
      _lastError = errorCode == 0 ? null : 'RTC error ($errorCode)';
      _emit();
    };

    ZegoExpressEngine.onRoomTokenWillExpire = (roomID, remainSeconds) async {
      final cb = _tokenRefreshCallback;
      if (cb == null || roomID != _activeRoomId) return;
      try {
        final freshToken = await cb();
        await ZegoExpressEngine.instance.renewToken(roomID, freshToken);
      } catch (_) {}
    };

    ZegoExpressEngine.onRoomStreamUpdate =
        (roomID, updateType, streamList, extendedData) async {
      if (roomID != _activeRoomId) return;
      if (updateType == ZegoUpdateType.Add) {
        for (final stream in streamList) {
          await _startPlayingRemoteStream(stream);
        }
      } else {
        for (final stream in streamList) {
          await _stopPlayingRemoteStream(stream.streamID);
        }
      }
      _emit();
    };

    ZegoExpressEngine.onCapturedSoundLevelUpdate = (soundLevel) {
      _localSoundLevel = soundLevel;
      _emit();
    };

    ZegoExpressEngine.onRemoteSoundLevelUpdate = (soundLevels) {
      var changed = false;
      for (final entry in soundLevels.entries) {
        final existing = _remoteTiles[entry.key];
        if (existing != null) {
          _remoteTiles[entry.key] =
              existing.copyWith(soundLevel: entry.value);
          changed = true;
        }
      }
      if (changed) _emit();
    };
  }

  @override
  Future<Widget?> startLocalPreview({
    required int appId,
    required String userId,
    required String userName,
  }) async {
    await _ensureEngine(appId);
    _localUserId = userId;
    _localUserName = userName;

    if (_localViewId != null) {
      await ZegoExpressEngine.instance.destroyCanvasView(_localViewId!);
      _localViewId = null;
    }

    final completer = Completer<int>();
    final widget = await ZegoExpressEngine.instance.createCanvasView((viewId) {
      if (!completer.isCompleted) completer.complete(viewId);
    });
    _localViewWidget = widget;

    if (widget != null) {
      final viewId = await completer.future;
      _localViewId = viewId;
      await ZegoExpressEngine.instance.startPreview(
        canvas: ZegoCanvas(viewId, viewMode: ZegoViewMode.AspectFill),
      );
    }
    _emit();
    return widget;
  }

  @override
  Future<void> stopLocalPreview() async {
    if (!_engineCreated) return;
    await ZegoExpressEngine.instance.stopPreview();
    if (_localViewId != null) {
      await ZegoExpressEngine.instance.destroyCanvasView(_localViewId!);
      _localViewId = null;
      _localViewWidget = null;
    }
    _emit();
  }

  @override
  Future<void> joinRoom({
    required int appId,
    required String roomId,
    required String userId,
    required String userName,
    required String token,
    required bool micEnabled,
    required bool cameraEnabled,
    required bool speakerEnabled,
    required Future<String> Function() onTokenWillExpire,
  }) async {
    await _ensureEngine(appId);
    _activeRoomId = roomId;
    _localUserId = userId;
    _localUserName = userName;
    _tokenRefreshCallback = onTokenWillExpire;
    _status = RtcConnectionStatus.connecting;
    _lastError = null;

    if (_localViewWidget == null) {
      await startLocalPreview(
        appId: appId,
        userId: userId,
        userName: userName,
      );
    }

    final roomConfig = ZegoRoomConfig(0, true, token);
    final result = await ZegoExpressEngine.instance.loginRoom(
      roomId,
      ZegoUser(userId, userName),
      config: roomConfig,
    );

    if (result.errorCode != 0) {
      _status = RtcConnectionStatus.failed;
      _lastError = 'Failed to join room (${result.errorCode})';
      _emit();
      throw StateError(_lastError!);
    }

    await ZegoExpressEngine.instance.muteMicrophone(!micEnabled);
    await ZegoExpressEngine.instance.enableCamera(cameraEnabled);
    await ZegoExpressEngine.instance.setAudioRouteToSpeaker(speakerEnabled);
    await ZegoExpressEngine.instance.startSoundLevelMonitor();

    _localStreamId = '${roomId}_${userId}_main';
    await ZegoExpressEngine.instance.startPublishingStream(_localStreamId!);
    _status = RtcConnectionStatus.connected;
    _emit();
  }

  Future<void> _startPlayingRemoteStream(ZegoStream stream) async {
    if (_remoteTiles.containsKey(stream.streamID)) return;
    final completer = Completer<int>();
    final widget = await ZegoExpressEngine.instance.createCanvasView((viewId) {
      if (!completer.isCompleted) completer.complete(viewId);
    });
    int? viewId;
    ZegoCanvas? canvas;
    if (widget != null) {
      viewId = await completer.future;
      canvas = ZegoCanvas(viewId, viewMode: ZegoViewMode.AspectFill);
    }
    await ZegoExpressEngine.instance.startPlayingStream(
      stream.streamID,
      canvas: canvas,
    );
    _remoteTiles[stream.streamID] = RtcParticipantTile(
      streamId: stream.streamID,
      userId: stream.user.userID,
      userName: stream.user.userName,
      isLocal: false,
      isScreenShare: stream.streamID.endsWith('_screen'),
      viewWidget: widget,
      viewId: viewId,
    );
  }

  Future<void> _stopPlayingRemoteStream(String streamId) async {
    final removed = _remoteTiles.remove(streamId);
    await ZegoExpressEngine.instance.stopPlayingStream(streamId);
    if (removed?.viewId != null) {
      await ZegoExpressEngine.instance.destroyCanvasView(removed!.viewId!);
    }
  }

  @override
  Future<void> setMicrophoneMuted(bool muted) async {
    if (!_engineCreated) return;
    await ZegoExpressEngine.instance.muteMicrophone(muted);
  }

  @override
  Future<void> setCameraEnabled(bool enabled) async {
    if (!_engineCreated) return;
    await ZegoExpressEngine.instance.enableCamera(enabled);
  }

  @override
  Future<void> setSpeakerEnabled(bool enabled) async {
    if (!_engineCreated) return;
    await ZegoExpressEngine.instance.setAudioRouteToSpeaker(enabled);
  }

  @override
  Future<void> switchFrontCamera(bool useFront) async {
    if (!_engineCreated) return;
    await ZegoExpressEngine.instance.useFrontCamera(useFront);
  }

  @override
  Future<void> startScreenShare(String roomId, String userId) async {
    if (!_engineCreated || _isScreenSharing) return;
    final source = await ZegoExpressEngine.instance.createScreenCaptureSource();
    if (source == null) {
      throw StateError('Screen sharing is not available on this device.');
    }
    _screenSource = source;
    await ZegoExpressEngine.instance.setVideoSource(
      ZegoVideoSourceType.ScreenCapture,
      instanceID: source.getIndex(),
      channel: ZegoPublishChannel.Aux,
    );
    await source.startCapture(
      config: ZegoScreenCaptureConfig(true, false),
    );
    await ZegoExpressEngine.instance.startPublishingStream(
      '${roomId}_${userId}_screen',
      channel: ZegoPublishChannel.Aux,
    );
    _isScreenSharing = true;
  }

  @override
  Future<void> stopScreenShare() async {
    if (!_engineCreated || !_isScreenSharing) return;
    await ZegoExpressEngine.instance.stopPublishingStream(
      channel: ZegoPublishChannel.Aux,
    );
    if (_screenSource != null) {
      await _screenSource!.stopCapture();
      await ZegoExpressEngine.instance.destroyScreenCaptureSource(_screenSource!);
      _screenSource = null;
    }
    _isScreenSharing = false;
  }

  @override
  Future<void> leaveRoom() async {
    _tokenRefreshCallback = null;
    if (!_engineCreated) return;
    await stopScreenShare();
    await ZegoExpressEngine.instance.stopSoundLevelMonitor();
    if (_localStreamId != null) {
      await ZegoExpressEngine.instance.stopPublishingStream();
      _localStreamId = null;
    }
    for (final streamId in _remoteTiles.keys.toList()) {
      await _stopPlayingRemoteStream(streamId);
    }
    await stopLocalPreview();
    if (_activeRoomId != null) {
      await ZegoExpressEngine.instance.logoutRoom(_activeRoomId);
      _activeRoomId = null;
    }
    _status = RtcConnectionStatus.disconnected;
    _emit();
  }

  void _emit() {
    if (_controller.isClosed) return;
    final tiles = <RtcParticipantTile>[
      if (_localUserId != null)
        RtcParticipantTile(
          streamId: _localStreamId ?? 'local_preview',
          userId: _localUserId!,
          userName: _localUserName ?? 'You',
          isLocal: true,
          viewWidget: _localViewWidget,
          viewId: _localViewId,
          soundLevel: _localSoundLevel,
        ),
      ..._remoteTiles.values,
    ];
    _controller.add(
      RtcRoomSnapshot(
        connectionStatus: _status,
        tiles: tiles,
        errorMessage: _lastError,
      ),
    );
  }

  Future<void> dispose() async {
    await leaveRoom();
    if (_engineCreated) {
      await ZegoExpressEngine.destroyEngine();
      _engineCreated = false;
    }
    await _controller.close();
  }
}
