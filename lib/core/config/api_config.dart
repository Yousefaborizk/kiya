class ApiConfig {
  ApiConfig._();

  // ── Production Backend URL (Fly.io) ──
  /// Can be replaced when testing: --dart-define=GATEWAY_URL=http://localhost:8080
  static const String baseUrl = String.fromEnvironment(
    'GATEWAY_URL',
    defaultValue: 'https://si-exporter-os.fly.dev',
  );

  static Uri get whatsappSendUri => Uri.parse('$baseUrl/send');
  static Uri get facebookSendUri => Uri.parse('$baseUrl/send/facebook');
  static Uri get mediaSendUri => Uri.parse('$baseUrl/send/media');
  static Uri get replyCommentUri => Uri.parse('$baseUrl/reply-comment');
  static Uri get postsUri => Uri.parse('$baseUrl/posts');
}
