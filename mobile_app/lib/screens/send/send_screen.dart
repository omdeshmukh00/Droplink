import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/network/api_service.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_utils.dart';
import '../../core/utils/file_utils.dart';
import '../../models/file_item_model.dart';
import '../../models/transfer_state.dart';
import '../../services/device_files_service.dart';
import '../../services/file_picker_service.dart';
import '../../services/webrtc_service.dart';
import '../../widgets/file_category_sheet.dart';
import '../../widgets/maintenance_banner.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/transfer_progress_card.dart';

enum _AppsSubsection {
  installedApps,
  packages,
}

class SendScreen extends StatefulWidget {
  final ValueNotifier<List<FileItemModel>>? incomingSharedFilesNotifier;
  final ValueNotifier<int>? endSessionSignal;
  final VoidCallback? onSessionStarting;
  final VoidCallback? onNavigateHome;
  final ApiService? apiService;
  final bool isMaintenanceBlocked;
  final String? maintenanceMessage;
  @visibleForTesting
  final bool? overrideHasFilesPermission;

  const SendScreen({
    super.key,
    this.incomingSharedFilesNotifier,
    this.endSessionSignal,
    this.onSessionStarting,
    this.onNavigateHome,
    this.apiService,
    this.isMaintenanceBlocked = false,
    this.maintenanceMessage,
    this.overrideHasFilesPermission,
  });

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> with WidgetsBindingObserver {
  late final ApiService _apiService;

  String _deviceName = 'Android Device';
  final List<FileItemModel> _selectedFiles = [];

  // Session config (Image 5)
  bool _limitMaxReceivers = true;
  int _maxReceivers = 1;
  bool _autoVerify = true;

  // Active transfer session (Image 6)
  P2PSessionResult? _activeSession;
  bool _isCreatingSession = false;
  int _sessionGeneration = 0;
  bool _isCloudUploading = false;
  TransferConnectionState _connectionState = TransferConnectionState.idle;
  String _statusMessage = 'Waiting for receiver to connect...';
  double _transferProgress = 0.0;
  String _currentTransferringFile = '';
  String _transferSpeed = '';
  String _transferEta = '';

  // Pairing verification when Auto-Verify is OFF
  String? _expectedPairingCode;
  String? _pendingReceiverSocketId;
  String? _pendingReceiverName;
  final TextEditingController _pairingCodeController = TextEditingController();
  String? _pairingError;

  // Active WebRTC peers keyed by receiver socketId
  final Map<String, WebRtcService> _peers = {};

  // Device file browser state
  FileCategory _activeBrowseCategory = FileCategory.documents;
  _AppsSubsection? _activeAppsSubsection = _AppsSubsection.installedApps;
  bool _hasFilesPermission = false;
  bool _isLoadingDeviceFiles = false;
  List<FileItemModel> _deviceFiles = [];

  @override
  void initState() {
    super.initState();
    _apiService = widget.apiService ?? ApiService();
    PaintingBinding.instance.imageCache.maximumSize = 120;
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;
    WidgetsBinding.instance.addObserver(this);
    _loadDeviceName();
    _checkPermissionAndLoadFiles();
    widget.incomingSharedFilesNotifier?.addListener(_handleIncomingSharedFiles);
    widget.endSessionSignal?.addListener(_handleEndSessionSignal);
    _handleIncomingSharedFiles();
  }

  @override
  void didUpdateWidget(covariant SendScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.incomingSharedFilesNotifier != widget.incomingSharedFilesNotifier) {
      oldWidget.incomingSharedFilesNotifier?.removeListener(_handleIncomingSharedFiles);
      widget.incomingSharedFilesNotifier?.addListener(_handleIncomingSharedFiles);
    }
    if (oldWidget.endSessionSignal != widget.endSessionSignal) {
      oldWidget.endSessionSignal?.removeListener(_handleEndSessionSignal);
      widget.endSessionSignal?.addListener(_handleEndSessionSignal);
    }
  }

  @override
  void dispose() {
    widget.incomingSharedFilesNotifier?.removeListener(_handleIncomingSharedFiles);
    widget.endSessionSignal?.removeListener(_handleEndSessionSignal);
    WidgetsBinding.instance.removeObserver(this);
    _pairingCodeController.dispose();
    _cleanupActiveSessionConnections();
    super.dispose();
  }

  void _handleEndSessionSignal() {
    if (!mounted) return;
    if (_activeSession != null ||
        _isCreatingSession ||
        _connectionState != TransferConnectionState.idle) {
      _exitActiveSession();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionAndLoadFiles();
    }
  }

  void _handleIncomingSharedFiles() {
    final notifier = widget.incomingSharedFilesNotifier;
    if (notifier == null || notifier.value.isEmpty) return;

    final incoming = List<FileItemModel>.from(notifier.value);
    notifier.value = [];

    if (!mounted) return;
    setState(() {
      if (_activeSession != null) {
        _cleanupActiveSessionConnections();
        _activeSession = null;
        _connectionState = TransferConnectionState.idle;
      }
      for (final item in incoming) {
        if (!_isFileSelected(item)) {
          _selectedFiles.add(item);
        }
      }
    });
  }

  Future<void> _checkPermissionAndLoadFiles() async {
    final granted = widget.overrideHasFilesPermission ??
        await DeviceFilesService.hasStoragePermission();
    if (!mounted) return;
    final changed = granted != _hasFilesPermission;
    setState(() {
      _hasFilesPermission = granted;
    });
    if (granted && (changed || _deviceFiles.isEmpty)) {
      await _loadCategoryFiles(_activeBrowseCategory);
    }
  }

  Future<void> _requestFilesPermission() async {
    final granted = await DeviceFilesService.requestStoragePermission();
    if (!mounted) return;
    setState(() {
      _hasFilesPermission = granted;
    });
    if (granted) {
      await _loadCategoryFiles(_activeBrowseCategory);
    }
  }

  Future<void> _loadCategoryFiles(
    FileCategory category, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh) {
      final cached = DeviceFilesService.getCachedCategoryFiles(category);
      if (cached != null) {
        setState(() {
          _activeBrowseCategory = category;
          _deviceFiles = cached;
          _isLoadingDeviceFiles = false;
        });
        return;
      }
    }

    setState(() {
      _activeBrowseCategory = category;
      _isLoadingDeviceFiles = true;
    });
    final files = await DeviceFilesService.loadCategoryFiles(
      category,
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    setState(() {
      _deviceFiles = files;
      _isLoadingDeviceFiles = false;
    });
  }

  bool _isFileSelected(FileItemModel item) {
    return _selectedFiles.any(
      (f) =>
          (f.path != null && item.path != null && f.path == item.path) ||
          (f.name == item.name && f.size == item.size),
    );
  }

  void _toggleDeviceFile(FileItemModel item) {
    setState(() {
      final existingIndex = _selectedFiles.indexWhere(
        (f) =>
            (f.path != null && item.path != null && f.path == item.path) ||
            (f.name == item.name && f.size == item.size),
      );
      if (existingIndex >= 0) {
        _selectedFiles.removeAt(existingIndex);
      } else {
        _selectedFiles.add(item);
      }
    });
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
        title: const Text('Device Name'),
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

  Future<void> _pickFiles([FileCategory? category]) async {
    final chosenCategory = category ?? await FileCategorySheet.show(context);
    if (chosenCategory == null) return;

    final picked = await FilePickerService.pickFiles(
      category: chosenCategory,
      allowMultiple: true,
    );

    if (picked.isNotEmpty && mounted) {
      setState(() {
        for (final item in picked) {
          if (!_isFileSelected(item)) {
            _selectedFiles.add(item);
          }
        }
      });
    }
  }

  void _removeFile(int index) {
    setState(() {
      _selectedFiles.removeAt(index);
    });
  }

  void _clearAllFiles() {
    setState(() {
      _selectedFiles.clear();
    });
  }

  int get _totalSize => _selectedFiles.fold(0, (sum, item) => sum + item.size);

  Future<void> _createTransferSession() async {
    if (_selectedFiles.isEmpty || _isCreatingSession) return;

    // Close any active Receive session before starting Send signaling.
    widget.onSessionStarting?.call();
    final gen = ++_sessionGeneration;

    setState(() {
      _isCreatingSession = true;
    });

    try {
      final isZip = _selectedFiles.length > 1;
      final originalName = isZip
          ? 'DropLink-Transfer-${_selectedFiles.length}-Files.zip'
          : _selectedFiles.first.name;
      final mimeType = isZip ? 'application/zip' : 'application/octet-stream';

      final session = await _apiService.initiateP2PTransfer(
        originalName: originalName,
        size: _totalSize,
        mimeType: mimeType,
        senderName: _deviceName,
        receiverLimitEnabled: _limitMaxReceivers,
        receiverLimit: _limitMaxReceivers ? _maxReceivers : 1,
        maxDownloads: _limitMaxReceivers ? _maxReceivers : 1,
        transferType: isZip ? 'zip' : 'single',
      );

      if (!mounted || gen != _sessionGeneration) return;
      await _setupSenderSignaling(session, gen);
      if (!mounted || gen != _sessionGeneration) return;

      setState(() {
        _activeSession = session;
        _isCreatingSession = false;
        _connectionState = TransferConnectionState.waitingForPeer;
        _statusMessage = 'Waiting for receiver to connect...';
        _transferProgress = 0.0;
        _currentTransferringFile = '';
        _expectedPairingCode = null;
        _pendingReceiverSocketId = null;
        _pairingError = null;
      });
    } catch (e) {
      if (!mounted || gen != _sessionGeneration) return;
      setState(() {
        _isCreatingSession = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create session: $e'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _setupSenderSignaling(P2PSessionResult session, int gen) async {
    final socketService = SocketService.instance;
    await socketService.ensureConnected();
    if (!mounted || gen != _sessionGeneration) return;
    final socket = socketService.socket;
    final roomKey = 'transfer:${session.shareId}';

    _detachSocketListeners();
    socketService.joinTransferRoom(roomKey);

    socket.on('pairing-required', (raw) {
      if (raw is! Map || !mounted) return;
      final data = Map<String, dynamic>.from(raw);
      final receiverSocketId = data['senderSocketId']?.toString();
      if (receiverSocketId == null) return;

      if (_limitMaxReceivers && _peers.length >= _maxReceivers) {
        return;
      }

      final receiverName = data['receiverName']?.toString() ?? 'Receiver';
      final code = data['verificationCode']?.toString();

      if (_autoVerify) {
        socketService.sendPairingVerified(
          roomKey: roomKey,
          targetSocketId: receiverSocketId,
        );
        setState(() {
          _connectionState = TransferConnectionState.connecting;
          _statusMessage = "Auto-verified '$receiverName'. Establishing P2P...";
        });
      } else if (code != null) {
        setState(() {
          _expectedPairingCode = code;
          _pendingReceiverSocketId = receiverSocketId;
          _pendingReceiverName = receiverName;
          _pairingError = null;
          _pairingCodeController.clear();
          _connectionState = TransferConnectionState.connecting;
          _statusMessage = "Enter 4-digit pairing code shown on '$receiverName'";
        });
      }
    });

    socket.on('webrtc-offer', (raw) async {
      if (raw is! Map || !mounted) return;
      final data = Map<String, dynamic>.from(raw);
      final receiverSocketId = data['senderSocketId']?.toString();
      final offerRaw = data['offer'];
      if (receiverSocketId == null || offerRaw is! Map) return;

      if (_limitMaxReceivers &&
          !_peers.containsKey(receiverSocketId) &&
          _peers.length >= _maxReceivers) {
        return;
      }

      try {
        final peer = await _getOrCreateSenderPeer(receiverSocketId, roomKey);
        await peer.setRemoteDescriptionMap(Map<String, dynamic>.from(offerRaw));
        final answer = await peer.createAnswerMap();
        socketService.sendAnswer(
          roomKey: roomKey,
          targetSocketId: receiverSocketId,
          answer: answer,
        );
        if (mounted) {
          setState(() {
            _connectionState = TransferConnectionState.connecting;
            _statusMessage = 'Connecting to receiver via WebRTC...';
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _connectionState = TransferConnectionState.failed;
            _statusMessage = 'WebRTC handshake failed: $e';
          });
        }
      }
    });

    socket.on('webrtc-answer', (raw) async {
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);
      final receiverSocketId = data['senderSocketId']?.toString();
      final answerRaw = data['answer'];
      if (receiverSocketId == null || answerRaw is! Map) return;
      final peer = _peers[receiverSocketId];
      if (peer != null) {
        await peer.setRemoteDescriptionMap(Map<String, dynamic>.from(answerRaw));
      }
    });

    socket.on('webrtc-ice-candidate', (raw) async {
      if (raw is! Map) return;
      final data = Map<String, dynamic>.from(raw);
      final receiverSocketId = data['senderSocketId']?.toString();
      final candRaw = data['candidate'];
      if (receiverSocketId == null || candRaw is! Map) return;
      final peer = _peers[receiverSocketId];
      if (peer != null) {
        await peer.addIceCandidateMap(Map<String, dynamic>.from(candRaw));
      }
    });
  }

  Future<WebRtcService> _getOrCreateSenderPeer(
    String receiverSocketId,
    String roomKey,
  ) async {
    final existing = _peers[receiverSocketId];
    if (existing != null) return existing;

    final rtc = WebRtcService(apiService: _apiService);
    _peers[receiverSocketId] = rtc;

    await rtc.initializePeerConnection(
      onIceCandidate: (candidate) {
        SocketService.instance.sendIceCandidate(
          roomKey: roomKey,
          targetSocketId: receiverSocketId,
          candidate: {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        );
      },
      onDataChannel: (channel) {
        channel.onDataChannelState = (state) async {
          if (state.toString().contains('Open')) {
            if (mounted) {
              setState(() {
                _connectionState = TransferConnectionState.transferring;
                _statusMessage = 'Streaming files directly via WebRTC P2P...';
              });
            }
            try {
              await rtc.sendFiles(
                _selectedFiles,
                onProgress: (info, fileIdx, totalFiles) {
                  if (!mounted) return;
                  final overall = (fileIdx + info.progress) / totalFiles;
                  setState(() {
                    _transferProgress = overall;
                    _currentTransferringFile = info.fileName;
                    _transferSpeed = info.speedFormatted;
                    _transferEta = info.etaFormatted;
                  });
                },
              );
              if (mounted) {
                setState(() {
                  _transferProgress = 1.0;
                  _connectionState = TransferConnectionState.completed;
                  _statusMessage = 'All files transferred successfully!';
                });
              }
            } catch (e) {
              if (mounted) {
                setState(() {
                  _connectionState = TransferConnectionState.failed;
                  _statusMessage = 'P2P transfer interrupted. Cloud Fallback is available.';
                });
              }
            }
          }
        };
      },
      onConnectionStateChange: (state) {
        if (!mounted) return;
        if (state.toString().contains('Failed') || state.toString().contains('Disconnected')) {
          setState(() {
            if (_connectionState != TransferConnectionState.completed) {
              _connectionState = TransferConnectionState.failed;
              _statusMessage = 'Direct P2P connection failed. Cloud Fallback is available.';
            }
          });
        }
      },
    );

    return rtc;
  }

  void _verifyManualPairingCode() {
    final entered = _pairingCodeController.text.trim();
    if (entered != _expectedPairingCode || _pendingReceiverSocketId == null || _activeSession == null) {
      setState(() {
        _pairingError = 'Incorrect code. Please check the receiver screen.';
      });
      return;
    }

    final roomKey = 'transfer:${_activeSession!.shareId}';
    SocketService.instance.sendPairingVerified(
      roomKey: roomKey,
      targetSocketId: _pendingReceiverSocketId,
    );

    setState(() {
      _pairingError = null;
      _expectedPairingCode = null;
      _connectionState = TransferConnectionState.connecting;
      _statusMessage = 'Receiver verified! Establishing WebRTC connection...';
    });
  }

  Future<void> _triggerCloudFallbackUpload() async {
    if (_selectedFiles.isEmpty || _isCloudUploading) return;
    setState(() {
      _isCloudUploading = true;
      _statusMessage = 'Uploading files to Cloud Fallback...';
    });

    try {
      final result = await _apiService.uploadCloudFallback(
        files: _selectedFiles,
        receiverLimitEnabled: _limitMaxReceivers,
        receiverLimit: _maxReceivers,
      );
      if (!mounted) return;
      _cleanupActiveSessionConnections();
      setState(() {
        _activeSession = result;
        _isCloudUploading = false;
        _connectionState = TransferConnectionState.completed;
        _statusMessage = 'Cloud Fallback ready! Share the new ID or link below.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCloudUploading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cloud upload failed: $e'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _detachSocketListeners() {
    final socket = SocketService.instance.activeSocket;
    if (socket == null) return;
    socket.off('pairing-required');
    socket.off('webrtc-offer');
    socket.off('webrtc-answer');
    socket.off('webrtc-ice-candidate');
  }

  void _cleanupActiveSessionConnections() {
    _detachSocketListeners();
    if (_activeSession != null) {
      SocketService.instance.leaveTransferRoom('transfer:${_activeSession!.shareId}');
    }
    for (final peer in _peers.values) {
      peer.dispose();
    }
    _peers.clear();
  }

  void _exitActiveSession() {
    _sessionGeneration++;
    final token = _activeSession?.token ?? '';
    _cleanupActiveSessionConnections();
    setState(() {
      _activeSession = null;
      _isCreatingSession = false;
      _connectionState = TransferConnectionState.idle;
      _expectedPairingCode = null;
      _pendingReceiverSocketId = null;
      _pairingError = null;
      _transferProgress = 0.0;
    });
    if (token.isNotEmpty) {
      _apiService.deleteTransfer(token).catchError((_) {});
    }
  }

  void _copyShareLink() {
    final session = _activeSession;
    if (session == null) return;
    Clipboard.setData(ClipboardData(text: session.shareUrl));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Share link copied to clipboard!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (widget.isMaintenanceBlocked) {
      return MaintenanceBanner(
        modeLabel: 'Send Files',
        message: widget.maintenanceMessage,
        onGoHome: widget.onNavigateHome,
      );
    }

    if (_activeSession != null) {
      return _buildActiveSessionView(isDark);
    }

    return Stack(
      children: [
        SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: _buildSenderDeviceHeader(isDark),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildCategoryChipsRow(isDark),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _buildDeviceFilesBrowser(isDark),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 14,
          right: 14,
          bottom: MediaQuery.paddingOf(context).bottom + 8,
          child: _buildFloatingBottomDock(isDark),
        ),
      ],
    );
  }

  Widget _buildSenderDeviceHeader(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.phone_android_rounded,
              color: AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sender Device',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                ),
                Text(
                  _deviceName,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: _editDeviceName,
            icon: const Icon(Icons.edit_rounded, size: 16),
            label: const Text('Edit'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingBottomDock(bool isDark) {
    final hasSelection = _selectedFiles.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkCard.withValues(alpha: 0.96)
            : Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSessionOptionsCard(isDark),
          const SizedBox(height: 8),
          Row(
            children: [
              // Circular selected counter button (Image 3 style)
              GestureDetector(
                key: const Key('selected_count_button'),
                onTap: _openSelectedFilesOverlay,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: hasSelection
                        ? AppColors.primary
                        : (isDark ? const Color(0xFF283244) : const Color(0xFFE2E8F0)),
                    shape: BoxShape.circle,
                    boxShadow: hasSelection
                        ? [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    '${_selectedFiles.length}',
                    style: TextStyle(
                      color: hasSelection
                          ? Colors.white
                          : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Attached full-width pill Create Transfer Session button
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: (_selectedFiles.isEmpty || _isCreatingSession)
                        ? null
                        : _createTransferSession,
                    icon: _isCreatingSession
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      _isCreatingSession
                          ? 'Creating Session...'
                          : 'Create Transfer Session',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      disabledBackgroundColor: isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFCBD5E1),
                      disabledForegroundColor: isDark
                          ? AppColors.darkTextMuted
                          : const Color(0xFF64748B),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSessionOptionsCard(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            child: Row(
              children: [
                const Icon(Icons.group_outlined, size: 15, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LIMIT MAX RECEIVERS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                        ),
                      ),
                      Text(
                        _limitMaxReceivers ? 'Max $_maxReceivers user(s)' : 'Unlimited',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_limitMaxReceivers) ...[
                  _buildStepperBtn(
                    icon: Icons.remove_rounded,
                    onTap: _maxReceivers > 1
                        ? () => setState(() => _maxReceivers--)
                        : null,
                    isDark: isDark,
                  ),
                  Container(
                    width: 26,
                    alignment: Alignment.center,
                    child: Text(
                      '$_maxReceivers',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                  ),
                  _buildStepperBtn(
                    icon: Icons.add_rounded,
                    onTap: _maxReceivers < 20
                        ? () => setState(() => _maxReceivers++)
                        : null,
                    isDark: isDark,
                  ),
                  const SizedBox(width: 4),
                ],
                SizedBox(
                  height: 28,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Switch(
                      value: _limitMaxReceivers,
                      activeTrackColor: AppColors.primary,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) => setState(() => _limitMaxReceivers = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            child: Row(
              children: [
                const Icon(Icons.verified_user_outlined, size: 15, color: AppColors.successDark),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AUTO-VERIFY RECEIVER',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                        ),
                      ),
                      Text(
                        'Auto-approve connected receivers',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 28,
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: Switch(
                      value: _autoVerify,
                      activeTrackColor: AppColors.success,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) => setState(() => _autoVerify = v),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepperBtn({
    required IconData icon,
    required VoidCallback? onTap,
    required bool isDark,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Icon(
          icon,
          size: 14,
          color: onTap == null
              ? AppColors.lightTextMuted.withValues(alpha: 0.4)
              : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
        ),
      ),
    );
  }

  Future<void> _openSelectedFilesOverlay() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Selected Files',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, _, _) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: GestureDetector(
                onTap: () => Navigator.of(dialogContext).pop(),
                behavior: HitTestBehavior.opaque,
                child: Center(
                  child: GestureDetector(
                    onTap: () {}, // Prevent backdrop tap from dismissing card interior
                    child: Material(
                      color: Colors.transparent,
                      child: Container(
                        width: MediaQuery.sizeOf(ctx).width - 32,
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(ctx).height * 0.62,
                        ),
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkCard : Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.22),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: AppColors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '${_selectedFiles.length}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Selected Files (${_selectedFiles.length})',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: isDark
                                              ? AppColors.darkTextPrimary
                                              : AppColors.lightTextPrimary,
                                        ),
                                      ),
                                      Text(
                                        FileUtils.formatBytes(_totalSize),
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
                                if (_selectedFiles.isNotEmpty)
                                  TextButton(
                                    onPressed: () {
                                      _clearAllFiles();
                                      setModalState(() {});
                                    },
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.danger,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    child: const Text('Clear All', style: TextStyle(fontSize: 12)),
                                  ),
                                IconButton(
                                  onPressed: () => Navigator.of(dialogContext).pop(),
                                  icon: const Icon(Icons.close_rounded),
                                  tooltip: 'Close',
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                            if (_selectedFiles.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
                                child: Column(
                                  children: [
                                    Icon(
                                      Icons.folder_open_rounded,
                                      size: 40,
                                      color: isDark
                                          ? AppColors.darkTextMuted
                                          : AppColors.lightTextMuted,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No files selected yet.\nTap files or photos in the list to add.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: isDark
                                            ? AppColors.darkTextMuted
                                            : AppColors.lightTextMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Flexible(
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: _selectedFiles.length,
                                  separatorBuilder: (_, _) => const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final item = _selectedFiles[index];
                                    final itemColor = FileUtils.getFileColor(item.name);
                                    final cat =
                                        FileUtils.getCategoryFromExtension(item.extension);
                                    final isImage =
                                        cat == FileCategory.images && item.path != null;

                                    return ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      leading: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: SizedBox(
                                          width: 40,
                                          height: 40,
                                          child: (isImage ||
                                                      cat == FileCategory.videos) &&
                                                  item.path != null
                                              ? _MediaThumbnailView(
                                                  path: item.path!,
                                                  isVideo: cat == FileCategory.videos,
                                                  isDark: isDark,
                                                )
                                              : cat == FileCategory.apps
                                                  ? _buildAppOrPackageLeading(item, isDark)
                                                  : Container(
                                                      color: itemColor.withValues(alpha: 0.12),
                                                      child: Icon(
                                                        FileUtils.getFileIcon(item.name),
                                                        color: itemColor,
                                                        size: 20,
                                                      ),
                                                    ),
                                        ),
                                      ),
                                      title: Text(
                                        item.name,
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
                                      subtitle: Text(
                                        FileUtils.formatBytes(item.size),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isDark
                                              ? AppColors.darkTextMuted
                                              : AppColors.lightTextMuted,
                                        ),
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: AppColors.danger,
                                        ),
                                        onPressed: () {
                                          _removeFile(index);
                                          setModalState(() {});
                                        },
                                      ),
                                    );
                                  },
                                ),
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () async {
                                      await _pickFiles();
                                      setModalState(() {});
                                    },
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text('Browse Files'),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                                if (_selectedFiles.isNotEmpty) ...[
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        Navigator.of(dialogContext).pop();
                                        _createTransferSession();
                                      },
                                      icon: const Icon(Icons.send_rounded, size: 16),
                                      label: const Text('Start Session'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppColors.primary,
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildActiveSessionView(bool isDark) {
    final session = _activeSession!;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top-left Back Button
            Row(
              children: [
                TextButton.icon(
                  onPressed: _exitActiveSession,
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  label: const Text(
                    'Back',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                ),
                const Spacer(),
                StatusBadge(state: _connectionState),
              ],
            ),
            const SizedBox(height: 8),

            // WebRTC Direct Transfer Status Banner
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
                children: [
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.wifi_tethering_rounded, size: 16, color: AppColors.primary),
                      SizedBox(width: 6),
                      Text(
                        'WEBRTC DIRECT TRANSFER STATUS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _statusMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  if (_connectionState == TransferConnectionState.failed) ...[
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: _isCloudUploading ? null : _triggerCloudFallbackUpload,
                      icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                      label: Text(_isCloudUploading ? 'Uploading...' : 'Use Cloud Fallback'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.warning,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Manual 4-Digit Pairing Prompt (when Auto-Verify is OFF)
            if (_expectedPairingCode != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF172554) : AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "Verify Receiver '${_pendingReceiverName ?? 'Receiver'}'",
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Enter the 4-digit pairing code shown on the receiver device:',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _pairingCodeController,
                            keyboardType: TextInputType.number,
                            maxLength: 4,
                            decoration: const InputDecoration(
                              hintText: '4-digit code',
                              counterText: '',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: _verifyManualPairingCode,
                          child: const Text('Verify'),
                        ),
                      ],
                    ),
                    if (_pairingError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _pairingError!,
                        style: const TextStyle(fontSize: 12, color: AppColors.danger),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Transfer Progress Card
            if (_connectionState == TransferConnectionState.transferring ||
                _connectionState == TransferConnectionState.completed) ...[
              TransferProgressCard(
                progress: _transferProgress,
                fileName: _currentTransferringFile.isNotEmpty
                    ? _currentTransferringFile
                    : _selectedFiles.first.name,
                speed: _transferSpeed,
                eta: _transferEta,
                statusText: _connectionState == TransferConnectionState.completed
                    ? 'Transfer complete'
                    : 'Sending file...',
              ),
              const SizedBox(height: 12),
            ],

            // Shared Files Summary Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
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
                        'SHARED FILES (${_selectedFiles.length})',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Ready to Stream',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ..._selectedFiles.take(5).map(
                        (f) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Icon(
                                FileUtils.getFileIcon(f.name),
                                size: 16,
                                color: FileUtils.getFileColor(f.name),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                FileUtils.formatBytes(f.size),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  if (_selectedFiles.length > 5)
                    Text(
                      '+ ${_selectedFiles.length - 5} more file(s)',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Receiver Limit & Auto-Verify Summary Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Max Receivers Limit:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        _limitMaxReceivers ? '$_maxReceivers User(s)' : 'Unlimited',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Auto-Verify:',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        _autoVerify ? 'ON (Automatic)' : 'OFF (4-Digit Code)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _autoVerify ? AppColors.successDark : AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 9-Digit Share ID Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    '9-DIGIT SHARE ID',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    session.formattedShareId,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 4,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Direct Share Link Card (https://droplink-indol.vercel.app/receive?code=...)
            Text(
              'DIRECT SHARE LINK',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
              ),
            ),
            const SizedBox(height: 6),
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
                  ElevatedButton(
                    onPressed: _copyShareLink,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      minimumSize: Size.zero,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Copy', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: () => DeviceFilesService.shareText(
                      text: session.shareUrl,
                      subject: 'DropLink Transfer (${session.shareId})',
                    ),
                    icon: const Icon(Icons.share_rounded, color: AppColors.primary),
                    tooltip: 'Share Link',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // QR Code Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'SCAN QR CODE TO CONNECT',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: QrImageView(
                      data: session.shareUrl,
                      version: QrVersions.auto,
                      size: 190,
                      backgroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Opens DropLink app if installed, or DropLink Web if not.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryChipsRow(bool isDark) {
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                _buildQuickCategoryChip(FileCategory.documents),
                const SizedBox(width: 8),
                _buildQuickCategoryChip(FileCategory.images),
                const SizedBox(width: 8),
                _buildQuickCategoryChip(FileCategory.videos),
                const SizedBox(width: 8),
                _buildQuickCategoryChip(FileCategory.music),
                const SizedBox(width: 8),
                _buildQuickCategoryChip(FileCategory.apps),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          onPressed: () => _pickFiles(),
          icon: const Icon(Icons.folder_open_rounded, size: 20, color: AppColors.primary),
          tooltip: 'Browse System Files',
          style: IconButton.styleFrom(
            backgroundColor: isDark ? AppColors.darkCard : Colors.white,
            side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickCategoryChip(FileCategory category) {
    final color = FileUtils.getCategoryColor(category);
    final icon = FileUtils.getCategoryIcon(category);
    final label = FileUtils.getCategoryLabel(category);
    final isSelected = _activeBrowseCategory == category;

    return ActionChip(
      onPressed: () {
        if (_hasFilesPermission) {
          _loadCategoryFiles(category);
        } else {
          setState(() => _activeBrowseCategory = category);
          _requestFilesPermission();
        }
      },
      avatar: Icon(
        icon,
        size: 16,
        color: isSelected ? Colors.white : color,
      ),
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: isSelected ? Colors.white : color,
        ),
      ),
      backgroundColor: isSelected ? color : color.withValues(alpha: 0.08),
      side: BorderSide(
        color: isSelected ? color : color.withValues(alpha: 0.25),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  Widget _buildDeviceFilesBrowser(bool isDark) {
    final categoryColor = FileUtils.getCategoryColor(_activeBrowseCategory);
    final categoryLabel = FileUtils.getCategoryLabel(_activeBrowseCategory);
    final bottomClearance = MediaQuery.paddingOf(context).bottom + 185;

    if (!_hasFilesPermission) {
      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.only(bottom: bottomClearance),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            children: [
              Icon(
                Icons.folder_open_rounded,
                size: 34,
                color: categoryColor,
              ),
              const SizedBox(height: 10),
              Text(
                'Files Permission Required',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Allow access to browse Documents, Images, Videos, Music, and Apps directly below.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _requestFilesPermission,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: const Text('Allow Files Permission'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_isLoadingDeviceFiles) {
      return Align(
        alignment: Alignment.topCenter,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 28),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: const Center(
            heightFactor: 1,
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

    final isAppsCategory = _activeBrowseCategory == FileCategory.apps;
    final activeAppsSub = _activeAppsSubsection ?? _AppsSubsection.installedApps;
    final installedApps = isAppsCategory
        ? _deviceFiles.where((f) => f.isInstalledApp).toList()
        : const <FileItemModel>[];
    final packages = isAppsCategory
        ? _deviceFiles.where((f) => !f.isInstalledApp).toList()
        : const <FileItemModel>[];
    final displayedFiles = isAppsCategory
        ? (activeAppsSub == _AppsSubsection.installedApps
            ? installedApps
            : packages)
        : _deviceFiles;

    if (!isAppsCategory && _deviceFiles.isEmpty) {
      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.only(bottom: bottomClearance),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkCard : Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            children: [
              Icon(
                FileUtils.getCategoryIcon(_activeBrowseCategory),
                size: 32,
                color: categoryColor.withValues(alpha: 0.7),
              ),
              const SizedBox(height: 8),
              Text(
                'No $categoryLabel found on device',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => _pickFiles(_activeBrowseCategory),
                icon: const Icon(Icons.folder_rounded, size: 18),
                label: const Text('Browse with System Picker'),
              ),
            ],
          ),
        ),
      );
    }

    final isMediaGrid = _activeBrowseCategory == FileCategory.images ||
        _activeBrowseCategory == FileCategory.videos;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(17)),
        child: CustomScrollView(
          key: PageStorageKey<String>(
            isAppsCategory
                ? '${_activeBrowseCategory.name}_${activeAppsSub.name}'
                : _activeBrowseCategory.name,
          ),
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isAppsCategory
                              ? 'Apps & Packages (${_deviceFiles.length})'
                              : '$categoryLabel (${_deviceFiles.length})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? AppColors.darkTextPrimary
                                : AppColors.lightTextPrimary,
                          ),
                        ),
                        IconButton(
                          onPressed: () => _loadCategoryFiles(
                            _activeBrowseCategory,
                            forceRefresh: true,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          tooltip: 'Refresh',
                        ),
                      ],
                    ),
                  ),
                  if (isAppsCategory)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkSurface : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildAppsSubsectionTab(
                                label: 'Installed Apps (${installedApps.length})',
                                icon: Icons.apps_rounded,
                                selected: activeAppsSub == _AppsSubsection.installedApps,
                                onTap: () => setState(
                                  () => _activeAppsSubsection = _AppsSubsection.installedApps,
                                ),
                                isDark: isDark,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _buildAppsSubsectionTab(
                                label: 'Packages (${packages.length})',
                                icon: Icons.inventory_2_rounded,
                                selected: activeAppsSub == _AppsSubsection.packages,
                                onTap: () => setState(
                                  () => _activeAppsSubsection = _AppsSubsection.packages,
                                ),
                                isDark: isDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const Divider(height: 1),
                ],
              ),
            ),
            if (isAppsCategory && displayedFiles.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                  child: Column(
                    children: [
                      Icon(
                        activeAppsSub == _AppsSubsection.installedApps
                            ? Icons.apps_rounded
                            : Icons.inventory_2_rounded,
                        size: 32,
                        color: categoryColor.withValues(alpha: 0.7),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        activeAppsSub == _AppsSubsection.installedApps
                            ? 'No Installed Apps found on device'
                            : 'No Packages (.apk, .msi, .exe) found in Downloads or Documents',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                        ),
                      ),
                      if (activeAppsSub == _AppsSubsection.packages) ...[
                        const SizedBox(height: 6),
                        TextButton.icon(
                          onPressed: () => _pickFiles(FileCategory.apps),
                          icon: const Icon(Icons.folder_rounded, size: 18),
                          label: const Text('Browse Package File'),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else if (isMediaGrid)
              SliverPadding(
                padding: const EdgeInsets.all(8),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    childAspectRatio: 1,
                  ),
                  itemCount: displayedFiles.length,
                  itemBuilder: (context, index) {
                    return _buildMediaGridTile(displayedFiles[index], isDark);
                  },
                ),
              )
            else
              SliverList.separated(
                itemCount: displayedFiles.length,
                separatorBuilder: (_, _) => const Divider(height: 1, indent: 60),
                itemBuilder: (context, index) {
                  final item = displayedFiles[index];
                  final selected = _isFileSelected(item);

                  return Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      onTap: () => _toggleDeviceFile(item),
                      dense: true,
                      leading: isAppsCategory
                          ? _buildAppOrPackageLeading(item, isDark)
                          : Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: FileUtils.getFileColor(item.name).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                FileUtils.getFileIcon(item.name),
                                color: FileUtils.getFileColor(item.name),
                                size: 20,
                              ),
                            ),
                      title: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? AppColors.darkTextPrimary
                              : AppColors.lightTextPrimary,
                        ),
                      ),
                      subtitle: Text(
                        isAppsCategory && !item.isInstalledApp
                            ? '${FileUtils.formatBytes(item.size)} • ${(item.extension ?? '').toUpperCase()} Package'
                            : FileUtils.formatBytes(item.size),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark
                              ? AppColors.darkTextMuted
                              : AppColors.lightTextMuted,
                        ),
                      ),
                      trailing: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: selected ? AppColors.primary : AppColors.lightTextMuted,
                        size: 22,
                      ),
                    ),
                  );
                },
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: bottomClearance),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaGridTile(FileItemModel item, bool isDark) {
    final selected = _isFileSelected(item);
    final isVideo = _activeBrowseCategory == FileCategory.videos;
    final path = item.path;

    return GestureDetector(
      onTap: () => _toggleDeviceFile(item),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : Colors.transparent,
            width: selected ? 2.5 : 0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(selected ? 9.5 : 12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (path != null)
                _MediaThumbnailView(
                  path: path,
                  isVideo: isVideo,
                  isDark: isDark,
                )
              else
                Container(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                  child: Icon(
                    isVideo ? Icons.videocam_rounded : Icons.image_rounded,
                    color: AppColors.lightTextMuted,
                  ),
                ),

              if (isVideo)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                  ),
                ),

              if (selected)
                Container(
                  color: AppColors.primary.withValues(alpha: 0.2),
                ),

              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.primary
                        : Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 15,
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MediaThumbnailView extends StatefulWidget {
  final String path;
  final bool isVideo;
  final bool isDark;

  const _MediaThumbnailView({
    required this.path,
    required this.isVideo,
    required this.isDark,
  });

  @override
  State<_MediaThumbnailView> createState() => _MediaThumbnailViewState();
}

class _MediaThumbnailViewState extends State<_MediaThumbnailView> {
  String? _thumbPath;

  @override
  void initState() {
    super.initState();
    _thumbPath = DeviceFilesService.getCachedThumbnailPath(widget.path);
    if (_thumbPath == null) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant _MediaThumbnailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.isVideo != widget.isVideo) {
      _thumbPath = DeviceFilesService.getCachedThumbnailPath(widget.path);
      if (_thumbPath == null) {
        _load();
      }
    }
  }

  Future<void> _load() async {
    final loaded = await DeviceFilesService.getMediaThumbnailPath(
      widget.path,
      isVideo: widget.isVideo,
    );
    if (mounted && loaded != null) {
      setState(() => _thumbPath = loaded);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_thumbPath != null) {
      return Image.file(
        File(_thumbPath!),
        fit: BoxFit.cover,
        cacheWidth: 240,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _buildPlaceholder(),
      );
    }
    return _buildPlaceholder();
  }

  Widget _buildPlaceholder() {
    return Container(
      color: widget.isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
      child: Center(
        child: Icon(
          widget.isVideo ? Icons.videocam_rounded : Icons.image_rounded,
          color: widget.isVideo ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
          size: 26,
        ),
      ),
    );
  }
}

Widget _buildAppsSubsectionTab({
  required String label,
  required IconData icon,
  required bool selected,
  required VoidCallback onTap,
  required bool isDark,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(9),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: selected
            ? const Color(0xFF14B8A6)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 14,
            color: selected
                ? Colors.white
                : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected
                    ? Colors.white
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _buildAppOrPackageLeading(FileItemModel item, bool isDark) {
  final ext = (item.extension ?? '').toLowerCase();
  if (item.isInstalledApp || ext == 'apk') {
    return _AppIconView(
      packageName: item.packageName,
      path: item.path,
      extension: ext,
      isDark: isDark,
    );
  }
  return _PackageExtBadge(extension: ext, isDark: isDark);
}

class _PackageExtBadge extends StatelessWidget {
  final String extension;
  final bool isDark;

  const _PackageExtBadge({
    required this.extension,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final badgeText = extension.isEmpty ? 'PKG' : extension.toUpperCase();
    final Color badgeColor;
    switch (extension) {
      case 'exe':
        badgeColor = const Color(0xFF2563EB);
        break;
      case 'msi':
      case 'msix':
        badgeColor = const Color(0xFF7C3AED);
        break;
      case 'dmg':
      case 'pkg':
        badgeColor = const Color(0xFF475569);
        break;
      default:
        badgeColor = const Color(0xFF0D9488);
        break;
    }

    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: badgeColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.install_desktop_rounded, color: badgeColor, size: 16),
          Text(
            badgeText.length > 4 ? badgeText.substring(0, 4) : badgeText,
            style: TextStyle(
              fontSize: 7.5,
              fontWeight: FontWeight.w900,
              color: badgeColor,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppIconView extends StatefulWidget {
  final String? packageName;
  final String? path;
  final String extension;
  final bool isDark;

  const _AppIconView({
    required this.packageName,
    required this.path,
    required this.extension,
    required this.isDark,
  });

  @override
  State<_AppIconView> createState() => _AppIconViewState();
}

class _AppIconViewState extends State<_AppIconView> {
  String? _iconPath;

  String get _cacheKey =>
      (widget.packageName != null && widget.packageName!.isNotEmpty)
          ? widget.packageName!
          : (widget.path ?? '');

  @override
  void initState() {
    super.initState();
    _iconPath = _cacheKey.isNotEmpty
        ? DeviceFilesService.getCachedAppIconPath(_cacheKey)
        : null;
    if (_iconPath == null && _cacheKey.isNotEmpty) {
      _loadIcon();
    }
  }

  @override
  void didUpdateWidget(covariant _AppIconView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packageName != widget.packageName || oldWidget.path != widget.path) {
      _iconPath = _cacheKey.isNotEmpty
          ? DeviceFilesService.getCachedAppIconPath(_cacheKey)
          : null;
      if (_iconPath == null && _cacheKey.isNotEmpty) {
        _loadIcon();
      }
    }
  }

  Future<void> _loadIcon() async {
    final loaded = await DeviceFilesService.getAppIconPath(
      packageName: widget.packageName,
      path: widget.path,
    );
    if (mounted && loaded != null) {
      setState(() => _iconPath = loaded);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_iconPath != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(_iconPath!),
          width: 38,
          height: 38,
          fit: BoxFit.cover,
          cacheWidth: 96,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _fallback(),
        ),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFF14B8A6).withValues(alpha: widget.isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.apps_rounded,
        color: Color(0xFF14B8A6),
        size: 20,
      ),
    );
  }
}
