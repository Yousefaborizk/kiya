class ApiConfig {
  ApiConfig._();

  // ── Production Backend URL (Fly.io) ──
  static const String baseUrl = 'https://si-exporter-os.fly.dev';

  // ── Gateway base URLs ──
  static String get whatsappGateway => baseUrl;
  static String get facebookGateway => baseUrl;

  // ── Full endpoints ──
  static Uri get whatsappSendUri => Uri.parse('$whatsappGateway/send');
  static Uri get facebookSendUri => Uri.parse('$facebookGateway/send/facebook');

  // ── Health check endpoints ──
  static Uri get whatsappHealthUri => Uri.parse('$whatsappGateway/health');
  static Uri get facebookHealthUri => Uri.parse('$facebookGateway/health');
}
