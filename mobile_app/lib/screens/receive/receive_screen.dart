import 'package:flutter/material.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../models/transfer_state.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/transfer_progress_card.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  final TextEditingController _codeController = TextEditingController();
  TransferConnectionState _connectionState = TransferConnectionState.idle;
  String? _statusMessage;
  bool _isConnecting = false;

  // Transfer data
  double _transferProgress = 0.0;
  String _currentFileName = '';

  void updateTransferProgress(double progress, String fileName) {
    if (mounted) {
      setState(() {
        _transferProgress = progress;
        _currentFileName = fileName;
        _connectionState = TransferConnectionState.transferring;
      });
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _verifyAndConnect() {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid Share ID'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _isConnecting = true;
      _connectionState = TransferConnectionState.connecting;
      _statusMessage = 'Connecting to transfer room...';
    });

    // Connect via socket
    SocketService.instance.verifyShareId(code, (response) {
      if (!mounted) return;
      setState(() {
        _isConnecting = false;
        if (response['valid'] == true) {
          _connectionState = TransferConnectionState.connected;
          _statusMessage = 'Connected to sender! Waiting for file transfer...';
          SocketService.instance.joinTransferRoom(code);
        } else {
          _connectionState = TransferConnectionState.failed;
          _statusMessage = response['message']?.toString() ?? 'Invalid or expired Share ID';
        }
      });
    });
  }

  void _showQrScanNotice() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('QR Code scanner will activate camera in the direct transfer update.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Info Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0D2319) : AppColors.successLight,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: AppColors.success.withValues(alpha: 0.3),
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
                          color: AppColors.success.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.download_rounded,
                          color: AppColors.success,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Receive Files',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                              ),
                            ),
                            Text(
                              'Enter a 6-digit Share ID or scan a QR code',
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Connection Status',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      StatusBadge(state: _connectionState),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Share Code Input Card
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
                  Text(
                    'Enter Share ID',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _codeController,
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 4,
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g. 849201',
                      hintStyle: TextStyle(
                        fontSize: 18,
                        letterSpacing: 2,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                      prefixIcon: const Icon(Icons.key_rounded, color: AppColors.success),
                      suffixIcon: _codeController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _codeController.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isConnecting ? null : _verifyAndConnect,
                          icon: _isConnecting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.arrow_forward_rounded, size: 18),
                          label: Text(_isConnecting ? 'Connecting...' : 'Connect & Receive'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.success,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.outlined(
                        onPressed: _showQrScanNotice,
                        icon: const Icon(Icons.qr_code_scanner_rounded, color: AppColors.success),
                        tooltip: 'Scan QR Code',
                        style: IconButton.styleFrom(
                          side: const BorderSide(color: AppColors.success, width: 1.5),
                          padding: const EdgeInsets.all(14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Status message info box
            if (_statusMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: _connectionState == TransferConnectionState.failed
                      ? (isDark ? const Color(0xFF2E1215) : AppColors.dangerContainer)
                      : (isDark ? const Color(0xFF0F2B20) : AppColors.successContainer),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Icon(
                      _connectionState == TransferConnectionState.failed
                          ? Icons.error_outline_rounded
                          : Icons.info_outline_rounded,
                      size: 20,
                      color: _connectionState == TransferConnectionState.failed
                          ? AppColors.danger
                          : AppColors.successDark,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: _connectionState == TransferConnectionState.failed
                              ? AppColors.danger
                              : AppColors.successDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Transfer Progress Card (if transferring)
            if (_connectionState == TransferConnectionState.transferring) ...[
              TransferProgressCard(
                progress: _transferProgress,
                fileName: _currentFileName,
                speed: '1.8 MB/s',
                eta: '8s',
                statusText: 'Receiving file...',
              ),
              const SizedBox(height: 16),
            ],

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}
