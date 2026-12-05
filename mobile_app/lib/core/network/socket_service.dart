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

  socket_io.Socket get socket {
    if (_socket == null) {
      initSocket();
    }
    return _socket!;
  }

  void initSocket() {
    if (_socket != null && _socket!.connected) return;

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

  // --- Transfer Rooms ---
  void joinTransferRoom(String roomKey) {
    socket.emit('join-transfer-room', {'roomKey': roomKey});
  }

  void leaveTransferRoom(String roomKey) {
    socket.emit('leave-transfer-room', {'roomKey': roomKey});
  }

  void verifyShareId(String shareId, void Function(Map<String, dynamic>) callback) {
    socket.emitWithAck('verify-share-id', {'shareId': shareId}, ack: (data) {
      if (data is Map) {
        callback(Map<String, dynamic>.from(data));
      } else {
        callback({'valid': false, 'message': 'Invalid response'});
      }
    });
  }

  // --- WebRTC Signaling ---
  void sendOffer({
    required String roomKey,
    required dynamic offer,
    String? targetSocketId,
    String? receiverName,
  }) {
    final payload = <String, dynamic>{
      'roomKey': roomKey,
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
    final payload = <String, dynamic>{
      'roomKey': roomKey,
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
    final payload = <String, dynamic>{
      'roomKey': roomKey,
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
    socket.emit('bulk-end-session', {'sessionId': sessionId});
  }

  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    isConnectedNotifier.value = false;
  }
}
