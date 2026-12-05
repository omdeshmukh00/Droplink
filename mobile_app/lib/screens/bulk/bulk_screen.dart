import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/network/socket_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_utils.dart';
import '../../models/file_item_model.dart';
import '../../services/file_picker_service.dart';
import '../../widgets/file_card.dart';
import '../../widgets/file_category_sheet.dart';

enum BulkMode {
  host,
  participant,
}

class BulkScreen extends StatefulWidget {
  const BulkScreen({super.key});

  @override
  State<BulkScreen> createState() => _BulkScreenState();
}

class _BulkScreenState extends State<BulkScreen> {
  BulkMode _mode = BulkMode.host;

  // Host state
  String? _hostSessionId;
  final List<String> _connectedParticipants = [];

  // Participant state
  final TextEditingController _bulkCodeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  bool _isJoined = false;
  final List<FileItemModel> _queuedFiles = [];

  @override
  void initState() {
    super.initState();
    _loadDefaultName();
  }

  Future<void> _loadDefaultName() async {
    final name = await DeviceUtils.getDeviceName();
    if (mounted && _nameController.text.isEmpty) {
      _nameController.text = name;
    }
  }

  @override
  void dispose() {
    _bulkCodeController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  // Host Actions
  void _createHostSession() {
    final randomCode = (Random().nextInt(900000) + 100000).toString();
    setState(() {
      _hostSessionId = randomCode;
      _connectedParticipants.clear();
    });

    SocketService.instance.registerBulkHost(randomCode);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Bulk session created! Code: $randomCode'),
        backgroundColor: AppColors.bulk,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _endHostSession() {
    if (_hostSessionId == null) return;
    SocketService.instance.endBulkSession(_hostSessionId!);
    setState(() {
      _hostSessionId = null;
      _connectedParticipants.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Bulk session ended'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // Participant Actions
  void _joinSession() {
    final code = _bulkCodeController.text.trim().toUpperCase();
    final name = _nameController.text.trim();

    if (code.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a bulk session code')),
      );
      return;
    }
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your display name')),
      );
      return;
    }

    final participantId = 'part_${DateTime.now().millisecondsSinceEpoch}';
    SocketService.instance.joinBulkSession(
      sessionId: code,
      displayName: name,
      participantId: participantId,
    );

    setState(() {
      _isJoined = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Joined bulk session $code as $name'),
        backgroundColor: AppColors.bulk,
        behavior: SnackBarBehavior.floating,
      ),
    );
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
                      onTap: () => setState(() => _mode = BulkMode.host),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: _mode == BulkMode.host
                              ? AppColors.bulk
                              : Colors.transparent,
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
                                  : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _mode = BulkMode.participant),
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
                                  : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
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

            // Mode Views
            if (_mode == BulkMode.host) _buildHostView(isDark) else _buildParticipantView(isDark),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildHostView(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Host Info Box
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
                    child: const Icon(
                      Icons.hub_rounded,
                      color: AppColors.bulk,
                      size: 24,
                    ),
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
              if (_hostSessionId == null)
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _createHostSession,
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: const Text('Create Bulk Session'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.bulk,
                    ),
                  ),
                )
              else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Session Code: $_hostSessionId',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.bulk,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _hostSessionId!));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Session code copied!')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18, color: AppColors.bulk),
                      tooltip: 'Copy Code',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _endHostSession,
                    icon: const Icon(Icons.stop_circle_outlined, size: 18, color: AppColors.danger),
                    label: const Text('End Bulk Session', style: TextStyle(color: AppColors.danger)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.danger),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Connected Participants Section
        Text(
          'Connected Participants (${_connectedParticipants.length})',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        const SizedBox(height: 10),
        if (_connectedParticipants.isEmpty)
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
                _hostSessionId == null
                    ? 'Create a session to allow participants to join'
                    : 'Waiting for participants to join with code $_hostSessionId...',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                ),
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _connectedParticipants.map((p) {
              return Chip(
                avatar: const Icon(Icons.person_rounded, size: 16, color: AppColors.bulk),
                label: Text(p),
                backgroundColor: AppColors.bulkContainer,
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildParticipantView(bool isDark) {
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
              Text(
                'Join Bulk Session',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _bulkCodeController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Session Code',
                  hintText: 'e.g. 583920',
                  prefixIcon: Icon(Icons.groups_rounded, color: AppColors.bulk),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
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
                  onPressed: _isJoined ? null : _joinSession,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.bulk,
                  ),
                  child: Text(_isJoined ? 'Connected to Session' : 'Join Session'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        if (_isJoined) ...[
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
                onPressed: _pickParticipantFiles,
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
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _queuedFiles.length,
              itemBuilder: (context, index) {
                return FileCard(
                  file: _queuedFiles[index],
                  onRemove: () => setState(() => _queuedFiles.removeAt(index)),
                );
              },
            ),
        ],
      ],
    );
  }
}
