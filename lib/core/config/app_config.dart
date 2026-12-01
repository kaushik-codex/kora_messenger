/// Runtime application configuration injected at build time via
/// `--dart-define` or `--dart-define-from-file=env.json`.
///
/// Secrets such as `SUPABASE_SERVICE_ROLE_KEY` or `ZEGO_SERVER_SECRET` must
/// never be placed in client-side configuration.
class AppConfig {
  const AppConfig({
    required this.environment,
    required this.appLinkHost,
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.zegoAppId,
  });

  factory AppConfig.fromEnvironment() {
    const environment = String.fromEnvironment('APP_ENV', defaultValue: 'dev');
    const appLinkHost = String.fromEnvironment(
      'APP_LINK_HOST',
      defaultValue: 'kora.app',
    );
    const rawSupabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    const zegoAppIdRaw = String.fromEnvironment('ZEGO_APP_ID');

    return AppConfig(
      environment: environment,
      appLinkHost: appLinkHost,
      supabaseUrl: normalizeSupabaseUrl(rawSupabaseUrl),
      supabaseAnonKey: publishableKey.isNotEmpty ? publishableKey : anonKey,
      zegoAppId: int.tryParse(zegoAppIdRaw),
    );
  }

  /// Strips trailing slashes or `/rest/v1` suffix if pasted from API settings.
  static String normalizeSupabaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.endsWith('/rest/v1')) {
      trimmed = trimmed.substring(0, trimmed.length - '/rest/v1'.length);
    }
    return trimmed;
  }

  final String environment;
  final String appLinkHost;
  final String supabaseUrl;
  final String supabaseAnonKey;
  final int? zegoAppId;

  bool get hasSupabaseConfig =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  bool get hasZegoConfig => zegoAppId != null && zegoAppId! > 0;
}
