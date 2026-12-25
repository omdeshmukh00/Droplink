import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/file_utils.dart';
import '../../models/history_record_model.dart';
import '../../services/device_files_service.dart';
import '../../services/local_storage_service.dart';
import '../../widgets/empty_state_view.dart';

class BulkHistoryTab extends StatefulWidget {
  const BulkHistoryTab({super.key});

  @override
  State<BulkHistoryTab> createState() => _BulkHistoryTabState();
}

class _BulkHistoryTabState extends State<BulkHistoryTab> {
  List<HistoryRecordModel> _records = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    LocalStorageService.historyVersion.addListener(_onHistoryChanged);
    _loadHistory();
  }

  @override
  void dispose() {
    LocalStorageService.historyVersion.removeListener(_onHistoryChanged);
    super.dispose();
  }

  void _onHistoryChanged() {
    if (mounted) {
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    if (_records.isEmpty) {
      setState(() => _isLoading = true);
    }
    final all = await LocalStorageService.getHistoryRecords();
    if (mounted) {
      setState(() {
        _records = all.where((r) => r.isBulk).toList();
        _isLoading = false;
      });
    }
  }

  Future<void> _openRecord(HistoryRecordModel record) async {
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

  Future<void> _deleteRecord(HistoryRecordModel record) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete File'),
        content: Text('Delete "${record.fileName}" from local bulk storage?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await LocalStorageService.deleteHistoryRecord(record.id);
      await _loadHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_records.isEmpty) {
      return const EmptyStateView(
        icon: Icons.folder_shared_rounded,
        title: 'No Bulk Files Saved',
        description:
            'Files received during bulk sessions are saved in Downloads/DropLink/Bulk/<session-date>/<participant>/. Tap any file to open.',
      );
    }

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _records.length,
      itemBuilder: (context, index) {
        final record = _records[index];
        final fileColor = FileUtils.getFileColor(record.fileName);
        final fileIcon = FileUtils.getFileIcon(record.fileName);
        final dateStr = DateFormat('yyyy-MM-dd • HH:mm').format(record.timestamp);

        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _openRecord(record),
            borderRadius: BorderRadius.circular(18),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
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
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.bulk.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(fileIcon, color: fileColor, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.bulkContainer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                record.participantName ?? 'Participant',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.bulk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (record.bulkCode != null) ...[
                              Flexible(
                                child: Text(
                                  'Session #${record.bulkCode}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text('•', style: TextStyle(color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              FileUtils.formatBytes(record.fileSize),
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dateStr,
                          style: TextStyle(
                            fontSize: 10,
                            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _deleteRecord(record),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                    tooltip: 'Delete File',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
