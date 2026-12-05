import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../core/network/api_service.dart';
import '../models/transfer_state.dart';

class WebRtcService {
  final ApiService _apiService;
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _dataChannel;

  final ValueNotifier<TransferConnectionState> connectionStateNotifier =
      ValueNotifier<TransferConnectionState>(TransferConnectionState.idle);

  WebRtcService({ApiService? apiService})
      : _apiService = apiService ?? ApiService();

  RTCPeerConnection? get peerConnection => _peerConnection;
  RTCDataChannel? get dataChannel => _dataChannel;

  /// Fetches short-lived ICE servers from backend without hardcoding any TURN secrets.
  Future<Map<String, dynamic>> buildRtcConfiguration({bool turnOnly = false}) async {
    final config = await _apiService.fetchWebRtcConfig(turnOnly: turnOnly);

    final iceServersList = <Map<String, dynamic>>[];
    for (final server in config.iceServers) {
      iceServersList.add(server.toMap());
    }

    return {
      'iceServers': iceServersList,
      'sdpSemantics': 'unified-plan',
      'iceTransportPolicy': config.isTurnOnlyMode ? 'relay' : 'all',
    };
  }

  /// Initializes RTCPeerConnection with dynamic backend configuration
  Future<RTCPeerConnection> initializePeerConnection({
    bool turnOnly = false,
    void Function(RTCIceCandidate candidate)? onIceCandidate,
    void Function(RTCDataChannel channel)? onDataChannel,
    void Function(RTCPeerConnectionState state)? onConnectionStateChange,
  }) async {
    connectionStateNotifier.value = TransferConnectionState.connecting;

    final rtcConfig = await buildRtcConfiguration(turnOnly: turnOnly);
    _peerConnection = await createPeerConnection(rtcConfig);

    _peerConnection!.onIceCandidate = (candidate) {
      if (onIceCandidate != null) onIceCandidate(candidate);
    };

    _peerConnection!.onDataChannel = (channel) {
      _dataChannel = channel;
      _setupDataChannelListeners(channel);
      if (onDataChannel != null) onDataChannel(channel);
    };

    _peerConnection!.onConnectionState = (state) {
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          connectionStateNotifier.value = TransferConnectionState.connected;
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
          connectionStateNotifier.value = TransferConnectionState.connecting;
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          connectionStateNotifier.value = TransferConnectionState.failed;
          break;
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          connectionStateNotifier.value = TransferConnectionState.idle;
          break;
        default:
          break;
      }
      if (onConnectionStateChange != null) onConnectionStateChange(state);
    };

    return _peerConnection!;
  }

  /// Creates WebRTC DataChannel for file transfer (e.g., from Sender side)
  Future<RTCDataChannel> createDataChannel({
    String label = 'droplink-transfer',
    RTCDataChannelInit? initConfig,
  }) async {
    if (_peerConnection == null) {
      throw StateError('PeerConnection must be initialized before creating DataChannel.');
    }

    final config = initConfig ??
        (RTCDataChannelInit()
          ..ordered = true
          ..maxRetransmits = 30);

    _dataChannel = await _peerConnection!.createDataChannel(label, config);
    _setupDataChannelListeners(_dataChannel!);
    return _dataChannel!;
  }

  void _setupDataChannelListeners(RTCDataChannel channel) {
    channel.onDataChannelState = (state) {
      debugPrint('📦 [WebRTC DataChannel] State: $state');
    };

    channel.onMessage = (message) {
      // Prepared for chunked binary transfer in next phase
    };
  }

  Future<void> dispose() async {
    await _dataChannel?.close();
    _dataChannel = null;
    await _peerConnection?.close();
    _peerConnection = null;
    connectionStateNotifier.value = TransferConnectionState.idle;
  }
}
