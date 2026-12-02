import '../entities/meeting_models.dart';

/// Contract for meetings, 1:1 call signaling, host controls, and ZEGOCLOUD tokens.
abstract interface class MeetingRepository {
  Future<MeetingSummary> createMeeting({
    required String title,
    MeetingAccessMode accessMode = MeetingAccessMode.openLink,
    List<String> invitedUserIds = const [],
  });

  Future<List<MeetingSummary>> getMyMeetings();

  Future<MeetingPreview> getMeetingPreview(String roomCode);

  Future<List<MeetingParticipantInfo>> getMeetingParticipants(String meetingId);

  Future<void> endMeetingForAll(String meetingId);

  Future<void> removeMeetingParticipant({
    required String meetingId,
    required String targetUserId,
  });

  Stream<MeetingStatus> watchMeetingStatus(String meetingId);

  Stream<bool> watchWasKicked({
    required String meetingId,
    required String userId,
  });

  Future<CallRecord> startDirectCall({
    required String calleeId,
    required CallType callType,
    String? conversationId,
  });

  Future<void> updateCallStatus({
    required String callId,
    required CallStatus status,
  });

  Stream<CallRecord?> watchIncomingCalls();

  Stream<CallStatus> watchCallStatus(String callId);

  Future<ZegoTokenGrant> fetchZegoToken({
    required String roomId,
    required bool isCall,
  });
}
