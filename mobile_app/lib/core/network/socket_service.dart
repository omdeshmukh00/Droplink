import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import '../config/api_config.dart';

class SocketService {
  static SocketService? _instance;
  socket_io.Socket? _socket;
  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);

  SocketService._();

  static SocketService get instance {
    _instance ??= SocketService._();
    return _instance!;
  }

  socket_io.Socket? get activeSocket => _socket;

  socket_io.Socket get socket {
    if (_socket == null) {
      initSocket();
    }
    return _socket!;
  }

  void initSocket() {
    if (_socket != null) {
      if (!_socket!.connected) {
        _socket!.connect();
      }
      return;
    }

    final url = '${ApiConfig.apiBaseUrl}/socket';
    _socket = socket_io.io(
      url,
      socket_io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(10)
          .setReconnectionDelay(1000)
          .build(),
    );

    _socket!.onConnect((_) {
      debugPrint('⚡ [Socket.IO] Connected to $url');
      isConnectedNotifier.value = true;
    });

    _socket!.onDisconnect((reason) {
      debugPrint('🔌 [Socket.IO] Disconnected: $reason');
      isConnectedNotifier.value = false;
    });

    _socket!.onConnectError((err) {
      debugPrint('⚠️ [Socket.IO] Connect Error: $err');
      isConnectedNotifier.value = false;
    });

    _socket!.onError((err) {
      debugPrint('❌ [Socket.IO] Error: $err');
    });
  }

  Future<bool> ensureConnected({Duration timeout = const Duration(seconds: 8)}) async {
    initSocket();
    if (_socket?.connected == true) return true;

    final completer = Completer<bool>();
    late void Function(dynamic) onConnect;
    late void Function(dynamic) onError;
    Timer? timer;

    void cleanup() {
      timer?.cancel();
      _socket?.off('connect', onConnect);
      _socket?.off('connect_error', onError);
    }

    onConnect = (_) {
      cleanup();
      if (!completer.isCompleted) completer.complete(true);
    };
    onError = (_) {
      // Keep waiting until timeout in case reconnection succeeds, unless timeout fires
    };

    _socket!.on('connect', onConnect);
    _socket!.on('connect_error', onError);
    timer = Timer(timeout, () {
      cleanup();
      if (!completer.isCompleted) completer.complete(_socket?.connected == true);
    });

    return completer.future;
  }

  // --- Transfer Rooms ---
  void joinTransferRoom(String roomKey) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    socket.emit('join-transfer-room', {'roomKey': normalizedKey});
  }

  void leaveTransferRoom(String roomKey) {
    final socket = _socket;
    if (socket == null) return;
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    socket.emit('leave-transfer-room', {'roomKey': normalizedKey});
  }

  Future<Map<String, dynamic>> verifyShareIdAsync(String shareId) async {
    final connected = await ensureConnected(timeout: const Duration(seconds: 6));
    if (!connected) {
      return {'valid': false, 'message': 'Unable to reach signaling server'};
    }

    final completer = Completer<Map<String, dynamic>>();
    final timer = Timer(const Duration(seconds: 10), () {
      if (!completer.isCompleted) {
        completer.complete({'valid': false, 'message': 'ShareID is Invalid'});
      }
    });

    socket.emitWithAck('verify-share-id', {'shareId': shareId}, ack: (data) {
      timer.cancel();
      if (!completer.isCompleted) {
        if (data is Map) {
          completer.complete(Map<String, dynamic>.from(data));
        } else {
          completer.complete({'valid': false, 'message': 'Invalid response'});
        }
      }
    });

    return completer.future;
  }

  void verifyShareId(String shareId, void Function(Map<String, dynamic>) callback) {
    verifyShareIdAsync(shareId).then(callback);
  }

  // --- Pairing Verification ---
  void sendPairingRequired({
    required String roomKey,
    required String verificationCode,
    required String receiverName,
    String? targetSocketId,
  }) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    final payload = <String, dynamic>{
      'roomKey': normalizedKey,
      'verificationCode': verificationCode,
      'receiverName': receiverName,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('pairing-required', payload);
  }

  void sendPairingVerified({
    required String roomKey,
    String? targetSocketId,
  }) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    final payload = <String, dynamic>{
      'roomKey': normalizedKey,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('pairing-verified', payload);
  }

  // --- WebRTC Signaling ---
  void sendOffer({
    required String roomKey,
    required dynamic offer,
    String? targetSocketId,
    String? receiverName,
  }) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    final payload = <String, dynamic>{
      'roomKey': normalizedKey,
      'offer': offer,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    if (receiverName != null) payload['receiverName'] = receiverName;
    socket.emit('webrtc-offer', payload);
  }

  void sendAnswer({
    required String roomKey,
    required dynamic answer,
    String? targetSocketId,
  }) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    final payload = <String, dynamic>{
      'roomKey': normalizedKey,
      'answer': answer,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('webrtc-answer', payload);
  }

  void sendIceCandidate({
    required String roomKey,
    required dynamic candidate,
    String? targetSocketId,
  }) {
    final normalizedKey = roomKey.startsWith('transfer:') ? roomKey : 'transfer:$roomKey';
    final payload = <String, dynamic>{
      'roomKey': normalizedKey,
      'candidate': candidate,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('webrtc-ice-candidate', payload);
  }

  // --- Bulk Transfer Signaling ---
  void registerBulkHost(String sessionId) {
    socket.emit('bulk-host-register', {'sessionId': sessionId});
  }

  void sendBulkHostHeartbeat(String sessionId) {
    socket.emit('bulk-host-heartbeat', {'sessionId': sessionId});
  }

  void joinBulkSession({
    required String sessionId,
    required String displayName,
    required String participantId,
  }) {
    socket.emit('bulk-student-join', {
      'sessionId': sessionId,
      'displayName': displayName,
      'participantId': participantId,
    });
  }

  void endBulkSession(String sessionId) {
    final socket = _socket;
    if (socket == null) return;
    socket.emit('bulk-end-session', {'sessionId': sessionId});
  }

  void leaveBulkSession({
    required String sessionId,
    String? participantId,
  }) {
    final socket = _socket;
    if (socket == null) return;
    socket.emit('bulk-student-leave', {
      'sessionId': sessionId,
      if (participantId != null && participantId.isNotEmpty) 'participantId': participantId,
    });
  }

  void sendBulkOffer({
    required String sessionId,
    required dynamic offer,
    required String studentName,
    String? participantId,
    String? targetSocketId,
  }) {
    final payload = <String, dynamic>{
      'sessionId': sessionId,
      'offer': offer,
      'studentName': studentName,
    };
    if (participantId != null) payload['participantId'] = participantId;
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('bulk-webrtc-offer', payload);
  }

  void sendBulkAnswer({
    required String sessionId,
    required String targetSocketId,
    required dynamic answer,
  }) {
    socket.emit('bulk-webrtc-answer', {
      'sessionId': sessionId,
      'targetSocketId': targetSocketId,
      'answer': answer,
    });
  }

  void sendBulkIceCandidate({
    required String sessionId,
    required dynamic candidate,
    String? targetSocketId,
  }) {
    final payload = <String, dynamic>{
      'sessionId': sessionId,
      'candidate': candidate,
    };
    if (targetSocketId != null) payload['targetSocketId'] = targetSocketId;
    socket.emit('bulk-webrtc-ice-candidate', payload);
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    isConnectedNotifier.value = false;
  }
}
