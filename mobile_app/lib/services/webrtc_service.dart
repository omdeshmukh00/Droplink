import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import '../core/network/api_service.dart';
import '../core/utils/file_utils.dart';
import '../models/file_item_model.dart';
import '../models/history_record_model.dart';
import '../models/transfer_state.dart';
import 'local_storage_service.dart';

class WebRtcTransferProgressInfo {
  final String fileName;
  final int bytesTransferred;
  final int totalBytes;
  final double progress;
  final String speedFormatted;
  final String etaFormatted;

  WebRtcTransferProgressInfo({
    required this.fileName,
    required this.bytesTransferred,
    required this.totalBytes,
    required this.progress,
    required this.speedFormatted,
    required this.etaFormatted,
  });
}

class WebRtcService {
  static const int chunkSize = 16384; // 16 KB chunks (matches web frontend)
  static const int _highWaterMarkBytes = 1024 * 1024; // 1 MB
  static const int _lowWaterMarkBytes = 256 * 1024; // 256 KB

  static const Duration _iceConfigCacheTtl = Duration(minutes: 5);
  static Map<String, dynamic>? _cachedNormalRtcConfig;
  static DateTime? _cachedNormalFetchedAt;
  static Map<String, dynamic>? _cachedTurnOnlyRtcConfig;
  static DateTime? _cachedTurnOnlyFetchedAt;

  final ApiService _apiService;
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _dataChannel;
  final List<RTCIceCandidate> _iceCandidateQueue = [];
  final List<Map<String, dynamic>> _preInitCandidateMaps = [];
  bool _hasRemoteDescription = false;

  @visibleForTesting
  int get queuedCandidateCount =>
      _preInitCandidateMaps.length + _iceCandidateQueue.length;

  // Incoming receive state
  IOSink? _incomingSink;
  String? _incomingTempPath;
  String? _incomingFileName;
  String? _incomingSenderName;
  int _incomingExpectedSize = 0;
  int _incomingReceivedBytes = 0;
  DateTime? _incomingStartTime;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);

  final bool isBulk;
  final String? bulkCode;
  final String? defaultParticipantName;

  void Function(WebRtcTransferProgressInfo info)? onReceiveProgress;
  void Function(HistoryRecordModel record)? onFileReceived;
  void Function(String error)? onTransferError;

  final ValueNotifier<TransferConnectionState> connectionStateNotifier =
      ValueNotifier<TransferConnectionState>(TransferConnectionState.idle);

  WebRtcService({
    ApiService? apiService,
    this.isBulk = false,
    this.bulkCode,
    this.defaultParticipantName,
  }) : _apiService = apiService ?? ApiService();

  RTCPeerConnection? get peerConnection => _peerConnection;
  RTCDataChannel? get dataChannel => _dataChannel;

  Future<Map<String, dynamic>> buildRtcConfiguration({bool turnOnly = false}) async {
    final now = DateTime.now();
    if (turnOnly &&
        _cachedTurnOnlyRtcConfig != null &&
        _cachedTurnOnlyFetchedAt != null &&
        now.difference(_cachedTurnOnlyFetchedAt!) < _iceConfigCacheTtl) {
      return _cachedTurnOnlyRtcConfig!;
    }
    if (!turnOnly &&
        _cachedNormalRtcConfig != null &&
        _cachedNormalFetchedAt != null &&
        now.difference(_cachedNormalFetchedAt!) < _iceConfigCacheTtl) {
      return _cachedNormalRtcConfig!;
    }

    try {
      final config = await _apiService.fetchWebRtcConfig(turnOnly: turnOnly);
      if (config.iceServers.isNotEmpty) {
        final mapped = {
          'iceServers': config.iceServers.map((s) => s.toMap()).toList(),
          'sdpSemantics': 'unified-plan',
          'iceTransportPolicy': config.isTurnOnlyMode ? 'relay' : 'all',
        };
        if (turnOnly) {
          _cachedTurnOnlyRtcConfig = mapped;
          _cachedTurnOnlyFetchedAt = now;
        } else {
          _cachedNormalRtcConfig = mapped;
          _cachedNormalFetchedAt = now;
        }
        return mapped;
      }
    } catch (e) {
      debugPrint('⚠️ [WebRTC] Failed to fetch server ICE config, using STUN fallback: $e');
    }

    return {
      'iceServers': [
        {
          'urls': [
            'stun:stun.l.google.com:19302',
            'stun:stun1.l.google.com:19302',
          ],
        },
      ],
      'sdpSemantics': 'unified-plan',
    };
  }

  Future<RTCPeerConnection> initializePeerConnection({
    bool turnOnly = false,
    void Function(RTCIceCandidate candidate)? onIceCandidate,
    void Function(RTCDataChannel channel)? onDataChannel,
    void Function(RTCPeerConnectionState state)? onConnectionStateChange,
  }) async {
    connectionStateNotifier.value = TransferConnectionState.connecting;
    _hasRemoteDescription = false;
    _iceCandidateQueue.clear();

    final rtcConfig = await buildRtcConfiguration(turnOnly: turnOnly);
    _peerConnection = await createPeerConnection(rtcConfig);

    // Promote any ICE candidates received while buildRtcConfiguration/createPeerConnection ran.
    if (_preInitCandidateMaps.isNotEmpty) {
      final earlyMaps = List<Map<String, dynamic>>.from(_preInitCandidateMaps);
      _preInitCandidateMaps.clear();
      for (final m in earlyMaps) {
        final cand = _candidateFromMap(m);
        if (cand != null) {
          _iceCandidateQueue.add(cand);
        }
      }
    }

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

  Future<Map<String, dynamic>> createOfferMap() async {
    if (_peerConnection == null) {
      throw StateError('PeerConnection not initialized.');
    }
    final offer = await _peerConnection!.createOffer();
    await _peerConnection!.setLocalDescription(offer);
    return {'sdp': offer.sdp, 'type': offer.type};
  }

  Future<Map<String, dynamic>> createAnswerMap() async {
    if (_peerConnection == null) {
      throw StateError('PeerConnection not initialized.');
    }
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    return {'sdp': answer.sdp, 'type': answer.type};
  }

  RTCIceCandidate? _candidateFromMap(Map<String, dynamic> candMap) {
    final candidateStr = candMap['candidate']?.toString() ?? '';
    if (candidateStr.isEmpty) return null;
    final sdpMid = candMap['sdpMid']?.toString();
    final sdpMLineIndex = (candMap['sdpMLineIndex'] as num?)?.toInt();
    return RTCIceCandidate(candidateStr, sdpMid, sdpMLineIndex);
  }

  Future<void> setRemoteDescriptionMap(Map<String, dynamic> descMap) async {
    if (_peerConnection == null) {
      throw StateError('PeerConnection not initialized.');
    }
    final sdp = descMap['sdp']?.toString() ?? '';
    final type = descMap['type']?.toString() ?? '';
    await _peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, type));
    _hasRemoteDescription = true;
    await _flushIceCandidateQueue();
  }

  Future<void> addIceCandidateMap(Map<String, dynamic> candMap) async {
    final candidateStr = candMap['candidate']?.toString() ?? '';
    if (candidateStr.isEmpty) return;

    if (_peerConnection == null) {
      _preInitCandidateMaps.add(Map<String, dynamic>.from(candMap));
      return;
    }

    final candidate = _candidateFromMap(candMap);
    if (candidate == null) return;

    if (_hasRemoteDescription) {
      try {
        await _peerConnection!.addCandidate(candidate);
      } catch (e) {
        debugPrint('⚠️ [WebRTC] Failed to add ICE candidate: $e');
      }
    } else {
      _iceCandidateQueue.add(candidate);
    }
  }

  Future<void> _flushIceCandidateQueue() async {
    if (_peerConnection == null) return;
    if (_preInitCandidateMaps.isNotEmpty) {
      final earlyMaps = List<Map<String, dynamic>>.from(_preInitCandidateMaps);
      _preInitCandidateMaps.clear();
      for (final m in earlyMaps) {
        final cand = _candidateFromMap(m);
        if (cand != null) {
          _iceCandidateQueue.add(cand);
        }
      }
    }
    final pending = List<RTCIceCandidate>.from(_iceCandidateQueue);
    _iceCandidateQueue.clear();
    for (final c in pending) {
      try {
        await _peerConnection!.addCandidate(c);
      } catch (e) {
        debugPrint('⚠️ [WebRTC] Failed to add queued ICE candidate: $e');
      }
    }
  }

  Future<RTCDataChannel> createDataChannel({
    String label = 'fileTransfer',
    RTCDataChannelInit? initConfig,
  }) async {
    if (_peerConnection == null) {
      throw StateError('PeerConnection must be initialized before creating DataChannel.');
    }

    final config = initConfig ??
        (RTCDataChannelInit()
          ..ordered = true);

    _dataChannel = await _peerConnection!.createDataChannel(label, config);
    _setupDataChannelListeners(_dataChannel!);
    return _dataChannel!;
  }

  void _setupDataChannelListeners(RTCDataChannel channel) {
    channel.bufferedAmountLowThreshold = _lowWaterMarkBytes;

    channel.onDataChannelState = (state) {
      debugPrint('📦 [WebRTC DataChannel] State: $state');
    };

    channel.onMessage = (message) {
      _handleIncomingMessage(message);
    };
  }

  Future<void> _handleIncomingMessage(RTCDataChannelMessage message) async {
    try {
      if (!message.isBinary) {
        final parsed = jsonDecode(message.text) as Map<String, dynamic>;
        final type = parsed['type']?.toString();

        if (type == 'header') {
          await _closeIncomingSinkOnly();
          final rawName = parsed['fileName']?.toString() ?? 'received_file';
          final cleanName = FileUtils.sanitizeFilename(rawName);
          final size = (parsed['size'] as num?)?.toInt() ?? 0;

          final tempDir = await getTemporaryDirectory();
          final tempPath =
              '${tempDir.path}/dl_recv_${DateTime.now().millisecondsSinceEpoch}_$cleanName';
          final tempFile = File(tempPath);

          _incomingTempPath = tempPath;
          _incomingFileName = cleanName;
          _incomingSenderName = parsed['studentName']?.toString() ??
              parsed['displayName']?.toString() ??
              parsed['userName']?.toString() ??
              defaultParticipantName;
          _incomingExpectedSize = size;
          _incomingReceivedBytes = 0;
          _incomingStartTime = DateTime.now();
          _incomingSink = tempFile.openWrite();
          connectionStateNotifier.value = TransferConnectionState.transferring;

          onReceiveProgress?.call(
            WebRtcTransferProgressInfo(
              fileName: cleanName,
              bytesTransferred: 0,
              totalBytes: size,
              progress: 0.0,
              speedFormatted: '0 B/s',
              etaFormatted: '--',
            ),
          );
        } else if (type == 'eof') {
          final sink = _incomingSink;
          final tempPath = _incomingTempPath;
          final fileName = _incomingFileName ?? 'received_file';
          final total = _incomingReceivedBytes;
          _incomingSink = null;
          _incomingTempPath = null;

          if (sink != null) {
            await sink.flush();
            await sink.close();
          }

          if (tempPath != null && await File(tempPath).exists()) {
            final record = await LocalStorageService.saveReceivedFileFromPath(
              fileName: fileName,
              sourcePath: tempPath,
              fileSize: total,
              isBulk: isBulk,
              bulkCode: bulkCode,
              participantName: _incomingSenderName,
            );
            connectionStateNotifier.value = TransferConnectionState.completed;
            onReceiveProgress?.call(
              WebRtcTransferProgressInfo(
                fileName: fileName,
                bytesTransferred: total,
                totalBytes: total > 0 ? total : _incomingExpectedSize,
                progress: 1.0,
                speedFormatted: '',
                etaFormatted: '0s',
              ),
            );
            onFileReceived?.call(record);
          }
        }
      } else {
        final sink = _incomingSink;
        if (sink == null) return;
        final bytes = message.binary;
        sink.add(bytes);
        _incomingReceivedBytes += bytes.length;

        final now = DateTime.now();
        if (now.difference(_lastProgressEmit).inMilliseconds >= 100 ||
            (_incomingExpectedSize > 0 && _incomingReceivedBytes >= _incomingExpectedSize)) {
          _lastProgressEmit = now;
          final elapsedMs = now
              .difference(_incomingStartTime ?? now)
              .inMilliseconds
              .clamp(1, 1 << 30);
          final speedBytesPerSec = (_incomingReceivedBytes * 1000 / elapsedMs).round();
          final remaining = (_incomingExpectedSize - _incomingReceivedBytes).clamp(0, 1 << 30);
          final etaSecs = speedBytesPerSec > 0 ? (remaining / speedBytesPerSec).ceil() : 0;
          final progress = _incomingExpectedSize > 0
              ? (_incomingReceivedBytes / _incomingExpectedSize).clamp(0.0, 1.0)
              : 0.0;

          onReceiveProgress?.call(
            WebRtcTransferProgressInfo(
              fileName: _incomingFileName ?? 'Receiving...',
              bytesTransferred: _incomingReceivedBytes,
              totalBytes: _incomingExpectedSize,
              progress: progress,
              speedFormatted: _formatSpeed(speedBytesPerSec),
              etaFormatted: _formatEta(etaSecs),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('❌ [WebRTC Receive] Error handling message: $e');
      onTransferError?.call(e.toString());
    }
  }

  /// Streams local files over the active DataChannel using the DropLink 16 KB chunk protocol.
  Future<void> sendFiles(
    List<FileItemModel> files, {
    void Function(WebRtcTransferProgressInfo info, int fileIndex, int totalFiles)? onProgress,
    Map<String, dynamic>? extraHeaderFields,
  }) async {
    final channel = _dataChannel;
    if (channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('WebRTC DataChannel is not open');
    }

    connectionStateNotifier.value = TransferConnectionState.transferring;

    for (var i = 0; i < files.length; i++) {
      final item = files[i];
      if (item.path == null) continue;
      final file = File(item.path!);
      if (!await file.exists()) continue;

      final totalSize = await file.length();
      final fileId = 'file_${i}_${DateTime.now().millisecondsSinceEpoch}';
      final mimeType = _guessMimeType(item.extension);

      await channel.send(
        RTCDataChannelMessage(
          jsonEncode({
            'type': 'header',
            'fileId': fileId,
            'fileName': item.name,
            'mimeType': mimeType,
            'size': totalSize,
            ...?extraHeaderFields,
          }),
        ),
      );

      final raf = await file.open();
      final startTime = DateTime.now();
      var sentBytes = 0;
      var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

      try {
        while (sentBytes < totalSize) {
          final buffered = await _readBufferedAmount(channel);
          if (buffered > _highWaterMarkBytes) {
            await Future.delayed(const Duration(milliseconds: 12));
            continue;
          }

          final remaining = totalSize - sentBytes;
          final toRead = remaining < chunkSize ? remaining : chunkSize;
          final chunk = await raf.read(toRead);
          if (chunk.isEmpty) break;

          await channel.send(RTCDataChannelMessage.fromBinary(chunk));
          sentBytes += chunk.length;

          final now = DateTime.now();
          if (onProgress != null &&
              (now.difference(lastEmit).inMilliseconds >= 100 || sentBytes >= totalSize)) {
            lastEmit = now;
            final elapsedMs = now.difference(startTime).inMilliseconds.clamp(1, 1 << 30);
            final speedBytes = (sentBytes * 1000 / elapsedMs).round();
            final rem = (totalSize - sentBytes).clamp(0, 1 << 30);
            final etaSecs = speedBytes > 0 ? (rem / speedBytes).ceil() : 0;

            onProgress(
              WebRtcTransferProgressInfo(
                fileName: item.name,
                bytesTransferred: sentBytes,
                totalBytes: totalSize,
                progress: totalSize > 0 ? (sentBytes / totalSize).clamp(0.0, 1.0) : 1.0,
                speedFormatted: _formatSpeed(speedBytes),
                etaFormatted: _formatEta(etaSecs),
              ),
              i,
              files.length,
            );
          }
        }
      } finally {
        await raf.close();
      }

      await channel.send(
        RTCDataChannelMessage(
          jsonEncode({
            'type': 'eof',
            'fileId': fileId,
          }),
        ),
      );

      // Save sent record locally
      await LocalStorageService.addHistoryRecord(
        HistoryRecordModel(
          id: 'sent_${DateTime.now().millisecondsSinceEpoch}_${item.name.hashCode.abs()}',
          fileName: item.name,
          filePath: item.path ?? '',
          fileSize: totalSize,
          timestamp: DateTime.now(),
          isSent: true,
        ),
      );
    }

    connectionStateNotifier.value = TransferConnectionState.completed;
  }

  Future<int> _readBufferedAmount(RTCDataChannel channel) async {
    try {
      return await channel.getBufferedAmount();
    } catch (_) {
      return channel.bufferedAmount ?? 0;
    }
  }

  String _guessMimeType(String? ext) {
    switch ((ext ?? '').toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'mp4':
        return 'video/mp4';
      case 'mp3':
        return 'audio/mpeg';
      case 'pdf':
        return 'application/pdf';
      case 'apk':
        return 'application/vnd.android.package-archive';
      default:
        return 'application/octet-stream';
    }
  }

  String _formatSpeed(int bytesPerSec) {
    if (bytesPerSec <= 0) return '0 B/s';
    if (bytesPerSec < 1024) return '$bytesPerSec B/s';
    if (bytesPerSec < 1024 * 1024) {
      return '${(bytesPerSec / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  String _formatEta(int seconds) {
    if (seconds <= 0) return '0s';
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return mins > 0 ? '${mins}m ${secs}s' : '${secs}s';
  }

  Future<void> _closeIncomingSinkOnly() async {
    try {
      await _incomingSink?.close();
    } catch (_) {}
    _incomingSink = null;
  }

  Future<void> dispose() async {
    await _closeIncomingSinkOnly();
    await _dataChannel?.close();
    _dataChannel = null;
    await _peerConnection?.close();
    _peerConnection = null;
    _hasRemoteDescription = false;
    _preInitCandidateMaps.clear();
    _iceCandidateQueue.clear();
    connectionStateNotifier.value = TransferConnectionState.idle;
  }
}
