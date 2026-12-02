import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kora/features/auth/presentation/providers/auth_providers.dart';
import 'package:kora/features/meetings/data/services/zego_rtc_service.dart';
import 'package:kora/features/meetings/domain/entities/meeting_models.dart';
import 'package:kora/features/meetings/domain/repositories/meeting_repository.dart';
import 'package:kora/features/meetings/presentation/providers/meeting_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'auth_controller_test.dart';

class MockMeetingRepository implements MeetingRepository {
  final StreamController<CallRecord?> _incomingCalls =
      StreamController<CallRecord?>.broadcast();
  final StreamController<CallStatus> _callStatuses =
      StreamController<CallStatus>.broadcast();
  final StreamController<MeetingStatus> _meetingStatuses =
      StreamController<MeetingStatus>.broadcast();
  final StreamController<bool> _kicked = StreamController<bool>.broadcast();

  final List<MeetingSummary> meetings = [];
  final Map<String, List<MeetingParticipantInfo>> participants = {};
  CallRecord? lastCall;
  bool endedForAll = false;

  @override
  Future<MeetingSummary> createMeeting({
    required String title,
    MeetingAccessMode accessMode = MeetingAccessMode.openLink,
    List<String> invitedUserIds = const [],
  }) async {
    final m = MeetingSummary(
      id: 'meeting-${meetings.length + 1}',
      roomCode: 'kora-room0${meetings.length + 1}',
      hostId: 'user-1',
      title: title,
      accessMode: accessMode,
      status: MeetingStatus.active,
      createdAt: DateTime.now().toUtc(),
    );
    meetings.insert(0, m);
    participants[m.id] = [
      MeetingParticipantInfo(
        meetingId: m.id,
        userId: 'user-1',
        role: MeetingParticipantRole.host,
        inviteStatus: 'admitted',
        username: 'kaushik',
        displayName: 'Kaushik Kalyan',
      ),
      for (final id in invitedUserIds)
        MeetingParticipantInfo(
          meetingId: m.id,
          userId: id,
          role: MeetingParticipantRole.participant,
          inviteStatus: 'invited',
        ),
    ];
    return m;
  }

  @override
  Future<List<MeetingSummary>> getMyMeetings() async => List.of(meetings);

  @override
  Future<MeetingPreview> getMeetingPreview(String roomCode) async {
    if (roomCode == 'restricted-room') {
      return const MeetingPreview(
        exists: true,
        canJoin: false,
        id: 'meeting-restricted',
        roomCode: 'restricted-room',
        title: 'Restricted Meeting',
        accessMode: MeetingAccessMode.inviteOnly,
        reason: 'This meeting is invite-only.',
      );
    }
    final found = meetings.where((m) => m.roomCode == roomCode).firstOrNull;
    if (found == null) {
      return const MeetingPreview(
        exists: false,
        canJoin: false,
        reason: 'Meeting room not found.',
      );
    }
    return MeetingPreview(
      exists: true,
      canJoin: found.status != MeetingStatus.ended,
      id: found.id,
      roomCode: found.roomCode,
      hostId: found.hostId,
      hostUsername: 'kaushik',
      title: found.title,
      accessMode: found.accessMode,
      status: found.status,
      isHost: found.hostId == 'user-1',
    );
  }

  @override
  Future<List<MeetingParticipantInfo>> getMeetingParticipants(
    String meetingId,
  ) async =>
      participants[meetingId] ?? const [];

  @override
  Future<void> endMeetingForAll(String meetingId) async {
    endedForAll = true;
    _meetingStatuses.add(MeetingStatus.ended);
  }

  @override
  Future<void> removeMeetingParticipant({
    required String meetingId,
    required String targetUserId,
  }) async {
    participants[meetingId] = (participants[meetingId] ?? const [])
        .where((p) => p.userId != targetUserId)
        .toList();
  }

  @override
  Future<CallRecord> startDirectCall({
    required String calleeId,
    required CallType callType,
    String? conversationId,
  }) async {
    lastCall = CallRecord(
      id: 'call-1',
      callType: callType,
      roomId: 'call-room-1',
      callerId: 'user-1',
      calleeId: calleeId,
      conversationId: conversationId,
      status: CallStatus.ringing,
      startedAt: DateTime.now().toUtc(),
    );
    return lastCall!;
  }

  @override
  Future<void> updateCallStatus({
    required String callId,
    required CallStatus status,
  }) async {
    _callStatuses.add(status);
  }

  @override
  Future<ZegoTokenGrant> fetchZegoToken({
    required String roomId,
    required bool isCall,
  }) async =>
      ZegoTokenGrant(
        token: '04mocktoken',
        appId: 2035884508,
        userId: 'user-1',
        roomId: roomId,
        expiresInSeconds: 3600,
      );

  @override
  Stream<CallStatus> watchCallStatus(String callId) => _callStatuses.stream;

  @override
  Stream<CallRecord?> watchIncomingCalls() => _incomingCalls.stream;

  @override
  Stream<MeetingStatus> watchMeetingStatus(String meetingId) =>
      _meetingStatuses.stream;

  @override
  Stream<bool> watchWasKicked({
    required String meetingId,
    required String userId,
  }) =>
      _kicked.stream;

  void dispose() {
    _incomingCalls.close();
    _callStatuses.close();
    _meetingStatuses.close();
    _kicked.close();
  }
}

class MockRtcService implements RtcService {
  final StreamController<RtcRoomSnapshot> _snapshots =
      StreamController<RtcRoomSnapshot>.broadcast();

  bool joined = false;
  bool micMuted = false;
  bool cameraEnabled = true;

  @override
  Stream<RtcRoomSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<Widget?> startLocalPreview({
    required int appId,
    required String userId,
    required String userName,
  }) async =>
      const SizedBox.shrink();

  @override
  Future<void> stopLocalPreview() async {}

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
    joined = true;
    this.cameraEnabled = cameraEnabled;
    micMuted = !micEnabled;
    _snapshots.add(
      RtcRoomSnapshot(
        connectionStatus: RtcConnectionStatus.connected,
        tiles: [
          RtcParticipantTile(
            streamId: '${roomId}_${userId}_main',
            userId: userId,
            userName: userName,
            isLocal: true,
          ),
        ],
      ),
    );
  }

  @override
  Future<void> setMicrophoneMuted(bool muted) async => micMuted = muted;

  @override
  Future<void> setCameraEnabled(bool enabled) async => cameraEnabled = enabled;

  @override
  Future<void> setSpeakerEnabled(bool enabled) async {}

  @override
  Future<void> switchFrontCamera(bool useFront) async {}

  @override
  Future<void> startScreenShare(String roomId, String userId) async {}

  @override
  Future<void> stopScreenShare() async {}

  @override
  Future<void> leaveRoom() async {
    joined = false;
  }

  void dispose() => _snapshots.close();
}

void main() {
  group('Meetings & Calls (mocked repositories)', () {
    late MockAuthRepository authRepo;
    late MockMeetingRepository meetingRepo;
    late MockRtcService rtcService;
    late ProviderContainer container;

    setUp(() {
      authRepo = MockAuthRepository();
      meetingRepo = MockMeetingRepository();
      rtcService = MockRtcService();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          meetingRepositoryProvider.overrideWithValue(meetingRepo),
          rtcServiceProvider.overrideWithValue(rtcService),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      authRepo.dispose();
      meetingRepo.dispose();
      rtcService.dispose();
    });

    test('creates meetings, enforces invite-only preview, and manages host actions',
        () async {
      await authRepo.signIn(email: 'k@example.com', password: 'Password1');
      await container.read(authControllerProvider.notifier).refreshSession();

      final created = await meetingRepo.createMeeting(
        title: 'Architecture Sync',
        accessMode: MeetingAccessMode.openLink,
        invitedUserIds: const ['user-2'],
      );
      expect(
        created.shareableUrl('kora.app'),
        'https://kora.app/meeting/${created.roomCode}',
      );

      final openPreview = await container.read(
        meetingPreviewProvider(created.roomCode).future,
      );
      expect(openPreview.canJoin, isTrue);

      final restricted = await container.read(
        meetingPreviewProvider('restricted-room').future,
      );
      expect(restricted.canJoin, isFalse);

      await meetingRepo.removeMeetingParticipant(
        meetingId: created.id,
        targetUserId: 'user-2',
      );
      final remaining = await meetingRepo.getMeetingParticipants(created.id);
      expect(remaining.length, 1);

      await meetingRepo.endMeetingForAll(created.id);
      expect(meetingRepo.endedForAll, isTrue);
    });

    test('updates pre-join options and initiates 1:1 calls', () async {
      final preJoin = container.read(preJoinOptionsProvider.notifier);
      preJoin.setMic(false);
      preJoin.setCamera(false);
      preJoin.setSpeaker(false);

      final opts = container.read(preJoinOptionsProvider);
      expect(opts.micEnabled, isFalse);
      expect(opts.cameraEnabled, isFalse);
      expect(opts.speakerEnabled, isFalse);

      final call = await meetingRepo.startDirectCall(
        calleeId: 'user-2',
        callType: CallType.video,
      );
      expect(call.status, CallStatus.ringing);

      final grant = await meetingRepo.fetchZegoToken(
        roomId: call.roomId,
        isCall: true,
      );
      expect(grant.appId, 2035884508);
      expect(grant.token.startsWith('04'), isTrue);
    });
  });
}
