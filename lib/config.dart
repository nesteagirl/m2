/// Build-time settings. The Mendeley app ID and key are passed with --dart-define at build time
/// (see CLAUDE.md) and are never written into the project.
class Config {
  static const clientId = String.fromEnvironment('M2_CLIENT_ID');
  static const clientSecret = String.fromEnvironment('M2_CLIENT_SECRET');

  /// Must match the redirect address registered for the app on dev.mendeley.com exactly.
  static const redirectUri = 'http://localhost:5050/oauth';

  static const apiBase = 'https://api.mendeley.com';

  /// Mendeley's firewall blocks requests without a recognisable app identity.
  static const userAgent = 'M2/1.0 (Android)';

  static bool get hasCredentials => clientId.isNotEmpty && clientSecret.isNotEmpty;
}
