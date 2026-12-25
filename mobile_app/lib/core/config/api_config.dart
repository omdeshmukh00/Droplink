class ApiConfig {
  static const String apiBaseUrl = 'https://droplink-backend-dzt2.onrender.com';
  static const String webBaseUrl = 'https://droplink-indol.vercel.app';
  static const String githubProfileUrl = 'https://github.com/omdeshmukh00/';

  // Endpoints
  static const String healthEndpoint = '/health';
  static const String webrtcConfigEndpoint = '/api/v1/webrtc/config';
  static const String transfersBaseEndpoint = '/api/v1/transfers';
  static const String initiateP2PEndpoint = '/api/v1/transfers/initiate-p2p';
  static const String verifyShareIdEndpoint = '/api/v1/transfers/verify';
  static const String bulkSessionsEndpoint = '/api/v1/bulk/sessions';
  static const String aiChatEndpoint = '/api/v1/ai/chat';
  static const String systemStatusEndpoint = '/api/v1/system/status';

  /// Normalizes a Share/Bulk ID or URL (e.g. `https://droplink-indol.vercel.app/receive?code=QELUNPWUH`,
  /// `https://droplink-indol.vercel.app/bulk?code=134495949`, or `134 495 949`)
  /// into uppercase alphanumeric characters (`QELUNPWUH` / `134495949`).
  static String normalizeShareId(String input) {
    final cleaned = input.trim();
    if (cleaned.isEmpty) return '';

    final uri = Uri.tryParse(cleaned);
    if (uri != null &&
        (uri.hasScheme ||
            cleaned.contains('code=') ||
            cleaned.contains('/receive') ||
            cleaned.contains('/download') ||
            cleaned.contains('/bulk'))) {
      final queryCode = uri.queryParameters['code'] ??
          uri.queryParameters['id'] ??
          uri.queryParameters['shareId'];
      if (queryCode != null && queryCode.trim().isNotEmpty) {
        return queryCode.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      }
      final segMatch =
          RegExp(r'(?:receive|download|bulk)/([a-zA-Z0-9_-]+)').firstMatch(cleaned);
      if (segMatch != null) {
        return segMatch.group(1)!.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
      }
    }

    final paramMatch = RegExp(r'(?:code|id|shareId)=([a-zA-Z0-9_-]+)').firstMatch(cleaned);
    final raw = paramMatch != null ? paramMatch.group(1)! : cleaned;
    return raw.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
  }

  /// Formats a 9-character Share/Bulk ID with spaces (`134 495 949`) for display.
  static String formatShareIdForDisplay(String shareId) {
    final clean = normalizeShareId(shareId);
    if (clean.length != 9) return clean;
    return '${clean.substring(0, 3)} ${clean.substring(3, 6)} ${clean.substring(6, 9)}';
  }

  /// Builds the web-compatible direct share link (`https://droplink-indol.vercel.app/receive?code=...`).
  static String buildDirectShareUrl(String shareId) {
    final clean = normalizeShareId(shareId);
    return '$webBaseUrl/receive?code=$clean';
  }

  /// Builds the web-compatible bulk session link (`https://droplink-indol.vercel.app/bulk?code=...`).
  static String buildBulkShareUrl(String bulkCode) {
    final clean = normalizeShareId(bulkCode);
    return '$webBaseUrl/bulk?code=$clean';
  }
}
