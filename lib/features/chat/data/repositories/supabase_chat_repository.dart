import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;
import 'package:uuid/uuid.dart';

import '../../../../core/error/failures.dart';
import '../../domain/entities/chat_models.dart';
import '../../domain/repositories/chat_repository.dart';

/// Supabase-backed implementation of [ChatRepository].
class SupabaseChatRepository implements ChatRepository {
  SupabaseChatRepository(this._client);

  final sb.SupabaseClient _client;
  final Map<String, sb.RealtimeChannel> _activeChatChannels = {};
  static const _uuid = Uuid();

  static const String _messageSelect =
      'id, conversation_id, sender_id, reply_to_message_id, type, body, '
      'metadata, deleted_at, edited_at, created_at, '
      'attachments(id, message_id, bucket_path, mime_type, file_name, size_bytes), '
      'message_reactions(message_id, user_id, emoji)';

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      throw const AuthFailure('You must be signed in.');
    }
    return id;
  }

  @override
  Future<List<ConversationSummary>> getConversations() async {
    try {
      final rows =
          await _client.rpc<List<dynamic>>('get_my_conversations');
      return rows
          .whereType<Map<String, dynamic>>()
          .map(ConversationSummary.fromRpc)
          .toList();
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to load conversations.');
    }
  }

  @override
  Stream<void> watchConversationListChanges() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();

    late final StreamController<void> controller;
    final channel = _client.channel('kora:conv_list:$uid');

    controller = StreamController<void>(
      onListen: () {
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.all,
              schema: 'public',
              table: 'messages',
              callback: (_) => controller.add(null),
            )
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.update,
              schema: 'public',
              table: 'conversation_members',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'user_id',
                value: uid,
              ),
              callback: (_) => controller.add(null),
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
  Future<String> getOrCreateDirectConversation(String peerUserId) async {
    try {
      final convId = await _client.rpc<String>(
        'get_or_create_direct_conversation',
        params: {'p_peer_id': peerUserId},
      );
      return convId;
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Could not open conversation.');
    }
  }

  @override
  Future<String> createGroup({
    required String title,
    List<String> memberIds = const [],
  }) {
    return _runGuard(
      () => _client.rpc<String>(
        'create_group_conversation',
        params: {
          'p_title': title.trim(),
          'p_member_ids': memberIds,
        },
      ),
      fallbackMessage: 'Could not create group.',
    );
  }

  @override
  Future<GroupDetails> getGroupDetails(String conversationId) async {
    final json = await _runGuard(
      () => _client.rpc<Map<String, dynamic>>(
        'get_group_details',
        params: {'p_conversation_id': conversationId},
      ),
      fallbackMessage: 'Failed to load group details.',
    );
    return GroupDetails.fromJson(json);
  }

  @override
  Future<void> updateGroupProfile({
    required String conversationId,
    String? title,
    String? avatarUrl,
  }) {
    return _runGuard(
      () => _client.rpc<void>(
        'update_group_profile',
        params: {
          'p_conversation_id': conversationId,
          'p_title': ?title?.trim(),
          'p_avatar_url': ?avatarUrl,
        },
      ),
      fallbackMessage: 'Failed to update group profile.',
    );
  }

  @override
  Future<String> uploadGroupAvatar({
    required String conversationId,
    required List<int> bytes,
    required String fileExtension,
  }) async {
    final ext = fileExtension.toLowerCase().replaceAll('.', '');
    if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
      throw const ValidationFailure('Use a JPG, PNG, or WebP image.');
    }
    final objectPath =
        'groups/$conversationId/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };

    try {
      await _client.storage.from('avatars').uploadBinary(
            objectPath,
            Uint8List.fromList(bytes),
            fileOptions: sb.FileOptions(contentType: contentType, upsert: true),
          );
      final publicUrl = _client.storage.from('avatars').getPublicUrl(objectPath);
      await updateGroupProfile(
        conversationId: conversationId,
        avatarUrl: publicUrl,
      );
      return publicUrl;
    } on Failure {
      rethrow;
    } on sb.StorageException catch (e) {
      throw ValidationFailure(e.message);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to upload group image.');
    }
  }

  @override
  Future<void> addGroupMembers({
    required String conversationId,
    required List<String> userIds,
  }) {
    return _runGuard(
      () => _client.rpc<void>(
        'add_group_members',
        params: {
          'p_conversation_id': conversationId,
          'p_user_ids': userIds,
        },
      ),
      fallbackMessage: 'Failed to add members.',
    );
  }

  @override
  Future<void> removeGroupMember({
    required String conversationId,
    required String targetUserId,
  }) {
    return _runGuard(
      () => _client.rpc<void>(
        'remove_group_member',
        params: {
          'p_conversation_id': conversationId,
          'p_target_user_id': targetUserId,
        },
      ),
      fallbackMessage: 'Failed to remove member.',
    );
  }

  @override
  Future<void> setGroupMemberRole({
    required String conversationId,
    required String targetUserId,
    required GroupRole role,
  }) {
    return _runGuard(
      () => _client.rpc<void>(
        'set_group_member_role',
        params: {
          'p_conversation_id': conversationId,
          'p_target_user_id': targetUserId,
          'p_role': role == GroupRole.admin ? 'admin' : 'member',
        },
      ),
      fallbackMessage: 'Failed to update member role.',
    );
  }

  @override
  Future<void> leaveGroup(String conversationId) {
    return _runGuard(
      () => _client.rpc<void>(
        'leave_group',
        params: {'p_conversation_id': conversationId},
      ),
      fallbackMessage: 'Failed to leave group.',
    );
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

  @override
  Future<List<ChatMessage>> getMessages({
    required String conversationId,
    DateTime? before,
    int limit = 30,
  }) async {
    try {
      var query = _client
          .from('messages')
          .select(_messageSelect)
          .eq('conversation_id', conversationId);

      if (before != null) {
        query = query.lt('created_at', before.toUtc().toIso8601String());
      }

      final rows = await query
          .order('created_at', ascending: false)
          .limit(limit);

      final messages = rows.map(ChatMessage.fromJson).toList();
      return await _attachSignedImageUrls(messages);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to load messages.');
    }
  }

  @override
  Future<ChatMessage> sendTextMessage({
    required String conversationId,
    required String body,
    String? replyToMessageId,
  }) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Message cannot be empty.');
    }
    try {
      final row = await _client
          .from('messages')
          .insert({
            'conversation_id': conversationId,
            'sender_id': _uid,
            'type': 'text',
            'body': trimmed,
            'reply_to_message_id': ?replyToMessageId,
          })
          .select(_messageSelect)
          .single();
      return ChatMessage.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to send message.');
    }
  }

  @override
  Future<ChatMessage> sendAttachmentMessage({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String mimeType,
    required MessageType type,
    String caption = '',
    String? replyToMessageId,
  }) async {
    final uid = _uid;
    final messageId = _uuid.v4();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final bucketPath = '$conversationId/$messageId/$safeName';

    try {
      await _client.storage.from('chat-attachments').uploadBinary(
            bucketPath,
            Uint8List.fromList(bytes),
            fileOptions: sb.FileOptions(contentType: mimeType),
          );

      await _client.from('messages').insert({
        'id': messageId,
        'conversation_id': conversationId,
        'sender_id': uid,
        'type': type == MessageType.image ? 'image' : 'file',
        'body': caption.trim(),
        'reply_to_message_id': ?replyToMessageId,
      });

      await _client.from('attachments').insert({
        'message_id': messageId,
        'bucket_path': bucketPath,
        'mime_type': mimeType,
        'file_name': fileName,
        'size_bytes': bytes.length,
      });

      final row = await _client
          .from('messages')
          .select(_messageSelect)
          .eq('id', messageId)
          .single();

      final hydrated = await _attachSignedImageUrls([ChatMessage.fromJson(row)]);
      return hydrated.first;
    } on sb.StorageException catch (e) {
      throw ValidationFailure(e.message);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to upload attachment.');
    }
  }

  @override
  Future<void> toggleReaction({
    required String messageId,
    required String emoji,
  }) async {
    final uid = _uid;
    try {
      final existing = await _client
          .from('message_reactions')
          .select('emoji')
          .eq('message_id', messageId)
          .eq('user_id', uid)
          .eq('emoji', emoji)
          .maybeSingle();

      if (existing != null) {
        await _client
            .from('message_reactions')
            .delete()
            .eq('message_id', messageId)
            .eq('user_id', uid)
            .eq('emoji', emoji);
      } else {
        await _client.from('message_reactions').insert({
          'message_id': messageId,
          'user_id': uid,
          'emoji': emoji,
        });
      }
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Could not update reaction.');
    }
  }

  @override
  Future<void> deleteMessage(String messageId) async {
    try {
      await _client.rpc<void>(
        'soft_delete_message',
        params: {'p_message_id': messageId},
      );
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to delete message.');
    }
  }

  @override
  Future<void> markConversationRead({
    required String conversationId,
    String? messageId,
  }) async {
    try {
      await _client.rpc<void>(
        'mark_conversation_read',
        params: {
          'p_conversation_id': conversationId,
          'p_message_id': ?messageId,
        },
      );
    } catch (_) {
      // Non-fatal: read cursor retries on next message or focus.
    }
  }

  @override
  Stream<ChatRealtimeEvent> watchConversation(String conversationId) {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();

    late final StreamController<ChatRealtimeEvent> controller;
    final channel = _client.channel('kora:chat:$conversationId');

    controller = StreamController<ChatRealtimeEvent>(
      onListen: () {
        _activeChatChannels[conversationId] = channel;
        channel
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.all,
              schema: 'public',
              table: 'messages',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'conversation_id',
                value: conversationId,
              ),
              callback: (payload) async {
                final record = payload.newRecord;
                final id = record['id'] as String?;
                if (id == null) return;
                try {
                  final row = await _client
                      .from('messages')
                      .select(_messageSelect)
                      .eq('id', id)
                      .maybeSingle();
                  if (row == null || controller.isClosed) return;
                  final hydrated =
                      await _attachSignedImageUrls([ChatMessage.fromJson(row)]);
                  if (!controller.isClosed) {
                    controller.add(MessageUpsertedEvent(hydrated.first));
                  }
                } catch (_) {
                  if (!controller.isClosed) {
                    controller.add(
                      MessageUpsertedEvent(ChatMessage.fromJson(record)),
                    );
                  }
                }
              },
            )
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.insert,
              schema: 'public',
              table: 'message_reactions',
              callback: (payload) {
                final record = payload.newRecord;
                final messageId = record['message_id'] as String?;
                final userId = record['user_id'] as String?;
                final emoji = record['emoji'] as String?;
                if (messageId != null &&
                    userId != null &&
                    emoji != null &&
                    !controller.isClosed) {
                  controller.add(
                    ReactionChangedEvent(
                      messageId: messageId,
                      userId: userId,
                      emoji: emoji,
                      added: true,
                    ),
                  );
                }
              },
            )
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.delete,
              schema: 'public',
              table: 'message_reactions',
              callback: (payload) {
                final record = payload.oldRecord;
                final messageId = record['message_id'] as String?;
                final userId = record['user_id'] as String?;
                final emoji = record['emoji'] as String?;
                if (messageId != null &&
                    userId != null &&
                    emoji != null &&
                    !controller.isClosed) {
                  controller.add(
                    ReactionChangedEvent(
                      messageId: messageId,
                      userId: userId,
                      emoji: emoji,
                      added: false,
                    ),
                  );
                }
              },
            )
            .onPostgresChanges(
              event: sb.PostgresChangeEvent.update,
              schema: 'public',
              table: 'conversation_members',
              filter: sb.PostgresChangeFilter(
                type: sb.PostgresChangeFilterType.eq,
                column: 'conversation_id',
                value: conversationId,
              ),
              callback: (payload) {
                final record = payload.newRecord;
                final memberId = record['user_id'] as String?;
                final readAtRaw = record['last_read_at'] as String?;
                final readAt =
                    readAtRaw != null ? DateTime.tryParse(readAtRaw) : null;
                if (memberId != null &&
                    memberId != uid &&
                    readAt != null &&
                    !controller.isClosed) {
                  controller.add(
                    ReadReceiptUpdatedEvent(
                      userId: memberId,
                      readAt: readAt.toUtc(),
                    ),
                  );
                }
              },
            )
            .onBroadcast(
              event: 'typing',
              callback: (payload) {
                final senderId = payload['user_id'] as String?;
                final isTyping = payload['is_typing'] as bool? ?? false;
                if (senderId != null &&
                    senderId != uid &&
                    !controller.isClosed) {
                  controller.add(
                    TypingChangedEvent(userId: senderId, isTyping: isTyping),
                  );
                }
              },
            )
            .subscribe();
      },
      onCancel: () async {
        _activeChatChannels.remove(conversationId);
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> sendTyping({
    required String conversationId,
    required bool isTyping,
  }) async {
    final uid = _client.auth.currentUser?.id;
    final channel = _activeChatChannels[conversationId];
    if (uid == null || channel == null || !channel.canPush) return;
    await channel.sendBroadcastMessage(
      event: 'typing',
      payload: {'user_id': uid, 'is_typing': isTyping},
    );
  }

  @override
  Future<String> getSignedAttachmentUrl(String bucketPath) async {
    try {
      return await _client.storage
          .from('chat-attachments')
          .createSignedUrl(bucketPath, 3600);
    } on sb.StorageException catch (e) {
      throw ValidationFailure(e.message);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Could not open attachment.');
    }
  }

  @override
  Stream<Set<String>> watchOnlineUserIds() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return const Stream.empty();

    late final StreamController<Set<String>> controller;
    final channel = _client.channel('kora:presence');

    void emitPresence() {
      if (controller.isClosed) return;
      final online = <String>{};
      for (final state in channel.presenceState()) {
        for (final item in state.presences) {
          final id = item.payload['user_id'] as String?;
          if (id != null) online.add(id);
        }
      }
      controller.add(online);
    }

    controller = StreamController<Set<String>>(
      onListen: () {
        channel.onPresenceSync((_) => emitPresence()).subscribe((
          status,
          _,
        ) async {
          if (status == sb.RealtimeSubscribeStatus.subscribed) {
            final settings = await getPrivacySettings();
            if (settings.lastSeenVisibility != LastSeenVisibility.nobody) {
              await channel.track({'user_id': uid});
            }
          }
        });
      },
      onCancel: () async {
        await _client.removeChannel(channel);
        await controller.close();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> heartbeatLastSeen() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _client
          .from('profiles')
          .update({'last_seen_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', uid);
    } catch (_) {
      // Heartbeat failure is non-fatal.
    }
  }

  @override
  Future<PrivacySettings> getPrivacySettings() async {
    final uid = _uid;
    try {
      final row = await _client
          .from('user_settings')
          .select('last_seen_visibility, read_receipts_enabled, push_enabled')
          .eq('user_id', uid)
          .maybeSingle();
      if (row == null) return const PrivacySettings();
      return PrivacySettings.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      return const PrivacySettings();
    }
  }

  @override
  Future<PrivacySettings> updatePrivacySettings(
    PrivacySettings settings,
  ) async {
    final uid = _uid;
    try {
      final row = await _client
          .from('user_settings')
          .upsert({
            'user_id': uid,
            'last_seen_visibility': settings.lastSeenDbValue,
            'read_receipts_enabled': settings.readReceiptsEnabled,
            'push_enabled': settings.pushEnabled,
          })
          .select('last_seen_visibility, read_receipts_enabled, push_enabled')
          .single();
      return PrivacySettings.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to update privacy settings.');
    }
  }

  Future<List<ChatMessage>> _attachSignedImageUrls(
    List<ChatMessage> messages,
  ) async {
    final imagePaths = <String>[];
    for (final m in messages) {
      for (final a in m.attachments) {
        if (a.isImage && a.signedUrl == null) {
          imagePaths.add(a.bucketPath);
        }
      }
    }
    if (imagePaths.isEmpty) return messages;

    try {
      final results = await _client.storage
          .from('chat-attachments')
          .createSignedUrlsResult(imagePaths, 3600);
      final urlByPath = <String, String>{
        for (final entry in results.whereType<sb.SignedUrlSuccess>())
          entry.path: entry.signedUrl,
      };
      return messages.map((m) {
        if (m.attachments.isEmpty) return m;
        return m.copyWith(
          attachments: m.attachments
              .map((a) => a.copyWith(signedUrl: urlByPath[a.bucketPath]))
              .toList(),
        );
      }).toList();
    } catch (_) {
      return messages;
    }
  }
}
