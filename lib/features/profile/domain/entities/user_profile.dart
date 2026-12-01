import '../../../../core/constants/app_constants.dart';

/// Public social profile model. Never includes private email addresses.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    this.username,
    this.bio = '',
    this.avatarUrl,
    this.usernameChangedAt,
    this.lastSeenAt,
  });

  final String id;
  final String? username;
  final String displayName;
  final String bio;
  final String? avatarUrl;
  final DateTime? usernameChangedAt;
  final DateTime? lastSeenAt;

  bool get hasUsername => username != null && username!.isNotEmpty;

  String get effectiveName => displayName.trim().isNotEmpty
      ? displayName.trim()
      : (hasUsername ? '@$username' : 'Kora user');

  DateTime? get nextUsernameChangeAt => usernameChangedAt?.add(
        const Duration(days: AppConstants.usernameChangeCooldownDays),
      );

  bool canChangeUsernameAt(DateTime now) {
    if (!hasUsername || usernameChangedAt == null) return true;
    return !now.isBefore(nextUsernameChangeAt!);
  }

  int daysUntilUsernameChange(DateTime now) {
    final next = nextUsernameChangeAt;
    if (next == null || !now.isBefore(next)) return 0;
    final hours = next.difference(now).inHours;
    return (hours / 24).ceil();
  }

  String shareableProfileUrl(String appLinkHost) {
    final handle = username ?? '';
    return 'https://$appLinkHost/u/$handle';
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      username: json['username'] as String?,
      displayName: (json['display_name'] as String?) ?? '',
      bio: (json['bio'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
      usernameChangedAt: _parseDate(json['username_changed_at']),
      lastSeenAt: _parseDate(json['last_seen_at']),
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value)?.toUtc();
    }
    return null;
  }

  UserProfile copyWith({
    String? username,
    String? displayName,
    String? bio,
    String? avatarUrl,
    DateTime? usernameChangedAt,
    DateTime? lastSeenAt,
  }) {
    return UserProfile(
      id: id,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
      bio: bio ?? this.bio,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      usernameChangedAt: usernameChangedAt ?? this.usernameChangedAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }
}

/// Live availability response returned by `check_username_available` RPC.
class UsernameAvailability {
  const UsernameAvailability({
    required this.available,
    required this.normalized,
    this.reason,
  });

  final bool available;
  final String normalized;
  final String? reason;

  factory UsernameAvailability.fromJson(Map<String, dynamic> json) {
    return UsernameAvailability(
      available: json['available'] as bool? ?? false,
      normalized: (json['normalized'] as String?) ?? '',
      reason: json['reason'] as String?,
    );
  }
}

/// Represents a user blocked by the active account.
class BlockedUserEntry {
  const BlockedUserEntry({
    required this.userId,
    required this.blockedAt,
    this.username,
    this.displayName = '',
    this.avatarUrl,
  });

  final String userId;
  final DateTime blockedAt;
  final String? username;
  final String displayName;
  final String? avatarUrl;

  String get label =>
      username != null && username!.isNotEmpty ? '@$username' : displayName;
}
