import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/utils/file_utils.dart';
import '../models/history_record_model.dart';
import 'device_files_service.dart';

class LocalStorageService {
  static const String _historyPrefKey = 'droplink_local_history';
  static final ValueNotifier<int> historyVersion = ValueNotifier<int>(0);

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

  static String _buildPublicSubDir({
    required bool isBulk,
    String? bulkCode,
    String? participantName,
  }) {
    if (isBulk && bulkCode != null) {
      final cleanCode = FileUtils.sanitizePathSegment(bulkCode);
      final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final cleanParticipant = FileUtils.sanitizePathSegment(participantName ?? 'Participant');
      return 'DropLink/Bulk/$cleanCode-$dateStr/$cleanParticipant';
    }
    return 'DropLink';
  }

  /// Saves received file bytes directly to the filesystem (including public Downloads/DropLink via MediaStore on Android) and saves history metadata.
  static Future<HistoryRecordModel> saveReceivedFile({
    required String fileName,
    required Uint8List bytes,
    bool isBulk = false,
    String? bulkCode,
    String? participantName,
  }) async {
    final cleanFileName = FileUtils.sanitizeFilename(fileName);
    final tempDir = await getTemporaryDirectory();
    final stagingFile = File(
      '${tempDir.path}/dl_stage_${DateTime.now().millisecondsSinceEpoch}_$cleanFileName',
    );
    await stagingFile.writeAsBytes(bytes, flush: true);

    return saveReceivedFileFromPath(
      fileName: cleanFileName,
      sourcePath: stagingFile.path,
      fileSize: bytes.length,
      isBulk: isBulk,
      bulkCode: bulkCode,
      participantName: participantName,
    );
  }

  /// Moves/copies a streamed temp file into public Downloads/DropLink (via Android MediaStore)
  /// with app-storage fallback, and saves history metadata.
  static Future<HistoryRecordModel> saveReceivedFileFromPath({
    required String fileName,
    required String sourcePath,
    required int fileSize,
    bool isBulk = false,
    String? bulkCode,
    String? participantName,
  }) async {
    var cleanFileName = FileUtils.sanitizeFilename(fileName);
    String savedPath = '';
    String? contentUri;

    final sourceFile = File(sourcePath);
    if (Platform.isAndroid && await sourceFile.exists()) {
      final subDir = _buildPublicSubDir(
        isBulk: isBulk,
        bulkCode: bulkCode,
        participantName: participantName,
      );
      final exported = await DeviceFilesService.saveToPublicDownloads(
        sourcePath: sourcePath,
        fileName: cleanFileName,
        subDir: subDir,
      );
      if (exported != null) {
        final pubPath = exported['path'] ?? '';
        final pubUri = exported['contentUri'] ?? '';
        final pubName = exported['fileName'] ?? '';
        if (pubName.isNotEmpty) {
          cleanFileName = pubName;
        }
        if (pubUri.isNotEmpty) {
          contentUri = pubUri;
        }
        if (pubPath.isNotEmpty) {
          savedPath = pubPath;
        }
      }
    }

    // Fallback or mirror into app storage only if public Downloads path wasn't resolved
    if (savedPath.isEmpty && (contentUri == null || contentUri.isEmpty)) {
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
      if (await sourceFile.exists()) {
        await sourceFile.copy(destPath);
      }
      savedPath = destPath;
    }

    if (await sourceFile.exists()) {
      try {
        await sourceFile.delete();
      } catch (_) {}
    }

    final record = HistoryRecordModel(
      id: 'rec_${DateTime.now().millisecondsSinceEpoch}_${cleanFileName.hashCode.abs()}',
      fileName: cleanFileName,
      filePath: savedPath,
      fileSize: fileSize,
      timestamp: DateTime.now(),
      isSent: false,
      isBulk: isBulk,
      bulkCode: bulkCode,
      participantName: participantName,
      contentUri: contentUri,
    );

    await addHistoryRecord(record);
    DeviceFilesService.clearCache();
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
      historyVersion.value++;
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
        var deletedDisk = false;
        if (rec.filePath.isNotEmpty) {
          try {
            final file = File(rec.filePath);
            if (await file.exists()) {
              await file.delete();
              deletedDisk = true;
            }
          } catch (_) {}
        }
        if (!deletedDisk && rec.contentUri != null && rec.contentUri!.isNotEmpty) {
          await DeviceFilesService.deleteContentUri(rec.contentUri);
        }
      }

      records.removeWhere((r) => r.id == id);
      final jsonList = records.map((r) => r.toJson()).toList();
      await prefs.setString(_historyPrefKey, jsonEncode(jsonList));
      historyVersion.value++;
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
          var deletedDisk = false;
          if (r.filePath.isNotEmpty) {
            final f = File(r.filePath);
            if (await f.exists()) {
              try {
                await f.delete();
                deletedDisk = true;
              } catch (_) {}
            }
          }
          if (!deletedDisk && r.contentUri != null && r.contentUri!.isNotEmpty) {
            await DeviceFilesService.deleteContentUri(r.contentUri);
          }
        } else {
          remaining.add(r);
        }
      }

      final jsonList = remaining.map((r) => r.toJson()).toList();
      await prefs.setString(_historyPrefKey, jsonEncode(jsonList));
      historyVersion.value++;
    } catch (_) {
      // Best-effort
    }
  }
}
