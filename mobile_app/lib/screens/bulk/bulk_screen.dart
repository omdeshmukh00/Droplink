import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/config/api_config.dart';
import '../../core/network/api_service.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_utils.dart';
import '../../core/utils/file_utils.dart';
import '../../models/file_item_model.dart';
import '../../models/history_record_model.dart';
import '../../services/device_files_service.dart';
import '../../services/file_picker_service.dart';
import '../../services/local_storage_service.dart';
import '../../services/webrtc_service.dart';
import '../../widgets/file_card.dart';
import '../../widgets/file_category_sheet.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/transfer_progress_card.dart';

enum BulkMode {
  host,
  participant,
}

class _BulkParticipantInfo {
  final String participantId;
  final String displayName;
  final String socketId;

  _BulkParticipantInfo({
    required this.participantId,
    required this.displayName,
    required this.socketId,
  });
}

class BulkScreen extends StatefulWidget {
  final ValueNotifier<String?>? incomingBulkCodeNotifier;
  final VoidCallback? onNavigateHome;
  final ApiService? apiService;
  final bool isMaintenanceBlocked;
  final String? maintenanceMessage;

  const BulkScreen({
    super.key,
    this.incomingBulkCodeNotifier,
    this.onNavigateHome,
    this.apiService,
    this.isMaintenanceBlocked = false,
    this.maintenanceMessage,
  });

  @override
  State<BulkScreen> createState() => _BulkScreenState();
}

class _BulkScreenState extends State<BulkScreen> {
  late final ApiService _apiService = widget.apiService ?? ApiService();
  BulkMode _mode = BulkMode.host;

  // Host state
  BulkSessionResult? _hostSession;
  bool _isCreatingSession = false;
  Timer? _heartbeatTimer;
  bool _showUsersList = false;
  final List<_BulkParticipantInfo> _connectedParticipants = [];
  final List<HistoryRecordModel> _receivedFiles = [];
  final Map<String, WebRtcService> _hostPeers = {};
  final Map<String, List<Map<String, dynamic>>> _pendingHostIceCandidates = {};
  double _hostReceiveProgress = 0.0;
  String _hostReceivingFileName = '';
  bool _isHostReceiving = false;

  // Participant state
  final TextEditingController _bulkCodeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  Timer? _codeVerifyDebounce;
  bool _isCheckingCode = false;
  bool? _isCodeVerified;
  String? _lastCheckedCode;
  String? _codeVerifyMessage;

  bool _isJoining = false;
  BulkJoinResult? _joinedSession;
  final List<FileItemModel> _queuedFiles = [];
  final List<FileItemModel> _submittedFiles = [];
  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String _uploadingFileName = '';
  String _uploadSpeed = '';
  String _uploadEta = '';
  String? _uploadStatus;
  WebRtcService? _participantRtc;
  Timer? _participantUploadTimeout;

  @override
  void initState() {
    super.initState();
    _loadDefaultName();
    widget.incomingBulkCodeNotifier?.addListener(_handleIncomingBulkCode);
    _handleIncomingBulkCode();
  }

  @override
  void dispose() {
    widget.incomingBulkCodeNotifier?.removeListener(_handleIncomingBulkCode);
    _codeVerifyDebounce?.cancel();
    _cleanupHostConnections();
    _cleanupParticipantConnections();
    _bulkCodeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _handleIncomingBulkCode() async {
    final notifier = widget.incomingBulkCodeNotifier;
    if (notifier == null) return;
    final raw = notifier.value;
    if (raw == null || raw.trim().isEmpty) return;

    notifier.value = null;
    final normalized = ApiConfig.normalizeShareId(raw);
    if (normalized.isEmpty) return;

    if (_hostSession != null) {
      await _endHostSession();
    }

    if (mounted) {
      setState(() {
        _mode = BulkMode.participant;
        _joinedSession = null;
        _bulkCodeController.text = ApiConfig.formatShareIdForDisplay(normalized);
      });
      _verifyBulkCode(normalized);
    }
  }

  Future<void> _switchMode(BulkMode targetMode) async {
    if (_mode == targetMode) return;

    if (targetMode == BulkMode.participant && _hostSession != null) {
      await _endHostSession();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bulk host session ended'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (targetMode == BulkMode.host && _joinedSession != null) {
      _cleanupParticipantConnections();
      setState(() {
        _joinedSession = null;
        _queuedFiles.clear();
        _uploadStatus = null;
      });
    }

    if (!mounted) return;
    setState(() {
      _mode = targetMode;
    });
  }

  Future<void> _loadDefaultName() async {
    final name = await DeviceUtils.getDeviceName();
    if (mounted && _nameController.text.isEmpty) {
      _nameController.text = name;
    }
  }

  // --- HOST ACTIONS ---
  Future<void> _createHostSession() async {
    if (_isCreatingSession) return;
    setState(() => _isCreatingSession = true);

    try {
      final socketService = SocketService.instance;
      await socketService.ensureConnected();
      final socketId = socketService.socket.id;

      final session = await _apiService.createBulkSession(hostSocketId: socketId);
      if (!mounted) return;

      _setupHostSocketListeners(session);
      socketService.registerBulkHost(session.sessionId);

      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        SocketService.instance.sendBulkHostHeartbeat(session.sessionId);
      });

      setState(() {
        _hostSession = session;
        _isCreatingSession = false;
        _connectedParticipants.clear();
        _receivedFiles.clear();
        _showUsersList = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCreatingSession = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create bulk session: $e'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _setupHostSocketListeners(BulkSessionResult session) {
    final socketService = SocketService.instance;
    final socket = socketService.socket;
    _detachHostSocketListeners();

    socket.on('bulk-participants-sync', (raw) {
      if (raw is! Map || !mounted) return;
      final list = raw['participants'];
      if (list is! List) return;

      final synced = <String, _BulkParticipantInfo>{};
      for (final item in list) {
        if (item is! Map) continue;
        final name = item['displayName']?.toString() ?? 'Participant';
        final pId = item['participantId']?.toString() ?? '';
        final sId = item['socketId']?.toString() ?? '';
        final key = pId.isNotEmpty
            ? pId
            : (sId.isNotEmpty ? sId : name.trim().toLowerCase());
        synced[key] = _BulkParticipantInfo(
          participantId: pId,
          displayName: name,
          socketId: sId,
        );
      }

      setState(() {
        _connectedParticipants
          ..clear()
          ..addAll(synced.values);
      });
    });

    socket.on('bulk-student-joined', (raw) {
      if (raw is! Map || !mounted) return;
      final name = raw['displayName']?.toString() ?? 'Participant';
      final pId = raw['participantId']?.toString() ?? '';
      final sId = raw['socketId']?.toString() ?? '';

      setState(() {
        _connectedParticipants.removeWhere((p) =>
            (pId.isNotEmpty && p.participantId == pId) ||
            (sId.isNotEmpty && p.socketId == sId) ||
            p.displayName.trim().toLowerCase() == name.trim().toLowerCase());
        _connectedParticipants.add(
          _BulkParticipantInfo(participantId: pId, displayName: name, socketId: sId),
        );
      });
    });

    socket.on('bulk-student-left', (raw) {
      if (raw is! Map || !mounted) return;
      final pId = raw['participantId']?.toString() ?? '';
      final sId = raw['socketId']?.toString() ?? '';
      setState(() {
        _connectedParticipants.removeWhere((p) =>
            (pId.isNotEmpty && p.participantId == pId) ||
            (sId.isNotEmpty && p.socketId == sId));
      });
    });

    socket.on('bulk-webrtc-offer', (raw) async {
      if (raw is! Map || !mounted) return;
      final data = Map<String, dynamic>.from(raw);
      final senderSocketId = data['senderSocketId']?.toString();
      final offerRaw = data['offer'];
      if (senderSocketId == null || offerRaw is! Map) return;

      final studentName = data['studentName']?.toString() ?? 'Participant';
      final participantId = data['participantId']?.toString() ?? senderSocketId;

      if (!_connectedParticipants.any((p) =>
          p.socketId == senderSocketId ||
          p.participantId == participantId ||
          p.displayName.trim().toLowerCase() == studentName.trim().toLowerCase())) {
        setState(() {
          _connectedParticipants.add(
            _BulkParticipantInfo(
              participantId: participantId,
              displayName: studentName,
              socketId: senderSocketId,
            ),
          );
        });
      }

      try {
        await _hostPeers[senderSocketId]?.dispose();
        final rtc = WebRtcService(
          apiService: _apiService,
          isBulk: true,
          bulkCode: session.bulkCode,
          defaultParticipantName: studentName,
        );
        _hostPeers[senderSocketId] = rtc;

        rtc.onReceiveProgress = (info) {
          if (!mounted) return;
          setState(() {
            _isHostReceiving = info.progress < 1.0;
            _hostReceivingFileName = info.fileName;
            _hostReceiveProgress = info.progress;
          });
        };

        rtc.onFileReceived = (record) {
          if (!mounted) return;
          setState(() {
            _isHostReceiving = false;
            _receivedFiles.insert(0, record);
          });
        };

        await rtc.initializePeerConnection(
          onIceCandidate: (candidate) {
            if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
            socketService.sendBulkIceCandidate(
              sessionId: session.sessionId,
              targetSocketId: senderSocketId,
              candidate: {
                'candidate': candidate.candidate,
                'sdpMid': candidate.sdpMid,
                'sdpMLineIndex': candidate.sdpMLineIndex,
              },
            );
          },
          onConnectionStateChange: (state) {
            debugPrint('📦 [Bulk Host] Peer $senderSocketId state -> $state');
          },
        );

        await rtc.setRemoteDescriptionMap(Map<String, dynamic>.from(offerRaw));

        final buffered = _pendingHostIceCandidates.remove(senderSocketId);
        if (buffered != null) {
          for (final cand in buffered) {
            await rtc.addIceCandidateMap(cand);
          }
        }

        final answer = await rtc.createAnswerMap();
        socketService.sendBulkAnswer(
          sessionId: session.sessionId,
          targetSocketId: senderSocketId,
          answer: answer,
        );
      } catch (e) {
        debugPrint('❌ [Bulk Host] WebRTC offer error: $e');
      }
    });

    socket.on('bulk-webrtc-ice-candidate', (raw) async {
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);
      final senderSocketId = data['senderSocketId']?.toString();
      final candRaw = data['candidate'];
      if (senderSocketId == null || candRaw is! Map) return;
      final candMap = Map<String, dynamic>.from(candRaw);
      final peer = _hostPeers[senderSocketId];
      if (peer != null) {
        await peer.addIceCandidateMap(candMap);
      } else {
        _pendingHostIceCandidates.putIfAbsent(senderSocketId, () => []).add(candMap);
      }
    });
  }

  void _detachHostSocketListeners() {
    final socket = SocketService.instance.activeSocket;
    if (socket == null) return;
    socket.off('bulk-participants-sync');
    socket.off('bulk-student-joined');
    socket.off('bulk-student-left');
    socket.off('bulk-webrtc-offer');
    socket.off('bulk-webrtc-ice-candidate');
  }

  void _cleanupHostConnections() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _detachHostSocketListeners();
    for (final peer in _hostPeers.values) {
      peer.dispose();
    }
    _hostPeers.clear();
    _pendingHostIceCandidates.clear();
  }

  Future<void> _endHostSession() async {
    final session = _hostSession;
    if (session == null) return;

    SocketService.instance.endBulkSession(session.sessionId);
    _cleanupHostConnections();

    if (mounted) {
      setState(() {
        _hostSession = null;
        _connectedParticipants.clear();
        _receivedFiles.clear();
        _isHostReceiving = false;
      });
    }

    try {
      await _apiService.endBulkSession(session.sessionId);
    } catch (_) {}
  }

  Future<void> _deleteReceivedFile(HistoryRecordModel record) async {
    await LocalStorageService.deleteHistoryRecord(record.id);
    if (!mounted) return;
    setState(() {
      _receivedFiles.removeWhere((r) => r.id == record.id);
    });
  }

  Future<void> _openReceivedFile(HistoryRecordModel record) async {
    final res = await DeviceFilesService.openFile(
      path: record.filePath,
      contentUri: record.contentUri,
    );
    if (!res.opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message ?? 'Unable to open "${record.fileName}"'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _deleteAllReceivedFiles() async {
    final copy = List<HistoryRecordModel>.from(_receivedFiles);
    for (final rec in copy) {
      await LocalStorageService.deleteHistoryRecord(rec.id);
    }
    if (!mounted) return;
    setState(() {
      _receivedFiles.clear();
    });
  }

  // --- PARTICIPANT ACTIONS ---
  void _onBulkCodeChanged(String value) {
    _codeVerifyDebounce?.cancel();
    final normalized = ApiConfig.normalizeShareId(value);

    setState(() {
      if (normalized != _lastCheckedCode) {
        _isCodeVerified = null;
        _codeVerifyMessage = null;
      }
    });

    if (normalized.length == 9) {
      _codeVerifyDebounce = Timer(const Duration(milliseconds: 280), () {
        _verifyBulkCode(normalized);
      });
    } else {
      setState(() {
        _isCheckingCode = false;
      });
    }
  }

  Future<void> _verifyBulkCode(String normalized) async {
    if (!mounted || normalized.length != 9) return;
    setState(() {
      _isCheckingCode = true;
      _codeVerifyMessage = null;
    });

    try {
      final result = await _apiService.verifyBulkCode(normalized);
      if (!mounted) return;
      if (ApiConfig.normalizeShareId(_bulkCodeController.text) != normalized) return;

      setState(() {
        _isCheckingCode = false;
        _lastCheckedCode = normalized;
        _isCodeVerified = result.valid;
        _codeVerifyMessage = result.valid
            ? 'Session active (${result.participantCount} connected)'
            : (result.message ?? 'Bulk session not found or closed');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCheckingCode = false;
        _lastCheckedCode = normalized;
        _isCodeVerified = false;
        _codeVerifyMessage = 'Unable to verify bulk code';
      });
    }
  }

  Future<void> _openBulkQrScanner() async {
    final scanned = await showDialog<String>(
      context: context,
      builder: (_) => _BulkQrScannerDialog(),
    );

    if (scanned != null && scanned.isNotEmpty && mounted) {
      final normalized = ApiConfig.normalizeShareId(scanned);
      if (normalized.isNotEmpty) {
        _bulkCodeController.text = ApiConfig.formatShareIdForDisplay(normalized);
        await _verifyBulkCode(normalized);
      }
    }
  }

  Future<void> _joinSession() async {
    final code = ApiConfig.normalizeShareId(_bulkCodeController.text);
    final name = _nameController.text.trim();

    if (code.length != 9 || _isCodeVerified != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter and verify a valid 9-digit bulk code')),
      );
      return;
    }
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your display name')),
      );
      return;
    }

    setState(() => _isJoining = true);
    try {
      final socketService = SocketService.instance;
      await socketService.ensureConnected();

      final joined = await _apiService.joinBulkSession(
        codeOrSessionId: code,
        displayName: name,
        socketId: socketService.socket.id,
      );

      _setupParticipantSocketListeners(joined);
      socketService.joinBulkSession(
        sessionId: joined.sessionId,
        displayName: joined.displayName,
        participantId: joined.participantId,
      );

      if (!mounted) return;
      setState(() {
        _joinedSession = joined;
        _isJoining = false;
        _submittedFiles.clear();
        _uploadStatus = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isJoining = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to join session: $e'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _setupParticipantSocketListeners(BulkJoinResult joined) {
    final socket = SocketService.instance.socket;
    _detachParticipantSocketListeners();

    socket.on('bulk-session-ended', (raw) {
      if (!mounted) return;
      final msg = (raw is Map ? raw['message']?.toString() : null) ??
          'The host has ended the bulk transfer session.';
      _joinedSession = null;
      _cleanupParticipantConnections();
      setState(() {
        _queuedFiles.clear();
        _isUploading = false;
        _uploadStatus = msg;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
    });

    socket.on('bulk-webrtc-answer', (raw) async {
      if (raw is! Map) return;
      final answerRaw = raw['answer'];
      if (answerRaw is Map && _participantRtc != null) {
        await _participantRtc!.setRemoteDescriptionMap(Map<String, dynamic>.from(answerRaw));
      }
    });

    socket.on('bulk-webrtc-ice-candidate', (raw) async {
      if (raw is! Map) return;
      final candRaw = raw['candidate'];
      if (candRaw is Map && _participantRtc != null) {
        await _participantRtc!.addIceCandidateMap(Map<String, dynamic>.from(candRaw));
      }
    });
  }

  void _detachParticipantSocketListeners() {
    final socket = SocketService.instance.activeSocket;
    if (socket == null) return;
    socket.off('bulk-session-ended');
    socket.off('bulk-webrtc-answer');
    socket.off('bulk-webrtc-ice-candidate');
  }

  void _cleanupParticipantConnections() {
    _participantUploadTimeout?.cancel();
    _participantUploadTimeout = null;
    final joined = _joinedSession;
    if (joined != null) {
      SocketService.instance.leaveBulkSession(
        sessionId: joined.sessionId,
        participantId: joined.participantId,
      );
    }
    _detachParticipantSocketListeners();
    _participantRtc?.dispose();
    _participantRtc = null;
  }

  Future<void> _pickParticipantFiles() async {
    final cat = await FileCategorySheet.show(context);
    if (cat == null) return;

    final picked = await FilePickerService.pickFiles(category: cat, allowMultiple: true);
    if (picked.isNotEmpty && mounted) {
      setState(() {
        for (final item in picked) {
          if (!_queuedFiles.any((f) => f.name == item.name && f.size == item.size)) {
            _queuedFiles.add(item);
          }
        }
      });
    }
  }

  Future<void> _sendFilesToHost() async {
    final joined = _joinedSession;
    if (joined == null || _queuedFiles.isEmpty || _isUploading) return;

    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
      _uploadingFileName = _queuedFiles.first.name;
      _uploadStatus = 'Connecting to host via WebRTC...';
    });

    try {
      final socketService = SocketService.instance;
      await socketService.ensureConnected();

      await _participantRtc?.dispose();
      final rtc = WebRtcService(apiService: _apiService);
      _participantRtc = rtc;

      await rtc.initializePeerConnection(
        onIceCandidate: (candidate) {
          if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
          socketService.sendBulkIceCandidate(
            sessionId: joined.sessionId,
            candidate: {
              'candidate': candidate.candidate,
              'sdpMid': candidate.sdpMid,
              'sdpMLineIndex': candidate.sdpMLineIndex,
            },
          );
        },
        onConnectionStateChange: (state) {
          if (!mounted) return;
          if (state.toString().contains('Failed')) {
            _participantUploadTimeout?.cancel();
            _participantUploadTimeout = null;
            setState(() {
              _isUploading = false;
              _uploadStatus = 'Connection to host failed. Please try again.';
            });
          }
        },
      );

      _participantUploadTimeout?.cancel();
      _participantUploadTimeout = Timer(const Duration(seconds: 30), () {
        if (!mounted || !_isUploading) return;
        _participantRtc?.dispose();
        _participantRtc = null;
        setState(() {
          _isUploading = false;
          _uploadStatus = 'Connection timed out. Could not establish DataChannel to Host. Please retry.';
        });
      });

      final channel = await rtc.createDataChannel(label: 'bulkFileTransfer');
      channel.onDataChannelState = (state) async {
        if (!state.toString().contains('Open')) return;
        _participantUploadTimeout?.cancel();
        _participantUploadTimeout = null;
        if (!mounted) return;
        setState(() {
          _uploadStatus = 'Streaming files to Host...';
        });

        try {
          final filesToSend = List<FileItemModel>.from(_queuedFiles);
          await rtc.sendFiles(
            filesToSend,
            extraHeaderFields: {
              'studentName': joined.displayName,
              'displayName': joined.displayName,
              'userName': joined.displayName,
              'participantId': joined.participantId,
            },
            onProgress: (info, idx, total) {
              if (!mounted) return;
              setState(() {
                _uploadProgress = (idx + info.progress) / total;
                _uploadingFileName = info.fileName;
                _uploadSpeed = info.speedFormatted;
                _uploadEta = info.etaFormatted;
              });
            },
          );

          if (!mounted) return;
          setState(() {
            _isUploading = false;
            _uploadProgress = 1.0;
            _uploadStatus = 'All files sent to Host successfully!';
            _submittedFiles.insertAll(0, filesToSend);
            _queuedFiles.clear();
          });
        } catch (e) {
          if (!mounted) return;
          setState(() {
            _isUploading = false;
            _uploadStatus = 'Transfer failed: $e';
          });
        }
      };

      final offer = await rtc.createOfferMap();
      socketService.sendBulkOffer(
        sessionId: joined.sessionId,
        offer: offer,
        studentName: joined.displayName,
        participantId: joined.participantId,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isUploading = false;
        _uploadStatus = 'Unable to send files: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (widget.isMaintenanceBlocked) {
      return MaintenanceBanner(
        modeLabel: 'Bulk Transfer',
        message: widget.maintenanceMessage,
        onGoHome: widget.onNavigateHome,
      );
    }

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Mode Selector Pill (Host vs Participant)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _switchMode(BulkMode.host),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _mode == BulkMode.host ? AppColors.bulk : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Center(
                          child: Text(
                            'Host Session',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: _mode == BulkMode.host
                                  ? Colors.white
                                  : (isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.lightTextSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => _switchMode(BulkMode.participant),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _mode == BulkMode.participant
                              ? AppColors.bulk
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Center(
                          child: Text(
                            'Join as Participant',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: _mode == BulkMode.participant
                                  ? Colors.white
                                  : (isDark
                                      ? AppColors.darkTextSecondary
                                      : AppColors.lightTextSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            if (_mode == BulkMode.host) _buildHostView(isDark) else _buildParticipantView(isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildHostView(bool isDark) {
    final session = _hostSession;

    if (session == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1B1430) : AppColors.bulkLight,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: AppColors.bulk.withValues(alpha: 0.3),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.bulk.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.hub_rounded, color: AppColors.bulk, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bulk Host Mode',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                            ),
                          ),
                          Text(
                            'One host collects files from multiple participants',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isCreatingSession ? null : _createHostSession,
                    icon: _isCreatingSession
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: Text(_isCreatingSession ? 'Creating Session...' : 'Create Bulk Session'),
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.bulk),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Connected Participants (0)',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            width: double.infinity,
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Center(
              child: Text(
                'Create a session to allow participants to join',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                ),
              ),
            ),
          ),
        ],
      );
    }

    // Active Host Dashboard (matching Image 2 without Download buttons)
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1B1430) : AppColors.bulkLight,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.bulk.withValues(alpha: 0.3), width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.bulkContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.verified_user_rounded, size: 14, color: AppColors.bulk),
                        SizedBox(width: 5),
                        Text(
                          'Bulk Transfer Host Active',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: AppColors.bulk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _endHostSession,
                    icon: const Icon(Icons.logout_rounded, size: 14),
                    label: const Text('End Bulk', style: TextStyle(fontSize: 11)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '9-DIGIT BULK CODE',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                session.formattedBulkCode,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 4,
                  color: AppColors.bulk,
                ),
              ),
              const SizedBox(height: 12),

              // Direct Share Link + Copy & Share
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        session.shareUrl,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: session.shareUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Bulk link copied!'),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 14),
                      label: const Text('Copy Link', style: TextStyle(fontSize: 11)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.bulk,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    IconButton(
                      onPressed: () => DeviceFilesService.shareText(
                        text: session.shareUrl,
                        subject: 'Join DropLink Bulk Session (${session.bulkCode})',
                      ),
                      icon: const Icon(Icons.share_rounded, color: AppColors.bulk, size: 20),
                      tooltip: 'Share Link',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // QR Code
              Center(
                child: Column(
                  children: [
                    Text(
                      'SCAN QR CODE TO JOIN',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: QrImageView(
                        data: session.shareUrl,
                        version: QrVersions.auto,
                        size: 165,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Host Stats & Delete All Bar (NO Download buttons — files auto-save to Saved!)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  InkWell(
                    onTap: () => setState(() => _showUsersList = !_showUsersList),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.bulkContainer.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.people_outline_rounded, size: 16, color: AppColors.bulk),
                          const SizedBox(width: 6),
                          Text(
                            'Connected Users: ${_connectedParticipants.length}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.bulk,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            _showUsersList
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: AppColors.bulk,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Files: ${_receivedFiles.length}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                  ),
                  if (_receivedFiles.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: _deleteAllReceivedFiles,
                      icon: const Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.danger),
                      label: const Text('Delete All', style: TextStyle(fontSize: 11, color: AppColors.danger)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                ],
              ),
              if (_showUsersList) ...[
                const Divider(height: 16),
                if (_connectedParticipants.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      'No participants connected yet.',
                      style: TextStyle(fontSize: 12, color: AppColors.lightTextMuted),
                    ),
                  )
                else
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _connectedParticipants.map((p) {
                        return Chip(
                          avatar: const Icon(Icons.person_rounded, size: 15, color: AppColors.bulk),
                          label: Text(p.displayName, style: const TextStyle(fontSize: 12)),
                          backgroundColor: AppColors.bulkContainer,
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        if (_isHostReceiving) ...[
          TransferProgressCard(
            progress: _hostReceiveProgress,
            fileName: _hostReceivingFileName,
            statusText: 'Receiving & saving to Saved...',
          ),
          const SizedBox(height: 12),
        ],

        // Received User Files Card (Auto-saved in Saved section; only Delete button)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Received User Files',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  if (_receivedFiles.isNotEmpty)
                    const Text(
                      'Auto-saved in Saved',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.successDark,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_receivedFiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.description_outlined,
                          size: 32,
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No files received yet. Users can scan QR or use Bulk Code to upload.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _receivedFiles.length,
                  separatorBuilder: (_, _) => const Divider(height: 12),
                  itemBuilder: (context, index) {
                    final rec = _receivedFiles[index];
                    return Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _openReceivedFile(rec),
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: AppColors.bulk.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      FileUtils.getFileIcon(rec.fileName),
                                      color: FileUtils.getFileColor(rec.fileName),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          rec.fileName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: isDark
                                                ? AppColors.darkTextPrimary
                                                : AppColors.lightTextPrimary,
                                          ),
                                        ),
                                        Text(
                                          'From: ${rec.participantName ?? 'Participant'} • ${FileUtils.formatBytes(rec.fileSize)} • Tap to open',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark
                                                ? AppColors.darkTextMuted
                                                : AppColors.lightTextMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => _deleteReceivedFile(rec),
                          icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                          tooltip: 'Delete File',
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildParticipantView(bool isDark) {
    final joined = _joinedSession;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Join Bulk Session',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  if (joined != null)
                    TextButton(
                      onPressed: () {
                        _cleanupParticipantConnections();
                        setState(() {
                          _joinedSession = null;
                          _queuedFiles.clear();
                          _uploadStatus = null;
                        });
                      },
                      child: const Text('Leave', style: TextStyle(color: AppColors.danger)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _bulkCodeController,
                      enabled: joined == null,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: '9-Digit Bulk Code or Link',
                        hintText: 'e.g. 134 495 949',
                        prefixIcon: const Icon(Icons.groups_rounded, color: AppColors.bulk),
                        suffixIcon: (_bulkCodeController.text.isNotEmpty && joined == null)
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _codeVerifyDebounce?.cancel();
                                  _bulkCodeController.clear();
                                  setState(() {
                                    _isCodeVerified = null;
                                    _isCheckingCode = false;
                                    _lastCheckedCode = null;
                                    _codeVerifyMessage = null;
                                  });
                                },
                              )
                            : null,
                      ),
                      onChanged: _onBulkCodeChanged,
                    ),
                  ),
                  if (joined == null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      onPressed: _openBulkQrScanner,
                      icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.bulk),
                      tooltip: 'Scan Bulk QR',
                      style: IconButton.styleFrom(
                        side: const BorderSide(color: AppColors.bulk, width: 1.5),
                        padding: const EdgeInsets.all(14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ],
                ],
              ),
              if ((_isCheckingCode || _codeVerifyMessage != null) && joined == null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (_isCheckingCode)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.bulk),
                      )
                    else
                      Icon(
                        _isCodeVerified == true
                            ? Icons.check_circle_rounded
                            : Icons.error_outline_rounded,
                        size: 16,
                        color: _isCodeVerified == true ? AppColors.successDark : AppColors.danger,
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _isCheckingCode
                            ? 'Verifying bulk code...'
                            : (_codeVerifyMessage ?? ''),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _isCheckingCode
                              ? AppColors.bulk
                              : (_isCodeVerified == true
                                  ? AppColors.successDark
                                  : AppColors.danger),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                enabled: joined == null,
                decoration: const InputDecoration(
                  labelText: 'Your Display Name',
                  hintText: 'e.g. Alex',
                  prefixIcon: Icon(Icons.badge_rounded, color: AppColors.bulk),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: (joined != null || _isJoining || _isCodeVerified != true)
                      ? null
                      : _joinSession,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bulk,
                    disabledBackgroundColor: AppColors.bulk.withValues(alpha: 0.35),
                    disabledForegroundColor: Colors.white.withValues(alpha: 0.8),
                  ),
                  child: _isJoining
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          joined != null
                              ? 'Connected (${ApiConfig.formatShareIdForDisplay(joined.bulkCode)})'
                              : 'Join Session',
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        if (joined != null) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Files to Submit (${_queuedFiles.length})',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              ElevatedButton.icon(
                onPressed: _isUploading ? null : _pickParticipantFiles,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Files'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.bulk,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_queuedFiles.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Center(
                child: Text(
                  'No files selected yet. Tap "Add Files" to submit to host.',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                ),
              ),
            )
          else ...[
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _queuedFiles.length,
              itemBuilder: (context, index) {
                return FileCard(
                  file: _queuedFiles[index],
                  onRemove: _isUploading
                      ? null
                      : () => setState(() => _queuedFiles.removeAt(index)),
                );
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isUploading ? null : _sendFilesToHost,
                icon: const Icon(Icons.send_rounded, size: 18),
                label: Text(_isUploading ? 'Sending to Host...' : 'Send Files to Host'),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.bulk),
              ),
            ),
          ],
          if (_isUploading) ...[
            const SizedBox(height: 12),
            TransferProgressCard(
              progress: _uploadProgress,
              fileName: _uploadingFileName,
              speed: _uploadSpeed,
              eta: _uploadEta,
              statusText: 'Sending to host...',
            ),
          ],
          if (_uploadStatus != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1B1430) : AppColors.bulkLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _uploadStatus!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.bulk,
                ),
              ),
            ),
          ],
          if (_submittedFiles.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Submitted Files (${_submittedFiles.length})',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
              ),
            ),
            const SizedBox(height: 8),
            ..._submittedFiles.map(
              (f) => ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.check_circle_rounded, color: AppColors.successDark),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(FileUtils.formatBytes(f.size)),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _BulkQrScannerDialog extends StatefulWidget {
  @override
  State<_BulkQrScannerDialog> createState() => _BulkQrScannerDialogState();
}

class _BulkQrScannerDialogState extends State<_BulkQrScannerDialog> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 380,
          child: Stack(
            children: [
              MobileScanner(
                onDetect: (capture) {
                  if (_handled) return;
                  for (final barcode in capture.barcodes) {
                    final raw = barcode.rawValue;
                    if (raw != null && raw.trim().isNotEmpty) {
                      _handled = true;
                      Navigator.of(context).pop(raw.trim());
                      break;
                    }
                  }
                },
              ),
              Positioned(
                top: 10,
                right: 10,
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
              Positioned(
                bottom: 16,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Point camera at Bulk QR code',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
