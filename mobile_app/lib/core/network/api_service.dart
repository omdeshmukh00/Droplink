import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../../models/file_item_model.dart';
import '../../models/webrtc_config_model.dart';

class P2PSessionResult {
  final String shareId;
  final String formattedShareId;
  final String shareUrl;
  final String token;

  P2PSessionResult({
    required this.shareId,
    required this.formattedShareId,
    required this.shareUrl,
    required this.token,
  });
}

class ShareVerifyResult {
  final bool valid;
  final String? mode; // 'p2p' | 'cloud'
  final String? token;
  final String? originalName;
  final int size;
  final String? message;

  ShareVerifyResult({
    required this.valid,
    this.mode,
    this.token,
    this.originalName,
    this.size = 0,
    this.message,
  });
}

class BulkSessionResult {
  final String sessionId;
  final String bulkCode;
  final String formattedBulkCode;
  final String shareUrl;

  BulkSessionResult({
    required this.sessionId,
    required this.bulkCode,
    required this.formattedBulkCode,
    required this.shareUrl,
  });
}

class BulkSessionVerifyResult {
  final bool valid;
  final String? sessionId;
  final String? bulkCode;
  final String? status;
  final int participantCount;
  final String? message;

  BulkSessionVerifyResult({
    required this.valid,
    this.sessionId,
    this.bulkCode,
    this.status,
    this.participantCount = 0,
    this.message,
  });
}

class BulkJoinResult {
  final String sessionId;
  final String bulkCode;
  final String participantId;
  final String displayName;

  BulkJoinResult({
    required this.sessionId,
    required this.bulkCode,
    required this.participantId,
    required this.displayName,
  });
}

class SystemStatusResult {
  final bool aiEnabled;
  final bool maintenanceAll;
  final bool maintenanceSend;
  final bool maintenanceReceive;
  final bool maintenanceBulk;
  final String maintenanceMessage;

  const SystemStatusResult({
    this.aiEnabled = true,
    this.maintenanceAll = false,
    this.maintenanceSend = false,
    this.maintenanceReceive = false,
    this.maintenanceBulk = false,
    this.maintenanceMessage =
        'This DropLink module is temporarily under maintenance by the administrator.',
  });

  factory SystemStatusResult.fromJson(Map<String, dynamic> json) {
    final maint = json['maintenance'] as Map<String, dynamic>? ?? {};
    final all = maint['all'] == true;
    final msg = maint['message']?.toString().trim() ?? '';
    return SystemStatusResult(
      aiEnabled: json['aiEnabled'] != false,
      maintenanceAll: all,
      maintenanceSend: all || maint['send'] == true,
      maintenanceReceive: all || maint['receive'] == true,
      maintenanceBulk: all || maint['bulk'] == true,
      maintenanceMessage: msg.isNotEmpty
          ? msg
          : 'This DropLink module is temporarily under maintenance by the administrator.',
    );
  }
}

class ApiService {
  final http.Client _client;
  final String _baseUrl;

  ApiService({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? ApiConfig.apiBaseUrl;

  Future<bool> checkHealth() async {
    try {
      final uri = Uri.parse('$_baseUrl${ApiConfig.healthEndpoint}');
      final response = await _client.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        return decoded['success'] == true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<WebRtcConfigModel> fetchWebRtcConfig({bool turnOnly = false}) async {
    final query = turnOnly ? '?turnOnly=true' : '';
    final uri = Uri.parse('$_baseUrl${ApiConfig.webrtcConfigEndpoint}$query');

    final response = await _client.get(uri).timeout(const Duration(seconds: 15));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return WebRtcConfigModel.fromJson(decoded);
    } else {
      throw Exception('Failed to load WebRTC configuration: HTTP ${response.statusCode}');
    }
  }

  /// Creates a P2P transfer session in the backend database and returns the 9-char Share ID.
  Future<P2PSessionResult> initiateP2PTransfer({
    required String originalName,
    required int size,
    required String mimeType,
    String? senderName,
    bool receiverLimitEnabled = true,
    int receiverLimit = 1,
    int maxDownloads = 1,
    String transferType = 'single',
  }) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.initiateP2PEndpoint}');
    final payload = <String, dynamic>{
      'originalName': originalName,
      'size': size,
      'mimeType': mimeType,
      if (senderName != null && senderName.trim().isNotEmpty) 'senderName': senderName.trim(),
      'receiverLimitEnabled': receiverLimitEnabled,
      'receiverLimit': receiverLimit,
      'maxDownloads': maxDownloads,
      'transferType': transferType,
    };

    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final rawShareId = data['shareId']?.toString() ?? '';
      final cleanId = ApiConfig.normalizeShareId(rawShareId);
      if (cleanId.isEmpty) {
        throw Exception('Server returned an invalid Share ID');
      }
      return P2PSessionResult(
        shareId: cleanId,
        formattedShareId: ApiConfig.formatShareIdForDisplay(cleanId),
        shareUrl: ApiConfig.buildDirectShareUrl(cleanId),
        token: data['token']?.toString() ?? '',
      );
    }

    throw Exception(decoded['message']?.toString() ?? 'Failed to create transfer session');
  }

  /// Verifies a Share ID against the backend HTTP API.
  Future<ShareVerifyResult> verifyShareId(String shareId) async {
    final cleanId = ApiConfig.normalizeShareId(shareId);
    if (cleanId.isEmpty) {
      return ShareVerifyResult(valid: false, message: 'Please enter a valid Share ID');
    }

    final uri = Uri.parse('$_baseUrl${ApiConfig.verifyShareIdEndpoint}/$cleanId');
    final response = await _client.get(uri).timeout(const Duration(seconds: 30));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 200 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final nested = data['data'] as Map<String, dynamic>?;
      return ShareVerifyResult(
        valid: data['valid'] == true,
        mode: data['mode']?.toString(),
        token: nested?['token']?.toString(),
        originalName: nested?['originalName']?.toString(),
        size: (nested?['size'] as num?)?.toInt() ?? 0,
      );
    }

    return ShareVerifyResult(
      valid: false,
      message: decoded['message']?.toString() ?? 'ShareID is Invalid',
    );
  }

  /// Uploads files via cloud fallback (`POST /api/v1/transfers`).
  Future<P2PSessionResult> uploadCloudFallback({
    required List<FileItemModel> files,
    bool receiverLimitEnabled = false,
    int receiverLimit = 1,
  }) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.transfersBaseEndpoint}');
    final request = http.MultipartRequest('POST', uri);

    request.fields['receiverLimitEnabled'] = receiverLimitEnabled.toString();
    request.fields['receiverLimit'] = receiverLimit.toString();
    request.fields['maxDownloads'] = receiverLimit.toString();

    for (final item in files) {
      if (item.path == null) continue;
      final file = File(item.path!);
      if (await file.exists()) {
        request.files.add(await http.MultipartFile.fromPath('files', file.path, filename: item.name));
      }
    }

    if (request.files.isEmpty) {
      throw Exception('No accessible local files to upload.');
    }

    final streamed = await _client.send(request).timeout(const Duration(minutes: 3));
    final body = await streamed.stream.bytesToString();
    final decoded = jsonDecode(body) as Map<String, dynamic>;

    if (streamed.statusCode >= 200 && streamed.statusCode < 300 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final cleanId = ApiConfig.normalizeShareId(data['shareId']?.toString() ?? '');
      return P2PSessionResult(
        shareId: cleanId,
        formattedShareId: ApiConfig.formatShareIdForDisplay(cleanId),
        shareUrl: ApiConfig.buildDirectShareUrl(cleanId),
        token: data['token']?.toString() ?? '',
      );
    }

    throw Exception(decoded['message']?.toString() ?? 'Cloud upload failed');
  }

  /// Downloads cloud fallback file bytes from `/api/v1/transfers/:token/download`.
  Future<Uint8List> downloadCloudTransferBytes(
    String token, {
    void Function(int receivedBytes, int totalBytes)? onProgress,
  }) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.transfersBaseEndpoint}/$token/download');
    final request = http.Request('GET', uri);
    final response = await _client.send(request).timeout(const Duration(minutes: 3));

    if (response.statusCode != 200) {
      throw Exception('Failed to download transfer (HTTP ${response.statusCode})');
    }

    final total = response.contentLength ?? 0;
    final builder = BytesBuilder(copy: false);
    int received = 0;

    await for (final chunk in response.stream) {
      builder.add(chunk);
      received += chunk.length;
      if (onProgress != null) {
        onProgress(received, total);
      }
    }

    return builder.takeBytes();
  }

  /// Creates a Bulk Host session on the backend (`POST /api/v1/bulk/sessions`).
  Future<BulkSessionResult> createBulkSession({String? hostSocketId}) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.bulkSessionsEndpoint}');
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'hostSocketId': ?hostSocketId,
          }),
        )
        .timeout(const Duration(seconds: 30));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final cleanCode = ApiConfig.normalizeShareId(data['bulkCode']?.toString() ?? '');
      final sessionId = data['sessionId']?.toString() ?? '';
      if (cleanCode.isEmpty || sessionId.isEmpty) {
        throw Exception('Server returned an invalid bulk session');
      }
      return BulkSessionResult(
        sessionId: sessionId,
        bulkCode: cleanCode,
        formattedBulkCode: ApiConfig.formatShareIdForDisplay(cleanCode),
        shareUrl: ApiConfig.buildBulkShareUrl(cleanCode),
      );
    }

    final errorObj = decoded['error'] as Map<String, dynamic>?;
    throw Exception(
      errorObj?['message']?.toString() ??
          decoded['message']?.toString() ??
          'Failed to create bulk session',
    );
  }

  /// Verifies whether a Bulk session code is currently ACTIVE (`GET /api/v1/bulk/sessions/:bulkCode`).
  Future<BulkSessionVerifyResult> verifyBulkCode(String bulkCode) async {
    final cleanCode = ApiConfig.normalizeShareId(bulkCode);
    if (cleanCode.isEmpty) {
      return BulkSessionVerifyResult(valid: false, message: 'Enter a valid 9-digit bulk code');
    }

    final uri = Uri.parse('$_baseUrl${ApiConfig.bulkSessionsEndpoint}/$cleanCode');
    final response = await _client.get(uri).timeout(const Duration(seconds: 30));
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode == 200 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final status = data['status']?.toString();
      final isActive = status == 'ACTIVE';
      return BulkSessionVerifyResult(
        valid: isActive,
        sessionId: data['sessionId']?.toString(),
        bulkCode: ApiConfig.normalizeShareId(data['bulkCode']?.toString() ?? cleanCode),
        status: status,
        participantCount: (data['participantCount'] as num?)?.toInt() ?? 0,
        message: isActive ? null : 'Bulk session is closed',
      );
    }

    final errorObj = decoded['error'] as Map<String, dynamic>?;
    return BulkSessionVerifyResult(
      valid: false,
      message: errorObj?['message']?.toString() ?? 'Bulk session not found or closed',
    );
  }

  /// Joins an active Bulk session (`POST /api/v1/bulk/sessions/:sessionId/join`).
  Future<BulkJoinResult> joinBulkSession({
    required String codeOrSessionId,
    required String displayName,
    String? socketId,
  }) async {
    final cleanId = ApiConfig.normalizeShareId(codeOrSessionId);
    final uri = Uri.parse('$_baseUrl${ApiConfig.bulkSessionsEndpoint}/$cleanId/join');
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'displayName': displayName.trim(),
            'socketId': ?socketId,
          }),
        )
        .timeout(const Duration(seconds: 30));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      return BulkJoinResult(
        sessionId: data['sessionId']?.toString() ?? '',
        bulkCode: ApiConfig.normalizeShareId(data['bulkCode']?.toString() ?? cleanId),
        participantId: data['participantId']?.toString() ?? '',
        displayName: data['displayName']?.toString() ?? displayName.trim(),
      );
    }

    final errorObj = decoded['error'] as Map<String, dynamic>?;
    throw Exception(
      errorObj?['message']?.toString() ?? 'Failed to join bulk session',
    );
  }

  /// Ends a Bulk Host session on the backend (`DELETE /api/v1/bulk/sessions/:sessionId`).
  Future<void> endBulkSession(String sessionId) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.bulkSessionsEndpoint}/$sessionId');
    await _client.delete(uri).timeout(const Duration(seconds: 15));
  }

  /// Deletes/ends an active direct transfer session on the backend (`DELETE /api/v1/transfers/:token`).
  Future<void> deleteTransfer(String token) async {
    if (token.isEmpty) return;
    final uri = Uri.parse('$_baseUrl${ApiConfig.transfersBaseEndpoint}/$token');
    await _client.delete(uri).timeout(const Duration(seconds: 15));
  }

  /// Sends a prompt and optional conversation history to DropLink AI (`POST /api/v1/ai/chat`).
  Future<String> sendAiChatMessage({
    required String message,
    List<Map<String, String>> history = const [],
    String platform = 'android',
    String? screen,
  }) async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.aiChatEndpoint}');
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'message': message.trim(),
            if (history.isNotEmpty) 'history': history,
            'context': {
              'platform': platform,
              if (screen != null && screen.isNotEmpty) 'screen': screen,
            },
          }),
        )
        .timeout(const Duration(seconds: 30));

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300 && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>? ?? {};
      final reply = data['reply']?.toString().trim() ?? '';
      if (reply.isNotEmpty) return reply;
    }

    throw Exception(decoded['message']?.toString() ?? 'Failed to get AI response');
  }

  /// Fetches live admin-controlled AI and maintenance switches (`GET /api/v1/system/status`).
  Future<SystemStatusResult> fetchSystemStatus() async {
    final uri = Uri.parse('$_baseUrl${ApiConfig.systemStatusEndpoint}');
    final response = await _client.get(uri).timeout(const Duration(seconds: 8));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      if (decoded['success'] == true && decoded['data'] is Map<String, dynamic>) {
        return SystemStatusResult.fromJson(decoded['data'] as Map<String, dynamic>);
      }
    }
    return const SystemStatusResult();
  }
}
