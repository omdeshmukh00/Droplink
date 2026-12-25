import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/config/api_config.dart';
import 'package:mobile_app/core/network/api_service.dart';
import 'package:mobile_app/services/webrtc_service.dart';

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

    test('ApiConfig normalizes URLs, hyphenated codes, and builds direct share link', () {
      expect(
        ApiConfig.normalizeShareId('https://droplink-indol.vercel.app/receive?code=qel-unp-wuh'),
        'QELUNPWUH',
      );
      expect(ApiConfig.normalizeShareId('QEL-UNP-WUH'), 'QELUNPWUH');
      expect(ApiConfig.formatShareIdForDisplay('QELUNPWUH'), 'QEL UNP WUH');
      expect(
        ApiConfig.buildDirectShareUrl('QEL-UNP-WUH'),
        'https://droplink-indol.vercel.app/receive?code=QELUNPWUH',
      );
    });

    test('initiateP2PTransfer parses backend 9-digit Share ID and shareUrl', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/transfers/initiate-p2p');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['receiverLimitEnabled'], isTrue);
        expect(body['receiverLimit'], 2);

        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'token': 'tok_abc123',
              'shareId': 'QEL-UNP-WUH',
            },
          }),
          201,
        );
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final session = await service.initiateP2PTransfer(
        originalName: 'demo.png',
        size: 1024,
        mimeType: 'image/png',
        senderName: 'Pixel',
        receiverLimitEnabled: true,
        receiverLimit: 2,
        maxDownloads: 2,
      );

      expect(session.shareId, 'QELUNPWUH');
      expect(session.formattedShareId, 'QEL UNP WUH');
      expect(session.shareUrl, 'https://droplink-indol.vercel.app/receive?code=QELUNPWUH');
      expect(session.token, 'tok_abc123');
    });

    test('verifyShareId returns valid mode for active share and invalid for 404', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/QELUNPWUH')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'valid': true, 'mode': 'p2p'},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'success': false, 'message': 'ShareID is Invalid'}),
          404,
        );
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');

      final validRes = await service.verifyShareId('https://droplink-indol.vercel.app/receive?code=QELUNPWUH');
      expect(validRes.valid, isTrue);
      expect(validRes.mode, 'p2p');

      final invalidRes = await service.verifyShareId('BADCODE12');
      expect(invalidRes.valid, isFalse);
      expect(invalidRes.message, 'ShareID is Invalid');
    });

    test('ApiConfig normalizes bulk codes with spaces and builds bulk URL', () {
      expect(ApiConfig.normalizeShareId('134 495 949'), '134495949');
      expect(
        ApiConfig.normalizeShareId('https://droplink-indol.vercel.app/bulk?code=134495949'),
        '134495949',
      );
      expect(
        ApiConfig.buildBulkShareUrl('134 495 949'),
        'https://droplink-indol.vercel.app/bulk?code=134495949',
      );
    });

    test('createBulkSession, verifyBulkCode, and joinBulkSession parse backend responses', () async {
      final mockClient = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/v1/bulk/sessions') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'sessionId': 'sess_123',
                'bulkCode': '134495949',
              },
            }),
            201,
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/v1/bulk/sessions/134495949') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'sessionId': 'sess_123',
                'bulkCode': '134495949',
                'status': 'ACTIVE',
                'participantCount': 2,
              },
            }),
            200,
          );
        }
        if (request.method == 'POST' && request.url.path == '/api/v1/bulk/sessions/134495949/join') {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'sessionId': 'sess_123',
                'bulkCode': '134495949',
                'participantId': 'part_99',
                'displayName': 'Alex',
              },
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'success': false}), 404);
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');

      final created = await service.createBulkSession(hostSocketId: 'sock_1');
      expect(created.sessionId, 'sess_123');
      expect(created.bulkCode, '134495949');
      expect(created.formattedBulkCode, '134 495 949');
      expect(created.shareUrl, 'https://droplink-indol.vercel.app/bulk?code=134495949');

      final verified = await service.verifyBulkCode('134 495 949');
      expect(verified.valid, isTrue);
      expect(verified.participantCount, 2);

      final joined = await service.joinBulkSession(
        codeOrSessionId: '134 495 949',
        displayName: 'Alex',
      );
      expect(joined.participantId, 'part_99');
      expect(joined.displayName, 'Alex');
    });

    test('sendAiChatMessage posts prompt and parses reply from /api/v1/ai/chat', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/ai/chat');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['message'], 'How do I share?');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'reply': 'Tap Send, pick files, and share the 9-digit Share ID or QR code.',
              'model': 'gemini-3.5-flash-lite',
            },
          }),
          200,
        );
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final reply = await service.sendAiChatMessage(
        message: 'How do I share?',
        screen: 'Home',
      );
      expect(reply, contains('9-digit Share ID'));
    });

    test('fetchSystemStatus parses aiEnabled and maintenance mode toggles', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/system/status');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'aiEnabled': false,
              'maintenance': {
                'all': false,
                'send': true,
                'receive': false,
                'bulk': true,
                'message': 'Scheduled upgrade in progress.',
              },
            },
          }),
          200,
        );
      });

      final service = ApiService(client: mockClient, baseUrl: 'http://mock-backend');
      final status = await service.fetchSystemStatus();
      expect(status.aiEnabled, isFalse);
      expect(status.maintenanceAll, isFalse);
      expect(status.maintenanceSend, isTrue);
      expect(status.maintenanceReceive, isFalse);
      expect(status.maintenanceBulk, isTrue);
      expect(status.maintenanceMessage, 'Scheduled upgrade in progress.');
    });

    test('WebRtcService queues ICE candidates received before PeerConnection initialization', () async {
      final rtc = WebRtcService();
      expect(rtc.queuedCandidateCount, 0);

      // Empty end-of-candidates entry should be safely ignored
      await rtc.addIceCandidateMap({'candidate': '', 'sdpMid': '0', 'sdpMLineIndex': 0});
      expect(rtc.queuedCandidateCount, 0);

      // Valid candidate arriving before PeerConnection exists should be buffered (not dropped)
      await rtc.addIceCandidateMap({
        'candidate': 'candidate:1 1 UDP 2122252543 192.168.1.10 54321 typ host',
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      });
      expect(rtc.queuedCandidateCount, 1);

      await rtc.dispose();
      expect(rtc.queuedCandidateCount, 0);
    });
  });
}
