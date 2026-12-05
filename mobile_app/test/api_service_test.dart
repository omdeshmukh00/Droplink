import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/network/api_service.dart';

void main() {
  group('ApiService Unit Tests (Mocked - No Live Dependency)', () {
    test('checkHealth returns true on 200 success response', () async {
      final mockClient = MockClient((request) async {
        return http.Response(jsonEncode({'success': true, 'status': 'healthy'}), 200);
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final isHealthy = await service.checkHealth();
      expect(isHealthy, isTrue);
    });

    test('fetchWebRtcConfig parses STUN/TURN iceServers and isTurnOnlyMode accurately', () async {
      final mockResponse = {
        'success': true,
        'data': {
          'iceServers': [
            {
              'urls': [
                'stun:stun.l.google.com:19302',
                'stun:stun.cloudflare.com:3478'
              ]
            },
            {
              'urls': [
                'turn:turn.cloudflare.com:3478?transport=udp',
                'turns:turn.cloudflare.com:5349?transport=tcp'
              ],
              'username': 'mock_turn_user_9921',
              'credential': 'mock_turn_credential_secret'
            }
          ],
          'isTurnOnlyMode': false
        }
      };

      final mockClient = MockClient((request) async {
        expect(request.url.path, '/api/v1/webrtc/config');
        return http.Response(jsonEncode(mockResponse), 200);
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final config = await service.fetchWebRtcConfig();

      expect(config.success, isTrue);
      expect(config.isTurnOnlyMode, isFalse);
      expect(config.iceServers.length, 2);

      // STUN server
      expect(config.iceServers[0].urls.length, 2);
      expect(config.iceServers[0].urls.first, 'stun:stun.l.google.com:19302');
      expect(config.iceServers[0].username, isNull);

      // TURN server
      expect(config.iceServers[1].urls.length, 2);
      expect(config.iceServers[1].username, 'mock_turn_user_9921');
      expect(config.iceServers[1].credential, 'mock_turn_credential_secret');
    });

    test('fetchWebRtcConfig passes turnOnly query param when turnOnly is true', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.queryParameters['turnOnly'], 'true');
        return http.Response(jsonEncode({'success': true, 'data': {'iceServers': [], 'isTurnOnlyMode': true}}), 200);
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final config = await service.fetchWebRtcConfig(turnOnly: true);
      expect(config.isTurnOnlyMode, isTrue);
    });
  });
}
