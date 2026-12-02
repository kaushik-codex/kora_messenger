enum MeetingAccessMode { openLink, inviteOnly, passcode }

enum MeetingStatus { scheduled, active, ended }

enum MeetingParticipantRole { host, cohost, participant }

enum CallType { audio, video }

enum CallStatus { ringing, accepted, rejected, missed, ended, failed }

class ZegoTokenGrant {
  const ZegoTokenGrant({
    required this.token,
    required this.appId,
    required this.userId,
    required this.roomId,
    required this.expiresInSeconds,
  });

  final String token;
  final int appId;
  final String userId;
  final String roomId;
  final int expiresInSeconds;

  factory ZegoTokenGrant.fromJson(Map<String, dynamic> json) {
    return ZegoTokenGrant(
      token: json['token'] as String,
      appId: (json['appId'] as num).toInt(),
      userId: json['userId'] as String,
      roomId: json['roomId'] as String,
      expiresInSeconds: (json['expiresInSeconds'] as num?)?.toInt() ?? 3600,
    );
  }
}

class MeetingSummary {
  const MeetingSummary({
    required this.id,
    required this.roomCode,
    required this.hostId,
    required this.title,
    required this.accessMode,
    required this.status,
    required this.createdAt,
    this.startsAt,
    this.endedAt,
  });

  final String id;
  final String roomCode;
  final String hostId;
  final String title;
  final MeetingAccessMode accessMode;
  final MeetingStatus status;
  final DateTime createdAt;
  final DateTime? startsAt;
  final DateTime? endedAt;

  String shareableUrl(String appLinkHost) => 'https://$appLinkHost/meeting/$roomCode';

  factory MeetingSummary.fromJson(Map<String, dynamic> json) {
    return MeetingSummary(
      id: json['id'] as String,
      roomCode: json['room_code'] as String,
      hostId: json['host_id'] as String,
      title: (json['title'] as String?) ?? 'Meeting',
      accessMode: _parseAccessMode(json['access_mode'] as String?),
      status: _parseMeetingStatus(json['status'] as String?),
      createdAt: _parseDate(json['created_at']) ?? DateTime.now().toUtc(),
      startsAt: _parseDate(json['starts_at']),
      endedAt: _parseDate(json['ended_at']),
    );
  }
}

class MeetingPreview {
  const MeetingPreview({
    required this.exists,
    required this.canJoin,
    this.id,
    this.roomCode = '',
    this.hostId,
    this.hostUsername,
    this.title = 'Meeting',
    this.accessMode = MeetingAccessMode.openLink,
    this.status = MeetingStatus.active,
    this.isHost = false,
    this.reason,
  });

  final bool exists;
  final bool canJoin;
  final String? id;
  final String roomCode;
  final String? hostId;
  final String? hostUsername;
  final String title;
  final MeetingAccessMode accessMode;
  final MeetingStatus status;
  final bool isHost;
  final String? reason;

  factory MeetingPreview.fromJson(Map<String, dynamic> json) {
    return MeetingPreview(
      exists: json['exists'] as bool? ?? false,
      canJoin: json['can_join'] as bool? ?? false,
      id: json['id'] as String?,
      roomCode: (json['room_code'] as String?) ?? '',
      hostId: json['host_id'] as String?,
      hostUsername: json['host_username'] as String?,
      title: (json['title'] as String?) ?? 'Meeting',
      accessMode: _parseAccessMode(json['access_mode'] as String?),
      status: _parseMeetingStatus(json['status'] as String?),
      isHost: json['is_host'] as bool? ?? false,
      reason: json['reason'] as String?,
    );
  }
}

class MeetingParticipantInfo {
  const MeetingParticipantInfo({
    required this.meetingId,
    required this.userId,
    required this.role,
    required this.inviteStatus,
    this.username,
    this.displayName = '',
    this.avatarUrl,
  });

  final String meetingId;
  final String userId;
  final MeetingParticipantRole role;
  final String inviteStatus;
  final String? username;
  final String displayName;
  final String? avatarUrl;

  String get effectiveName {
    if (displayName.trim().isNotEmpty) return displayName.trim();
    if (username != null && username!.isNotEmpty) return '@$username';
    return 'Participant';
  }
}

class CallRecord {
  const CallRecord({
    required this.id,
    required this.callType,
    required this.roomId,
    required this.callerId,
    required this.status,
    required this.startedAt,
    this.conversationId,
    this.calleeId,
    this.callerName,
    this.callerHandle,
  });

  final String id;
  final CallType callType;
  final String roomId;
  final String callerId;
  final String? calleeId;
  final String? conversationId;
  final CallStatus status;
  final DateTime startedAt;
  final String? callerName;
  final String? callerHandle;

  factory CallRecord.fromJson(Map<String, dynamic> json) {
    final profile = json['profiles'] as Map<String, dynamic>?;
    return CallRecord(
      id: json['id'] as String,
      callType: (json['call_type'] as String?) == 'audio'
          ? CallType.audio
          : CallType.video,
      roomId: json['room_id'] as String,
      callerId: json['caller_id'] as String,
      calleeId: json['callee_id'] as String?,
      conversationId: json['conversation_id'] as String?,
      status: _parseCallStatus(json['status'] as String?),
      startedAt: _parseDate(json['started_at']) ?? DateTime.now().toUtc(),
      callerName: profile?['display_name'] as String?,
      callerHandle: profile?['username'] as String?,
    );
  }
}

MeetingAccessMode _parseAccessMode(String? raw) {
  return switch (raw) {
    'invite_only' => MeetingAccessMode.inviteOnly,
    'passcode' => MeetingAccessMode.passcode,
    _ => MeetingAccessMode.openLink,
  };
}

MeetingStatus _parseMeetingStatus(String? raw) {
  return switch (raw) {
    'scheduled' => MeetingStatus.scheduled,
    'ended' => MeetingStatus.ended,
    _ => MeetingStatus.active,
  };
}

CallStatus _parseCallStatus(String? raw) {
  return switch (raw) {
    'accepted' => CallStatus.accepted,
    'rejected' => CallStatus.rejected,
    'missed' => CallStatus.missed,
    'ended' => CallStatus.ended,
    'failed' => CallStatus.failed,
    _ => CallStatus.ringing,
  };
}

DateTime? _parseDate(Object? value) {
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value)?.toUtc();
  }
  return null;
}
