import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../../models/webrtc_config_model.dart';

class ApiService {
  final http.Client _client;
  final String _baseUrl;

  ApiService({http.Client? client, String? baseUrl})
      : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? ApiConfig.apiBaseUrl;

  Future<bool> checkHealth() async {
    try {
      final uri = Uri.parse('$_baseUrl${ApiConfig.healthEndpoint}');
      final response = await _client.get(uri).timeout(const Duration(seconds: 10));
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

    final response = await _client.get(uri).timeout(const Duration(seconds: 12));

    if (response.statusCode == 200) {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return WebRtcConfigModel.fromJson(decoded);
    } else {
      throw Exception('Failed to load WebRTC configuration: HTTP ${response.statusCode}');
    }
  }
}
