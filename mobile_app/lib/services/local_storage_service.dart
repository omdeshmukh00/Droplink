import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/utils/file_utils.dart';
import '../models/history_record_model.dart';

class LocalStorageService {
  static const String _historyPrefKey = 'droplink_local_history';

  // Base directory on device
  static Future<Directory> _getBaseDirectory() async {
    Directory? baseDir;
    if (Platform.isAndroid) {
      baseDir = await getExternalStorageDirectory();
    }
    baseDir ??= await getApplicationDocumentsDirectory();
    return baseDir;
  }

  /// Get direct send/receive storage directory:
  /// DropLink/Sender-Receiver/
  static Future<Directory> getDirectStorageDirectory() async {
    final base = await _getBaseDirectory();
    final dir = Directory('${base.path}/DropLink/Sender-Receiver');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Get bulk storage directory:
  /// `DropLink/Bulk/<bulkCode>-<date>/<participant>/`
  static Future<Directory> getBulkStorageDirectory({
    required String bulkCode,
    required DateTime date,
    required String participant,
  }) async {
    final base = await _getBaseDirectory();
    final cleanCode = FileUtils.sanitizePathSegment(bulkCode);
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    final cleanParticipant = FileUtils.sanitizePathSegment(participant);

    final folderPath = '${base.path}/DropLink/Bulk/$cleanCode-$dateStr/$cleanParticipant';
    final dir = Directory(folderPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Saves received file bytes directly to the filesystem and saves history metadata.
  static Future<HistoryRecordModel> saveReceivedFile({
    required String fileName,
    required Uint8List bytes,
    bool isBulk = false,
    String? bulkCode,
    String? participantName,
  }) async {
    final cleanFileName = FileUtils.sanitizeFilename(fileName);
    Directory targetDir;

    if (isBulk && bulkCode != null) {
      targetDir = await getBulkStorageDirectory(
        bulkCode: bulkCode,
        date: DateTime.now(),
        participant: participantName ?? 'Unknown',
      );
    } else {
      targetDir = await getDirectStorageDirectory();
    }

    final filePath = '${targetDir.path}/$cleanFileName';
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);

    final record = HistoryRecordModel(
      id: 'rec_${DateTime.now().millisecondsSinceEpoch}_${cleanFileName.hashCode.abs()}',
      fileName: cleanFileName,
      filePath: filePath,
      fileSize: bytes.length,
      timestamp: DateTime.now(),
      isSent: false,
      isBulk: isBulk,
      bulkCode: bulkCode,
      participantName: participantName,
    );

    await addHistoryRecord(record);
    return record;
  }

  /// Moves/copies a streamed temp file into direct or bulk storage directory and saves history metadata.
  static Future<HistoryRecordModel> saveReceivedFileFromPath({
    required String fileName,
    required String sourcePath,
    required int fileSize,
    bool isBulk = false,
    String? bulkCode,
    String? participantName,
  }) async {
    final cleanFileName = FileUtils.sanitizeFilename(fileName);
    final Directory targetDir;
    if (isBulk && bulkCode != null) {
      targetDir = await getBulkStorageDirectory(
        bulkCode: bulkCode,
        date: DateTime.now(),
        participant: participantName ?? 'Participant',
      );
    } else {
      targetDir = await getDirectStorageDirectory();
    }
    final destPath = '${targetDir.path}/$cleanFileName';

    final sourceFile = File(sourcePath);
    if (await sourceFile.exists()) {
      await sourceFile.copy(destPath);
      try {
        await sourceFile.delete();
      } catch (_) {}
    }

    // Also mirror into public Downloads/DropLink if storage access permits
    if (Platform.isAndroid) {
      try {
        final subFolder = isBulk && bulkCode != null
            ? 'DropLink/Bulk/${FileUtils.sanitizePathSegment(bulkCode)}'
            : 'DropLink';
        final publicDir = Directory('/storage/emulated/0/Download/$subFolder');
        if (!await publicDir.exists()) {
          await publicDir.create(recursive: true);
        }
        await File(destPath).copy('${publicDir.path}/$cleanFileName');
      } catch (_) {
        // Ignore if scoped storage denies direct Download write
      }
    }

    final record = HistoryRecordModel(
      id: 'rec_${DateTime.now().millisecondsSinceEpoch}_${cleanFileName.hashCode.abs()}',
      fileName: cleanFileName,
      filePath: destPath,
      fileSize: fileSize,
      timestamp: DateTime.now(),
      isSent: false,
      isBulk: isBulk,
      bulkCode: bulkCode,
      participantName: participantName,
    );

    await addHistoryRecord(record);
    return record;
  }

  /// Adds a history record (sent or received) to local metadata
  static Future<void> addHistoryRecord(HistoryRecordModel record) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final records = await getHistoryRecords();
      records.insert(0, record);
      final jsonList = records.map((r) => r.toJson()).toList();
      await prefs.setString(_historyPrefKey, jsonEncode(jsonList));
    } catch (_) {
      // Best-effort metadata persistence
    }
  }

  /// Retrieves all local history records
  static Future<List<HistoryRecordModel>> getHistoryRecords() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_historyPrefKey);
      if (raw == null || raw.isEmpty) return [];

      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map((item) => HistoryRecordModel.fromJson(item))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Deletes a file record and deletes the file from disk if it exists
  static Future<void> deleteHistoryRecord(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final records = await getHistoryRecords();
      final toRemove = records.where((r) => r.id == id).toList();

      for (final rec in toRemove) {
        if (rec.filePath.isNotEmpty) {
          final file = File(rec.filePath);
          if (await file.exists()) {
            await file.delete();
          }
        }
      }

      records.removeWhere((r) => r.id == id);
      final jsonList = records.map((r) => r.toJson()).toList();
      await prefs.setString(_historyPrefKey, jsonEncode(jsonList));
    } catch (_) {
      // Best-effort deletion
    }
  }

  /// Clears history, optionally filtered by isBulk
  static Future<void> clearHistory({bool? isBulk}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final records = await getHistoryRecords();

      final remaining = <HistoryRecordModel>[];
      for (final r in records) {
        if (isBulk == null || r.isBulk == isBulk) {
          if (r.filePath.isNotEmpty) {
            final f = File(r.filePath);
            if (await f.exists()) {
              try {
                await f.delete();
              } catch (_) {}
            }
          }
        } else {
          remaining.add(r);
        }
      }

      final jsonList = remaining.map((r) => r.toJson()).toList();
      await prefs.setString(_historyPrefKey, jsonEncode(jsonList));
    } catch (_) {
      // Best-effort
    }
  }
}
