import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/error/failures.dart';
import '../../domain/entities/meeting_models.dart';
import '../../domain/repositories/meeting_repository.dart';

/// Supabase-backed implementation of [MeetingRepository].
class SupabaseMeetingRepository implements MeetingRepository {
  SupabaseMeetingRepository(this._client);

  final sb.SupabaseClient _client;

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      throw const AuthFailure('You must be signed in.');
    }
    return id;
  }

  @override
  Future<MeetingSummary> createMeeting({
    required String title,
    MeetingAccessMode accessMode = MeetingAccessMode.openLink,
    List<String> invitedUserIds = const [],
  }) async {
    final modeStr = switch (accessMode) {
      MeetingAccessMode.inviteOnly => 'invite_only',
      MeetingAccessMode.passcode => 'passcode',
      MeetingAccessMode.openLink => 'open_link',
    };
    final json = await _runGuard(
      () => _client.rpc<Map<String, dynamic>>(
        'create_meeting',
        params: {
          'p_title': title.trim(),
          'p_access_mode': modeStr,
          'p_invited_user_ids': invitedUserIds,
        },
      ),
      fallbackMessage: 'Could not create meeting.',
    );
    return MeetingSummary.fromJson(json);
  }

  @override
  Future<List<MeetingSummary>> getMyMeetings() async {
    final uid = _uid;
    final rows = await _runGuard(
      () => _client
          .from('meetings')
          .select()
          .eq('host_id', uid)
          .order('created_at', ascending: false)
          .limit(30),
      fallbackMessage: 'Could not load meetings.',
    );
    return rows.map(MeetingSummary.fromJson).toList();
  }

  @override
  Future<MeetingPreview> getMeetingPreview(String roomCode) async {
    final json = await _runGuard(
      () => _client.rpc<Map<String, dynamic>>(
        'get_meeting_preview',
        params: {'p_room_code': roomCode.trim()},
      ),
      fallbackMessage: 'Could not load meeting preview.',
    );
    return MeetingPreview.fromJson(json);
  }

  @override
  Future<List<MeetingParticipantInfo>> getMeetingParticipants(
    String meetingId,
  ) async {
    final rows = await _runGuard(
      () => _client
          .from('meeting_participants')
          .select(
            'meeting_id, user_id, role, invite_status, '
            'profiles!meeting_participants_user_id_fkey(username, display_name, avatar_url)',
          )
          .eq('meeting_id', meetingId),
      fallbackMessage: 'Failed to load participants.',
    );

    return rows.map((row) {
      final profile = row['profiles'] as Map<String, dynamic>?;
      final roleRaw = (row['role'] as String?) ?? 'participant';
      final role = switch (roleRaw) {
        'host' => MeetingParticipantRole.host,
        'cohost' => MeetingParticipantRole.cohost,
        _ => MeetingParticipantRole.participant,
      };
      return MeetingParticipantInfo(
        meetingId: row['meeting_id'] as String,
        userId: row['user_id'] as String,
        role: role,
        inviteStatus: (row['invite_status'] as String?) ?? 'admitted',
        username: profile?['username'] as String?,
        displayName: (profile?['display_name'] as String?) ?? '',
        avatarUrl: profile?['avatar_url'] as String?,
      );
    }).toList();
  }

  @override
  Future<void> endMeetingForAll(String meetingId) {
    return _runGuard(
      () => _client.rpc<void>(
        'end_meeting_for_all',
        params: {'p_meeting_id': meetingId},
      ),
      fallbackMessage: 'Failed to end meeting.',
    );
  }

  @override
  Future<void> removeMeetingParticipant({
    required String meetingId,
    required String targetUserId,
  }) {
    return _runGuard(
      () => _client.rpc<void>(
        'remove_meeting_participant',
        params: {
          'p_meeting_id': meetingId,
          'p_target_user_id': targetUserId,
        },
      ),
      fallbackMessage: 'Failed to remove participant.',
    );
  }

  @override
  Stream<MeetingStatus> watchMeetingStatus(String meetingId) {
    late final StreamController<MeetingStatus> controller;
    final channel = _client.channel('kora:meeting:$meetingId');

    controller = StreamController<MeetingStatus>(
      onListen: () {
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.update,
              schema: 'public',
              table: 'meetings',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'id',
                value: meetingId,
              ),
              callback: (payload) {
                final status = payload.newRecord['status'] as String?;
                if (status == 'ended' && !controller.isClosed) {
                  controller.add(MeetingStatus.ended);
                }
              },
            )
            .subscribe();
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Stream<bool> watchWasKicked({
    required String meetingId,
    required String userId,
  }) {
    late final StreamController<bool> controller;
    final channel = _client.channel('kora:meeting_kick:$meetingId:$userId');

    controller = StreamController<bool>(
      onListen: () {
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.all,
              schema: 'public',
              table: 'meeting_participants',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'meeting_id',
                value: meetingId,
              ),
              callback: (payload) {
                final record = payload.newRecord;
                if (record['user_id'] == userId &&
                    record['invite_status'] == 'kicked' &&
                    !controller.isClosed) {
                  controller.add(true);
                }
              },
            )
            .subscribe();
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<CallRecord> startDirectCall({
    required String calleeId,
    required CallType callType,
    String? conversationId,
  }) async {
    final json = await _runGuard(
      () => _client.rpc<Map<String, dynamic>>(
        'start_direct_call',
        params: {
          'p_conversation_id': conversationId,
          'p_callee_id': calleeId,
          'p_call_type': callType == CallType.audio ? 'audio' : 'video',
        },
      ),
      fallbackMessage: 'Could not start call.',
    );
    return CallRecord.fromJson(json);
  }

  @override
  Future<void> updateCallStatus({
    required String callId,
    required CallStatus status,
  }) {
    final statusStr = switch (status) {
      CallStatus.accepted => 'accepted',
      CallStatus.rejected => 'rejected',
      CallStatus.missed => 'missed',
      CallStatus.ended => 'ended',
      CallStatus.failed => 'failed',
      CallStatus.ringing => 'ringing',
    };
    return _runGuard(
      () => _client.rpc<void>(
        'update_call_status',
        params: {'p_call_id': callId, 'p_status': statusStr},
      ),
      fallbackMessage: 'Failed to update call state.',
    );
  }

  @override
  Stream<CallRecord?> watchIncomingCalls() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return Stream.value(null);

    late final StreamController<CallRecord?> controller;
    final channel = _client.channel('kora:incoming_calls:$uid');

    Future<void> emitActiveRinging() async {
      try {
        final row = await _client
            .from('connection_records')
            .select(
              'id, call_type, conversation_id, room_id, caller_id, callee_id, status, started_at, '
              'profiles!connection_records_caller_id_fkey(username, display_name)',
            )
            .eq('callee_id', uid)
            .eq('status', 'ringing')
            .order('started_at', ascending: false)
            .limit(1)
            .maybeSingle();

        if (!controller.isClosed) {
          controller.add(row == null ? null : CallRecord.fromJson(row));
        }
      } catch (_) {}
    }

    controller = StreamController<CallRecord?>(
      onListen: () {
        unawaited(emitActiveRinging());
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.all,
              schema: 'public',
              table: 'connection_records',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'callee_id',
                value: uid,
              ),
              callback: (_) => emitActiveRinging(),
            )
            .subscribe();
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Stream<CallStatus> watchCallStatus(String callId) {
    late final StreamController<CallStatus> controller;
    final channel = _client.channel('kora:call_status:$callId');

    controller = StreamController<CallStatus>(
      onListen: () {
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.update,
              schema: 'public',
              table: 'connection_records',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'id',
                value: callId,
              ),
              callback: (payload) {
                final raw = payload.newRecord['status'] as String?;
                if (!controller.isClosed && raw != null) {
                  final parsed = switch (raw) {
                    'accepted' => CallStatus.accepted,
                    'rejected' => CallStatus.rejected,
                    'missed' => CallStatus.missed,
                    'ended' => CallStatus.ended,
                    'failed' => CallStatus.failed,
                    _ => CallStatus.ringing,
                  };
                  controller.add(parsed);
                }
              },
            )
            .subscribe();
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<ZegoTokenGrant> fetchZegoToken({
    required String roomId,
    required bool isCall,
  }) async {
    try {
      final response = await _client.functions.invoke(
        'generate-zego-token',
        body: {
          'roomId': roomId,
          'purpose': isCall ? 'call' : 'meeting',
        },
      );
      if (response.status >= 400) {
        final data = response.data;
        final msg = data is Map<String, dynamic> && data['error'] is String
            ? data['error'] as String
            : 'Unable to authorize video room.';
        throw PermissionFailure(msg);
      }
      final data = response.data as Map<String, dynamic>;
      return ZegoTokenGrant.fromJson(data);
    } on Failure {
      rethrow;
    } on sb.FunctionException catch (e) {
      throw PermissionFailure(
        'Token service error (${e.status}). Deploy generate-zego-token Edge Function.',
      );
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to obtain video room token.');
    }
  }

  Future<T> _runGuard<T>(
    Future<T> Function() action, {
    required String fallbackMessage,
  }) async {
    try {
      return await action();
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw UnexpectedFailure(fallbackMessage);
    }
  }
}
