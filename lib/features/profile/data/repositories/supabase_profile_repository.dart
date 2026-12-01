import 'dart:io';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../../core/error/failures.dart';
import '../../../../core/utils/validators.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';

/// Supabase-backed implementation of [ProfileRepository].
class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(this._client);

  final sb.SupabaseClient _client;

  static const String _publicColumns =
      'id, username, display_name, bio, avatar_url, username_changed_at, last_seen_at';

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      throw const AuthFailure('You must be signed in.');
    }
    return id;
  }

  @override
  Future<UserProfile?> getMyProfile() async {
    try {
      final row = await _client
          .from('profiles')
          .select(_publicColumns)
          .eq('id', _uid)
          .maybeSingle();
      if (row == null) return null;
      return UserProfile.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Unable to load your profile.');
    }
  }

  @override
  Future<UserProfile?> getProfileByHandle(String handle) async {
    final normalized = AppValidators.normalizeHandle(handle);
    if (normalized.isEmpty) return null;
    try {
      final row = await _client
          .from('profiles')
          .select(_publicColumns)
          .ilike('username', normalized)
          .maybeSingle();
      if (row == null) return null;
      return UserProfile.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Unable to load user profile.');
    }
  }

  @override
  Future<List<UserProfile>> discoverProfiles({
    int limit = 25,
    int offset = 0,
  }) async {
    try {
      final uid = _uid;
      final blockedIds = await _loadBlockedUserIds();
      final rows = await _client
          .from('profiles')
          .select(_publicColumns)
          .not('username', 'is', null)
          .neq('id', uid)
          .order('last_seen_at', ascending: false)
          .range(offset, offset + limit - 1);

      return rows
          .map(UserProfile.fromJson)
          .where((p) => !blockedIds.contains(p.id))
          .toList();
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Unable to load directory.');
    }
  }

  @override
  Future<List<UserProfile>> searchProfiles(
    String query, {
    int limit = 25,
  }) async {
    final cleaned = query.trim();
    if (cleaned.isEmpty) return const [];

    final handleQuery = AppValidators.normalizeHandle(cleaned);
    final sanitized = _escapeLikePattern(handleQuery);
    final nameSanitized = _escapeLikePattern(cleaned);

    try {
      final uid = _uid;
      final blockedIds = await _loadBlockedUserIds();
      final filter = cleaned.startsWith('@')
          ? 'username.ilike.%$sanitized%'
          : 'username.ilike.%$sanitized%,display_name.ilike.%$nameSanitized%';

      final rows = await _client
          .from('profiles')
          .select(_publicColumns)
          .not('username', 'is', null)
          .neq('id', uid)
          .or(filter)
          .limit(limit);

      return rows
          .map(UserProfile.fromJson)
          .where((p) => !blockedIds.contains(p.id))
          .toList();
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Search failed. Please try again.');
    }
  }

  @override
  Future<UsernameAvailability> checkUsernameAvailable(String username) async {
    final normalized = AppValidators.normalizeHandle(username);
    final localError = AppValidators.username(normalized);
    if (localError != null) {
      return UsernameAvailability(
        available: false,
        normalized: normalized.toLowerCase(),
        reason: localError,
      );
    }

    try {
      final result = await _client.rpc<Map<String, dynamic>>(
        'check_username_available',
        params: {'p_username': normalized},
      );
      return UsernameAvailability.fromJson(result);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Could not verify handle availability.');
    }
  }

  @override
  Future<UserProfile> reserveUsername(String username) async {
    final normalized = AppValidators.normalizeHandle(username);
    final localError = AppValidators.username(normalized);
    if (localError != null) {
      throw ValidationFailure(localError);
    }

    try {
      await _client.rpc<Map<String, dynamic>>(
        'reserve_username',
        params: {'p_username': normalized},
      );
      final updated = await getMyProfile();
      if (updated == null) {
        throw const NotFoundFailure('Profile not found after reservation.');
      }
      return updated;
    } on Failure {
      rethrow;
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      throw const UnexpectedFailure('Failed to reserve handle.');
    }
  }

  @override
  Future<UserProfile> updateProfile({
    required String displayName,
    required String bio,
  }) async {
    final cleanName = displayName.trim();
    if (cleanName.length < 2 || cleanName.length > 60) {
      throw const ValidationFailure(
        'Display name must be between 2 and 60 characters.',
      );
    }
    final cleanBio = bio.trim();
    if (cleanBio.length > 200) {
      throw const ValidationFailure('Bio must be 200 characters or fewer.');
    }

    try {
      final row = await _client
          .from('profiles')
          .update({'display_name': cleanName, 'bio': cleanBio})
          .eq('id', _uid)
          .select(_publicColumns)
          .single();
      return UserProfile.fromJson(row);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to update profile.');
    }
  }

  @override
  Future<String> uploadAvatar({
    required List<int> bytes,
    required String fileExtension,
  }) async {
    final ext = fileExtension.toLowerCase().replaceAll('.', '');
    if (!{'jpg', 'jpeg', 'png', 'webp'}.contains(ext)) {
      throw const ValidationFailure('Use a JPG, PNG, or WebP image.');
    }

    final uid = _uid;
    final objectPath = '$uid/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };

    try {
      await _client.storage.from('avatars').uploadBinary(
            objectPath,
            Uint8List.fromList(bytes),
            fileOptions: sb.FileOptions(
              contentType: contentType,
              upsert: true,
            ),
          );
      final publicUrl = _client.storage.from('avatars').getPublicUrl(objectPath);
      await _client
          .from('profiles')
          .update({'avatar_url': publicUrl})
          .eq('id', uid);
      return publicUrl;
    } on sb.StorageException catch (e) {
      throw ValidationFailure(e.message);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to upload avatar.');
    }
  }

  @override
  Future<List<BlockedUserEntry>> getBlockedUsers() async {
    try {
      final rows = await _client
          .from('blocked_users')
          .select(
            'blocked_id, created_at, profiles!blocked_users_blocked_id_fkey(username, display_name, avatar_url)',
          )
          .eq('blocker_id', _uid)
          .order('created_at', ascending: false);

      return rows.map((row) {
        final profile = row['profiles'] as Map<String, dynamic>?;
        return BlockedUserEntry(
          userId: row['blocked_id'] as String,
          blockedAt: DateTime.tryParse(row['created_at'] as String? ?? '') ??
              DateTime.now().toUtc(),
          username: profile?['username'] as String?,
          displayName: (profile?['display_name'] as String?) ?? '',
          avatarUrl: profile?['avatar_url'] as String?,
        );
      }).toList();
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Unable to load blocked users.');
    }
  }

  @override
  Future<bool> isUserBlocked(String userId) async {
    try {
      final row = await _client
          .from('blocked_users')
          .select('blocked_id')
          .eq('blocker_id', _uid)
          .eq('blocked_id', userId)
          .maybeSingle();
      return row != null;
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> blockUser(String userId) async {
    try {
      await _client.from('blocked_users').upsert({
        'blocker_id': _uid,
        'blocked_id': userId,
      });
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to block user.');
    }
  }

  @override
  Future<void> unblockUser(String userId) async {
    try {
      await _client
          .from('blocked_users')
          .delete()
          .eq('blocker_id', _uid)
          .eq('blocked_id', userId);
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to unblock user.');
    }
  }

  @override
  Future<void> reportUser({
    required String userId,
    required String reason,
    String details = '',
  }) async {
    try {
      await _client.from('user_reports').insert({
        'reporter_id': _uid,
        'reported_user_id': userId,
        'reason': reason.trim(),
        'details': details.trim(),
      });
    } on sb.PostgrestException catch (e) {
      throw ValidationFailure(e.message, code: e.code);
    } on SocketException {
      throw const NetworkFailure();
    } catch (e) {
      if (e is Failure) rethrow;
      throw const UnexpectedFailure('Failed to submit report.');
    }
  }

  Future<Set<String>> _loadBlockedUserIds() async {
    final rows = await _client
        .from('blocked_users')
        .select('blocked_id')
        .eq('blocker_id', _uid);
    return rows.map((e) => e['blocked_id'] as String).toSet();
  }

  String _escapeLikePattern(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }
}
