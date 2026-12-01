/// Domain representation of the signed-in user and profile completion state.
class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.emailConfirmed,
    this.username,
    this.displayName = '',
  });

  final String id;
  final String email;
  final bool emailConfirmed;
  final String? username;
  final String displayName;

  bool get hasUsername => username != null && username!.isNotEmpty;

  AuthUser copyWith({
    String? email,
    bool? emailConfirmed,
    String? username,
    String? displayName,
  }) {
    return AuthUser(
      id: id,
      email: email ?? this.email,
      emailConfirmed: emailConfirmed ?? this.emailConfirmed,
      username: username ?? this.username,
      displayName: displayName ?? this.displayName,
    );
  }
}

/// High-level authentication lifecycle events emitted by [AuthRepository].
enum AuthEventKind {
  signedIn,
  signedOut,
  tokenRefreshed,
  userUpdated,
  passwordRecovery,
}
