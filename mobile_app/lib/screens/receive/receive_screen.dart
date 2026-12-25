import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../core/config/api_config.dart';
import '../../core/network/api_service.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_utils.dart';
import '../../core/utils/file_utils.dart';
import '../../models/history_record_model.dart';
import '../../models/transfer_state.dart';
import '../../services/device_files_service.dart';
import '../../services/local_storage_service.dart';
import '../../services/webrtc_service.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/transfer_progress_card.dart';

class ReceiveScreen extends StatefulWidget {
  final ValueNotifier<String?>? incomingCodeNotifier;
  final ValueNotifier<int>? endSessionSignal;
  final VoidCallback? onConnectStarting;
  final VoidCallback? onNavigateHome;
  final ApiService? apiService;
  final bool isMaintenanceBlocked;
  final String? maintenanceMessage;

  const ReceiveScreen({
    super.key,
    this.incomingCodeNotifier,
    this.endSessionSignal,
    this.onConnectStarting,
    this.onNavigateHome,
    this.apiService,
    this.isMaintenanceBlocked = false,
    this.maintenanceMessage,
  });

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  late final ApiService _apiService;
  final TextEditingController _codeController = TextEditingController();

  String _deviceName = 'Android Device';
  TransferConnectionState _connectionState = TransferConnectionState.idle;
  String? _statusMessage;
  String? _errorMessage;
  bool _isConnecting = false;
  int _connectGeneration = 0;
  bool _isCheckingCode = false;
  bool? _isCodeValid;
  String? _lastVerifiedCode;
  Timer? _verifyDebounce;

  // Active transfer session data
  String? _activeShareId;
  String? _pairingCode;
  String? _senderSocketId;
  WebRtcService? _rtcService;

  // Transfer progress & completed files
  double _transferProgress = 0.0;
  String _currentFileName = '';
  String _transferSpeed = '';
  String _transferEta = '';
  final List<HistoryRecordModel> _receivedFiles = [];

  @override
  void initState() {
    super.initState();
    _apiService = widget.apiService ?? ApiService();
    _loadDeviceName();
    widget.incomingCodeNotifier?.addListener(_handleIncomingCode);
    widget.endSessionSignal?.addListener(_handleEndSessionSignal);
    _handleIncomingCode();
  }

  @override
  void didUpdateWidget(covariant ReceiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.incomingCodeNotifier != widget.incomingCodeNotifier) {
      oldWidget.incomingCodeNotifier?.removeListener(_handleIncomingCode);
      widget.incomingCodeNotifier?.addListener(_handleIncomingCode);
    }
    if (oldWidget.endSessionSignal != widget.endSessionSignal) {
      oldWidget.endSessionSignal?.removeListener(_handleEndSessionSignal);
      widget.endSessionSignal?.addListener(_handleEndSessionSignal);
    }
  }

  @override
  void dispose() {
    _verifyDebounce?.cancel();
    widget.incomingCodeNotifier?.removeListener(_handleIncomingCode);
    widget.endSessionSignal?.removeListener(_handleEndSessionSignal);
    _codeController.dispose();
    _cleanupReceiverConnection();
    super.dispose();
  }

  void _handleEndSessionSignal() {
    if (!mounted) return;
    if (_activeShareId != null ||
        _isConnecting ||
        _connectionState != TransferConnectionState.idle) {
      _connectGeneration++;
      _cleanupReceiverConnection();
      setState(() {
        _isConnecting = false;
        _connectionState = TransferConnectionState.idle;
        _statusMessage = null;
        _errorMessage = null;
        _transferProgress = 0.0;
        _currentFileName = '';
        _transferSpeed = '';
        _transferEta = '';
      });
    }
  }

  void _onCodeInputChanged(String raw) {
    _verifyDebounce?.cancel();
    final normalized = ApiConfig.normalizeShareId(raw);
    setState(() {
      _errorMessage = null;
      if (normalized != _lastVerifiedCode) {
        _isCodeValid = null;
      }
    });

    if (normalized.length == 9) {
      _verifyDebounce = Timer(const Duration(milliseconds: 280), () {
        _preVerifyShareCode(normalized);
      });
    } else {
      setState(() => _isCheckingCode = false);
    }
  }

  Future<void> _preVerifyShareCode(String normalized) async {
    if (!mounted || normalized.length != 9) return;
    setState(() {
      _isCheckingCode = true;
      _errorMessage = null;
    });

    var isValid = false;
    try {
      final res = await _apiService.verifyShareId(normalized);
      isValid = res.valid;
    } catch (_) {}

    if (!isValid) {
      try {
        final socketRes = await SocketService.instance.verifyShareIdAsync(normalized);
        isValid = socketRes['valid'] == true;
      } catch (_) {}
    }

    if (!mounted) return;
    if (ApiConfig.normalizeShareId(_codeController.text) != normalized) return;

    setState(() {
      _isCheckingCode = false;
      _lastVerifiedCode = normalized;
      _isCodeValid = isValid;
      if (!isValid) {
        _errorMessage = 'Share ID is invalid or expired. Please check and enter a valid Share ID.';
      }
    });
  }

  void _handleIncomingCode() {
    final notifier = widget.incomingCodeNotifier;
    if (notifier == null) return;
    final rawCode = notifier.value;
    if (rawCode == null || rawCode.trim().isEmpty) return;

    notifier.value = null;
    final normalized = ApiConfig.normalizeShareId(rawCode);
    if (normalized.isEmpty) return;

    if (mounted) {
      _codeController.text = normalized;
      setState(() {});
      _verifyAndConnect();
    }
  }

  Future<void> _loadDeviceName() async {
    final name = await DeviceUtils.getDeviceName();
    if (mounted) {
      setState(() {
        _deviceName = name;
      });
    }
  }

  Future<void> _editDeviceName() async {
    final controller = TextEditingController(text: _deviceName);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Receiver Device Name'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Enter device name',
            labelText: 'Device Name',
          ),
          autofocus: true,
          maxLength: 30,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && mounted) {
      await DeviceUtils.setDeviceName(newName);
      setState(() {
        _deviceName = newName;
      });
    }
  }

  Future<void> _verifyAndConnect() async {
    final rawInput = _codeController.text.trim();
    final normalized = ApiConfig.normalizeShareId(rawInput);

    if (normalized.isEmpty) {
      setState(() {
        _errorMessage = 'Please check and enter a valid Share ID or Transfer Link.';
      });
      return;
    }

    // Terminate any active Send session only after the user enters a non-empty
    // Share ID/link and initiates Receive connection.
    widget.onConnectStarting?.call();

    _cleanupReceiverConnection();
    final gen = ++_connectGeneration;

    setState(() {
      _isConnecting = true;
      _errorMessage = null;
      _connectionState = TransferConnectionState.connecting;
      _statusMessage = 'Verifying Share ID with backend...';
    });

    try {
      // 1. Validate via backend HTTP endpoint (`GET /api/v1/transfers/verify/:shareId`)
      ShareVerifyResult verifyResult;
      try {
        verifyResult = await _apiService.verifyShareId(normalized);
      } catch (_) {
        verifyResult = ShareVerifyResult(valid: false);
      }

      if (!mounted || gen != _connectGeneration) return;

      // 2. Fallback to Socket.IO `verify-share-id` if HTTP check didn't confirm
      if (!verifyResult.valid) {
        final socketRes = await SocketService.instance.verifyShareIdAsync(normalized);
        if (socketRes['valid'] == true) {
          verifyResult = ShareVerifyResult(
            valid: true,
            mode: socketRes['mode']?.toString() ?? 'p2p',
          );
        }
      }

      if (!mounted || gen != _connectGeneration) return;

      if (!verifyResult.valid) {
        setState(() {
          _isConnecting = false;
          _connectionState = TransferConnectionState.failed;
          _statusMessage = null;
          _errorMessage = 'Share ID is invalid or expired. Please check and enter a valid Share ID.';
        });
        return;
      }

      // 3. Branch on Cloud vs WebRTC P2P mode
      if (verifyResult.mode == 'cloud' && verifyResult.token != null && verifyResult.token!.isNotEmpty) {
        await _downloadFromCloudFallback(
          token: verifyResult.token!,
          fileName: verifyResult.originalName ?? 'DropLink-File',
          expectedSize: verifyResult.size,
        );
      } else {
        await _startP2PReceiveSession(normalized, gen);
      }
    } catch (e) {
      if (!mounted || gen != _connectGeneration) return;
      setState(() {
        _isConnecting = false;
        _connectionState = TransferConnectionState.failed;
        _statusMessage = null;
        _errorMessage = 'Connection failed: $e';
      });
    }
  }

  Future<void> _downloadFromCloudFallback({
    required String token,
    required String fileName,
    required int expectedSize,
  }) async {
    setState(() {
      _isConnecting = false;
      _connectionState = TransferConnectionState.transferring;
      _currentFileName = fileName;
      _transferProgress = 0.0;
      _statusMessage = "Downloading '$fileName' from Cloud Fallback...";
    });

    final bytes = await _apiService.downloadCloudTransferBytes(
      token,
      onProgress: (received, total) {
        final denom = total > 0 ? total : expectedSize;
        if (mounted && denom > 0) {
          setState(() {
            _transferProgress = (received / denom).clamp(0.0, 1.0);
          });
        }
      },
    );

    final record = await LocalStorageService.saveReceivedFile(
      fileName: fileName,
      bytes: bytes,
      participantName: 'DropLink Cloud',
    );

    if (!mounted) return;
    setState(() {
      _receivedFiles.insert(0, record);
      _transferProgress = 1.0;
      _connectionState = TransferConnectionState.completed;
      _statusMessage = "'${record.fileName}' downloaded and saved!";
    });
  }

  Future<void> _startP2PReceiveSession(String shareId, int gen) async {
    final socketService = SocketService.instance;
    final connected = await socketService.ensureConnected();
    if (!mounted || gen != _connectGeneration) return;
    if (!connected) {
      setState(() {
        _isConnecting = false;
        _connectionState = TransferConnectionState.failed;
        _errorMessage = 'Unable to connect to signaling server. Please retry.';
      });
      return;
    }

    final code = (Random().nextInt(9000) + 1000).toString();
    final roomKey = 'transfer:$shareId';
    _activeShareId = shareId;
    _pairingCode = code;
    _senderSocketId = null;

    final rtc = WebRtcService(apiService: _apiService);
    _rtcService = rtc;

    rtc.onReceiveProgress = (info) {
      if (!mounted) return;
      setState(() {
        _connectionState = TransferConnectionState.transferring;
        _currentFileName = info.fileName;
        _transferProgress = info.progress;
        _transferSpeed = info.speedFormatted;
        _transferEta = info.etaFormatted;
        _statusMessage = "Receiving '${info.fileName}' via WebRTC P2P...";
      });
    };

    rtc.onFileReceived = (record) {
      if (!mounted) return;
      setState(() {
        _receivedFiles.insert(0, record);
        _transferProgress = 1.0;
        _connectionState = TransferConnectionState.completed;
        _statusMessage = "'${record.fileName}' received and saved!";
      });
    };

    rtc.onTransferError = (err) {
      if (!mounted) return;
      setState(() {
        _connectionState = TransferConnectionState.failed;
        _errorMessage = 'Transfer error: $err';
      });
    };

    await rtc.initializePeerConnection(
      onIceCandidate: (candidate) {
        socketService.sendIceCandidate(
          roomKey: roomKey,
          targetSocketId: _senderSocketId,
          candidate: {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        );
      },
      onConnectionStateChange: (state) {
        if (!mounted) return;
        if (state.toString().contains('Connected')) {
          setState(() {
            if (_connectionState != TransferConnectionState.transferring &&
                _connectionState != TransferConnectionState.completed) {
              _connectionState = TransferConnectionState.connected;
              _statusMessage = 'Connected to sender! Receiving files...';
            }
          });
        } else if (state.toString().contains('Failed') ||
            state.toString().contains('Disconnected')) {
          setState(() {
            if (_connectionState != TransferConnectionState.completed) {
              _connectionState = TransferConnectionState.failed;
              _statusMessage = 'Direct WebRTC connection disconnected.';
            }
          });
        }
      },
    );

    final socket = socketService.socket;
    _detachSocketListeners();

    socket.on('pairing-verified', (raw) async {
      if (!mounted) return;
      if (raw is Map && raw['senderSocketId'] != null) {
        _senderSocketId = raw['senderSocketId'].toString();
      }
      setState(() {
        _isConnecting = false;
        _connectionState = TransferConnectionState.connecting;
        _statusMessage = 'Pairing verified! Establishing direct WebRTC channel...';
      });

      try {
        await rtc.createDataChannel(label: 'fileTransfer');
        final offer = await rtc.createOfferMap();
        socketService.sendOffer(
          roomKey: roomKey,
          targetSocketId: _senderSocketId,
          offer: offer,
          receiverName: _deviceName,
        );
      } catch (e) {
        if (mounted) {
          setState(() {
            _connectionState = TransferConnectionState.failed;
            _errorMessage = 'Failed to create WebRTC offer: $e';
          });
        }
      }
    });

    socket.on('webrtc-answer', (raw) async {
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);
      if (data['senderSocketId'] != null) {
        _senderSocketId = data['senderSocketId'].toString();
      }
      final answerRaw = data['answer'];
      if (answerRaw is Map) {
        await rtc.setRemoteDescriptionMap(Map<String, dynamic>.from(answerRaw));
      }
    });

    socket.on('webrtc-ice-candidate', (raw) async {
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);
      final candRaw = data['candidate'];
      if (candRaw is Map) {
        await rtc.addIceCandidateMap(Map<String, dynamic>.from(candRaw));
      }
    });

    socketService.joinTransferRoom(roomKey);
    socketService.sendPairingRequired(
      roomKey: roomKey,
      verificationCode: code,
      receiverName: _deviceName,
    );

    if (mounted) {
      setState(() {
        _isConnecting = false;
        _connectionState = TransferConnectionState.waitingForPeer;
        _statusMessage = 'Waiting for sender approval (Pairing Code: $code)...';
      });
    }
  }

  void _detachSocketListeners() {
    final socket = SocketService.instance.activeSocket;
    if (socket == null) return;
    socket.off('pairing-verified');
    socket.off('webrtc-answer');
    socket.off('webrtc-ice-candidate');
  }

  void _cleanupReceiverConnection() {
    _detachSocketListeners();
    if (_activeShareId != null) {
      SocketService.instance.leaveTransferRoom('transfer:$_activeShareId');
      _activeShareId = null;
    }
    _rtcService?.dispose();
    _rtcService = null;
    _pairingCode = null;
    _senderSocketId = null;
  }

  Future<void> _openQrScanner() async {
    final scanned = await showDialog<String>(
      context: context,
      builder: (ctx) => _QrScannerDialog(),
    );

    if (scanned != null && scanned.isNotEmpty && mounted) {
      final normalized = ApiConfig.normalizeShareId(scanned);
      _codeController.text = normalized.isNotEmpty ? normalized : scanned;
      setState(() => _errorMessage = null);
      _verifyAndConnect();
    }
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (widget.isMaintenanceBlocked) {
      return MaintenanceBanner(
        modeLabel: 'Receive Files',
        message: widget.maintenanceMessage,
        onGoHome: widget.onNavigateHome,
      );
    }

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Title (matching web Receive page)
            Text(
              'Receive Files',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.5,
                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Enter Share ID (e.g. ABC92LKJD or ABC-92L-KJD) or transfer link',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
            const SizedBox(height: 18),

            // Main Emerald Receive Card (Image 7)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0A2016) : AppColors.successLight,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: isDark ? const Color(0xFF14532D) : AppColors.successBorder,
                  width: 1.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.success.withValues(alpha: isDark ? 0.12 : 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Centered Download Icon Tile
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF064E3B) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDark ? const Color(0xFF065F46) : AppColors.successContainer,
                        ),
                      ),
                      child: const Icon(
                        Icons.download_rounded,
                        color: AppColors.successDark,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Receiver Device Bar
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F291E) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isDark ? const Color(0xFF14532D) : AppColors.successContainer,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'RECEIVER DEVICE: ',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            _deviceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.successDark,
                            ),
                          ),
                        ),
                        InkWell(
                          onTap: _editDeviceName,
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_outlined, size: 14, color: AppColors.successDark),
                                SizedBox(width: 4),
                                Text(
                                  'Edit',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.successDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Label: SHARE ID OR TRANSFER LINK
                  Text(
                    'SHARE ID OR TRANSFER LINK',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Input + QR Scanner Icon
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeController,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            hintText: 'e.g. ABC-92L-KJD or https://...',
                            hintStyle: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                            ),
                            filled: true,
                            fillColor: isDark ? const Color(0xFF0F291E) : Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: AppColors.success, width: 1.5),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: AppColors.successDark, width: 2),
                            ),
                            suffixIcon: _codeController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 18),
                                    onPressed: () {
                                      _verifyDebounce?.cancel();
                                      _codeController.clear();
                                      setState(() {
                                        _errorMessage = null;
                                        _isCodeValid = null;
                                        _isCheckingCode = false;
                                        _lastVerifiedCode = null;
                                      });
                                    },
                                  )
                                : null,
                          ),
                          onChanged: _onCodeInputChanged,
                          onSubmitted: (_) => _verifyAndConnect(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        onPressed: _openQrScanner,
                        icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.successDark),
                        tooltip: 'Scan QR Code',
                        style: IconButton.styleFrom(
                          backgroundColor: isDark ? const Color(0xFF0F291E) : Colors.white,
                          side: const BorderSide(color: AppColors.success, width: 1.5),
                          padding: const EdgeInsets.all(14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isCheckingCode || _isCodeValid == true) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_isCheckingCode)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.successDark,
                            ),
                          )
                        else
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: AppColors.successDark,
                          ),
                        const SizedBox(width: 6),
                        Text(
                          _isCheckingCode
                              ? 'Verifying Share ID...'
                              : 'Share ID verified — ready to connect',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.successDark,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),

                  // Connect to Transfer -> CTA Button
                  SizedBox(
                    height: 50,
                    child: ElevatedButton(
                      onPressed: (_isConnecting || _isCheckingCode || _isCodeValid == false)
                          ? null
                          : _verifyAndConnect,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.successDark,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _isConnecting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Connect to Transfer',
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                                SizedBox(width: 8),
                                Icon(Icons.arrow_forward_rounded, size: 18),
                              ],
                            ),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF3B1219) : AppColors.dangerContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.danger),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Connection Status Banner & Pairing Code
            if (_statusMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkCard : Colors.white,
                  borderRadius: BorderRadius.circular(16),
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
                        const Text(
                          'Transfer Status',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                        StatusBadge(state: _connectionState),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _statusMessage!,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    if (_pairingCode != null &&
                        _connectionState == TransferConnectionState.waitingForPeer) ...[
                      const SizedBox(height: 8),
                      Text(
                        '4-Digit Verification Code (if Auto-Verify is OFF): $_pairingCode',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.successDark,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Transfer Progress Card
            if (_connectionState == TransferConnectionState.transferring ||
                _connectionState == TransferConnectionState.completed) ...[
              TransferProgressCard(
                progress: _transferProgress,
                fileName: _currentFileName.isNotEmpty ? _currentFileName : 'Receiving...',
                speed: _transferSpeed,
                eta: _transferEta,
                statusText: _connectionState == TransferConnectionState.completed
                    ? 'Saved to device'
                    : 'Receiving file...',
              ),
              const SizedBox(height: 16),
            ],

            // Received Files List
            if (_receivedFiles.isNotEmpty) ...[
              Container(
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
                    Text(
                      'RECEIVED FILES (${_receivedFiles.length})',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.successDark,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ..._receivedFiles.map(
                      (rec) => Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          dense: true,
                          onTap: () => _openReceivedFile(rec),
                          contentPadding: EdgeInsets.zero,
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppColors.successContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              FileUtils.getFileIcon(rec.fileName),
                              color: AppColors.successDark,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            rec.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${FileUtils.formatBytes(rec.fileSize)} • Saved to Downloads/DropLink (Tap to open)',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: const Icon(
                            Icons.open_in_new_rounded,
                            color: AppColors.successDark,
                            size: 19,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QrScannerDialog extends StatefulWidget {
  @override
  State<_QrScannerDialog> createState() => _QrScannerDialogState();
}

class _QrScannerDialogState extends State<_QrScannerDialog> {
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
                    'Point camera at DropLink QR code',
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
