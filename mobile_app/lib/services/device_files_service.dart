import 'dart:io';
import 'dart:isolate';
import 'package:flutter/services.dart';
import '../core/utils/file_utils.dart';
import '../models/file_item_model.dart';

class DeviceFilesService {
  static const MethodChannel _channel =
      MethodChannel('com.example.mobile_app/device_files');

  static const String _storageRoot = '/storage/emulated/0';

  // Per-category in-memory cache so switching tabs never reloads unnecessarily
  static final Map<FileCategory, List<FileItemModel>> _categoryCache = {};
  static final Map<FileCategory, Future<List<FileItemModel>>> _inFlightLoads = {};

  // Disk-backed thumbnail path cache (stores paths, not raw image/video bytes)
  static final Map<String, String> _thumbnailPathCache = {};
  static final Map<String, Future<String?>> _inFlightThumbnails = {};

  static List<FileItemModel>? getCachedCategoryFiles(FileCategory category) =>
      _categoryCache[category];

  static String? getCachedThumbnailPath(String path) =>
      _thumbnailPathCache[path];

  static void clearCache() {
    _categoryCache.clear();
  }

  static Future<String?> getMediaThumbnailPath(
    String path, {
    required bool isVideo,
  }) async {
    final cached = _thumbnailPathCache[path];
    if (cached != null) return cached;
    if (!Platform.isAndroid) return null;

    final existing = _inFlightThumbnails[path];
    if (existing != null) return existing;

    final future = () async {
      try {
        final thumbPath = await _channel.invokeMethod<String>(
          'getMediaThumbnailPath',
          {'path': path, 'isVideo': isVideo},
        );
        if (thumbPath != null && thumbPath.isNotEmpty) {
          _thumbnailPathCache[path] = thumbPath;
          return thumbPath;
        }
        return null;
      } on MissingPluginException {
        return null;
      } catch (_) {
        return null;
      } finally {
        _inFlightThumbnails.remove(path);
      }
    }();

    _inFlightThumbnails[path] = future;
    return future;
  }

  static Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) return false;
    try {
      final granted = await _channel.invokeMethod<bool>('hasStoragePermission');
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestStoragePermission() async {
    if (!Platform.isAndroid) return false;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestStoragePermission');
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<FileItemModel>> getInitialSharedFiles() async {
    if (!Platform.isAndroid) return [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getInitialSharedFiles');
      return _parseSharedFiles(raw);
    } on MissingPluginException {
      return [];
    } catch (_) {
      return [];
    }
  }

  static void setOnSharedFilesListener(void Function(List<FileItemModel> files) onFiles) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedFiles' && call.arguments is List) {
        final parsed = _parseSharedFiles(call.arguments as List<dynamic>);
        if (parsed.isNotEmpty) {
          onFiles(parsed);
        }
      }
    });
  }

  static Future<void> shareText({
    required String text,
    String subject = 'DropLink Share',
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'subject': subject,
      });
    } catch (_) {}
  }

  static List<FileItemModel> _parseSharedFiles(List<dynamic>? raw) {
    if (raw == null) return [];
    final items = <FileItemModel>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final name = entry['name']?.toString() ?? 'shared_file';
      final path = entry['path']?.toString();
      final size = (entry['size'] as num?)?.toInt() ?? 0;
      final ext = entry['extension']?.toString() ?? _extractExtension(name);
      if (path == null || path.isEmpty) continue;
      items.add(
        FileItemModel(
          id: 'shared_${DateTime.now().millisecondsSinceEpoch}_${path.hashCode.abs()}',
          name: name,
          path: path,
          size: size,
          extension: ext,
        ),
      );
    }
    return items;
  }

  static Future<List<FileItemModel>> loadCategoryFiles(
    FileCategory category, {
    bool forceRefresh = false,
    int maxItems = 400,
  }) async {
    if (!Platform.isAndroid) return [];

    if (!forceRefresh) {
      final cached = _categoryCache[category];
      if (cached != null) return cached;
    }

    final existingFuture = _inFlightLoads[category];
    if (existingFuture != null) return existingFuture;

    final loadFuture = () async {
      try {
        final List<FileItemModel> items;
        if (category == FileCategory.apps) {
          items = await _loadAppsAndApks(maxItems: maxItems);
        } else {
          final extensions =
              List<String>.from(FileUtils.getExtensionsForCategory(category) ?? []);
          final dirs = _directoriesForCategory(category);
          items = await Isolate.run(
            () => _scanDirectoriesInIsolate(dirs, extensions, maxItems),
          );
        }
        _categoryCache[category] = items;
        return items;
      } finally {
        _inFlightLoads.remove(category);
      }
    }();

    _inFlightLoads[category] = loadFuture;
    return loadFuture;
  }

  static List<FileItemModel> _scanDirectoriesInIsolate(
    List<String> dirs,
    List<String> extensions,
    int maxItems,
  ) {
    final entries = <_TimedFile>[];
    final seenPaths = <String>{};

    for (final dirPath in dirs) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;

      try {
        for (final entity in dir.listSync(recursive: true, followLinks: false)) {
          if (entries.length >= maxItems) break;
          if (entity is! File) continue;

          final path = entity.path;
          if (_isHiddenPath(path) || !seenPaths.add(path)) continue;

          final ext = _extractExtension(path);
          if (extensions.isNotEmpty && !extensions.contains(ext)) continue;

          try {
            final stat = entity.statSync();
            entries.add(
              _TimedFile(
                item: FileItemModel(
                  id: 'dev_${path.hashCode.abs()}_${stat.size}',
                  name: _fileName(path),
                  path: path,
                  size: stat.size,
                  extension: ext,
                ),
                modified: stat.modified,
              ),
            );
          } catch (_) {
            // Skip unreadable entries.
          }
        }
      } catch (_) {
        // Skip restricted directories.
      }
    }

    entries.sort((a, b) => b.modified.compareTo(a.modified));
    return entries.map((e) => e.item).toList();
  }

  static Future<List<FileItemModel>> _loadAppsAndApks({
    required int maxItems,
  }) async {
    final results = <FileItemModel>[];
    final seenPaths = <String>{};

    // 1. Scan APK files in Download / Downloads off the UI isolate
    final apkDirs = ['$_storageRoot/Download', '$_storageRoot/Downloads'];
    final apkFiles = await Isolate.run(
      () => _scanDirectoriesInIsolate(
        apkDirs,
        List<String>.from(FileUtils.appExtensions),
        maxItems,
      ),
    );
    for (final apk in apkFiles) {
      if (apk.path != null && seenPaths.add(apk.path!)) {
        results.add(apk);
      }
    }

    // 2. Load installed user apps via PackageManager (runs on Kotlin background thread)
    try {
      final rawApps =
          await _channel.invokeMethod<List<dynamic>>('getInstalledApps');
      if (rawApps != null) {
        for (final entry in rawApps) {
          if (results.length >= maxItems) break;
          if (entry is! Map) continue;
          final name = entry['name']?.toString() ?? 'App.apk';
          final path = entry['path']?.toString();
          final size = (entry['size'] as num?)?.toInt() ?? 0;
          if (path == null || !seenPaths.add(path)) continue;
          results.add(
            FileItemModel(
              id: 'app_${path.hashCode.abs()}_$size',
              name: name,
              path: path,
              size: size,
              extension: 'apk',
            ),
          );
        }
      }
    } on MissingPluginException {
      // Ignore outside Android.
    } catch (_) {}

    return results;
  }

  static List<String> _directoriesForCategory(FileCategory category) {
    switch (category) {
      case FileCategory.documents:
        return ['$_storageRoot/Download', '$_storageRoot/Documents'];
      case FileCategory.images:
        return [
          '$_storageRoot/DCIM',
          '$_storageRoot/Pictures',
          '$_storageRoot/Download',
        ];
      case FileCategory.videos:
        return [
          '$_storageRoot/DCIM',
          '$_storageRoot/Movies',
          '$_storageRoot/Download',
        ];
      case FileCategory.music:
        return [
          '$_storageRoot/Music',
          '$_storageRoot/Download',
          '$_storageRoot/Recordings',
        ];
      case FileCategory.apps:
        return ['$_storageRoot/Download'];
      case FileCategory.all:
        return [_storageRoot];
    }
  }

  static bool _isHiddenPath(String path) {
    final relative = path.startsWith(_storageRoot)
        ? path.substring(_storageRoot.length)
        : path;
    return relative.split('/').any((seg) => seg.startsWith('.')) ||
        relative.startsWith('/Android/data') ||
        relative.startsWith('/Android/obb');
  }

  static String _extractExtension(String path) {
    final name = _fileName(path);
    final idx = name.lastIndexOf('.');
    if (idx == -1 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  static String _fileName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx == -1 ? normalized : normalized.substring(idx + 1);
  }
}

class _TimedFile {
  final FileItemModel item;
  final DateTime modified;

  _TimedFile({required this.item, required this.modified});
}
