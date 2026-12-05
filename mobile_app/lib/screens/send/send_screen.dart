import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_utils.dart';
import '../../core/utils/file_utils.dart';
import '../../models/file_item_model.dart';
import '../../models/transfer_state.dart';
import '../../services/file_picker_service.dart';
import '../../widgets/file_card.dart';
import '../../widgets/file_category_sheet.dart';
import '../../widgets/status_badge.dart';
import '../../widgets/transfer_progress_card.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key});

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  String _deviceName = 'Android Device';
  final List<FileItemModel> _selectedFiles = [];
  String? _shareId;
  TransferConnectionState _connectionState = TransferConnectionState.idle;
  double _transferProgress = 0.0;
  String _currentTransferringFile = '';

  void updateTransferProgress(double progress, String fileName) {
    if (mounted) {
      setState(() {
        _transferProgress = progress;
        _currentTransferringFile = fileName;
        _connectionState = TransferConnectionState.transferring;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _loadDeviceName();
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
          if (!_selectedFiles.any((f) => f.name == item.name && f.size == item.size)) {
            _selectedFiles.add(item);
          }
        }
      });
    }
  }

  void _removeFile(int index) {
    setState(() {
      _selectedFiles.removeAt(index);
      if (_selectedFiles.isEmpty) {
        _shareId = null;
        _connectionState = TransferConnectionState.idle;
      }
    });
  }

  void _clearAllFiles() {
    setState(() {
      _selectedFiles.clear();
      _shareId = null;
      _connectionState = TransferConnectionState.idle;
    });
  }

  void _generateShareSession() {
    if (_selectedFiles.isEmpty) return;

    final randomId = (Random().nextInt(900000) + 100000).toString();
    setState(() {
      _shareId = randomId;
      _connectionState = TransferConnectionState.waitingForPeer;
    });

    // Join Socket.IO transfer room
    SocketService.instance.joinTransferRoom(randomId);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Session created! Share ID: $randomId'),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _copyShareId() {
    if (_shareId == null) return;
    Clipboard.setData(ClipboardData(text: _shareId!));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Share ID copied to clipboard!'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  int get _totalSize => _selectedFiles.fold(0, (sum, item) => sum + item.size);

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
            // Sender Identity Header
            Container(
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
            ),
            const SizedBox(height: 16),

            // File Selection / Drop Area
            InkWell(
              onTap: () => _pickFiles(),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF111C30) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.cloud_upload_rounded,
                        color: AppColors.primary,
                        size: 30,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Select Files to Send',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Tap to pick Documents, Images, Videos, Apps, or Music',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: () => _pickFiles(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Choose Files'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Quick Category Filter Row
            SingleChildScrollView(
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
            const SizedBox(height: 18),

            // Selected Files List
            if (_selectedFiles.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Selected Files (${_selectedFiles.length}) • ${FileUtils.formatBytes(_totalSize)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: _clearAllFiles,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text('Clear All'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _selectedFiles.length,
                itemBuilder: (context, index) {
                  return FileCard(
                    file: _selectedFiles[index],
                    onRemove: () => _removeFile(index),
                  );
                },
              ),
              const SizedBox(height: 16),

              // Share ID & Session Creation Area
              if (_shareId == null)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _generateShareSession,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('Generate Share ID & Start Session'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                )
              else ...[
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkCard : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Session Share ID',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          StatusBadge(state: _connectionState),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF131D33) : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _shareId!,
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 6,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 14),
                            IconButton(
                              onPressed: _copyShareId,
                              icon: const Icon(Icons.copy_rounded, color: AppColors.primary),
                              tooltip: 'Copy Share ID',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Enter this code on the receiving device to connect directly via WebRTC.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
            ],

            // Transfer Progress UI (if transferring)
            if (_connectionState == TransferConnectionState.transferring) ...[
              TransferProgressCard(
                progress: _transferProgress,
                fileName: _currentTransferringFile,
                speed: '2.4 MB/s',
                eta: '12s',
              ),
              const SizedBox(height: 16),
            ],

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickCategoryChip(FileCategory category) {
    final color = FileUtils.getCategoryColor(category);
    final icon = FileUtils.getCategoryIcon(category);
    final label = FileUtils.getCategoryLabel(category);

    return ActionChip(
      onPressed: () => _pickFiles(category),
      avatar: Icon(icon, size: 16, color: color),
      label: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
      backgroundColor: color.withValues(alpha: 0.08),
      side: BorderSide(color: color.withValues(alpha: 0.2)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}
