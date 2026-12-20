class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.aiBaseUrl,
    required this.defaultTimezone,
    this.voiceTransport = 'device',
  });

  factory AppConfig.fromEnvironment() {
    return const AppConfig(
      supabaseUrl: String.fromEnvironment('SUPABASE_URL'),
      supabaseAnonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
      aiBaseUrl: String.fromEnvironment('NIMMY_AI_BASE_URL', defaultValue: ''),
      defaultTimezone: String.fromEnvironment(
        'NIMMY_TIMEZONE',
        defaultValue: 'Asia/Kolkata',
      ),
      voiceTransport: String.fromEnvironment(
        'NIMMY_VOICE_TRANSPORT',
        defaultValue: 'device',
      ),
    );
  }

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String aiBaseUrl;
  final String defaultTimezone;
  final String voiceTransport;

  bool get hasSupabaseConfiguration =>
      supabaseUrl.trim().isNotEmpty && supabaseAnonKey.trim().isNotEmpty;

  bool get hasSecureAiEndpoint {
    final uri = Uri.tryParse(aiBaseUrl.trim());
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty &&
        uri.userInfo.isEmpty && !uri.hasQuery && !uri.hasFragment &&
        (uri.path.isEmpty || uri.path == '/');
  }

  bool get usesLiveKitVoice => voiceTransport.trim().toLowerCase() == 'livekit';
}
