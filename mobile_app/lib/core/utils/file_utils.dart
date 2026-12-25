import 'dart:math';
import 'package:flutter/material.dart';

enum FileCategory {
  all,
  documents,
  images,
  videos,
  music,
  apps,
}

class FileUtils {
  static const List<String> documentExtensions = [
    'pdf', 'doc', 'docx', 'ppt', 'pptx', 'txt', 'xls', 'xlsx', 'csv', 'zip', 'rar', '7z', 'tar', 'gz'
  ];

  static const List<String> imageExtensions = [
    'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'svg', 'heic'
  ];

  static const List<String> videoExtensions = [
    'mp4', 'mkv', 'mov', 'avi', 'webm', 'flv', 'wmv', '3gp'
  ];

  static const List<String> musicExtensions = [
    'mp3', 'wav', 'm4a', 'flac', 'ogg', 'aac', 'wma', 'opus'
  ];

  static const List<String> appExtensions = [
    'apk',
    'xapk',
    'apks',
    'apkm',
    'msi',
    'exe',
    'msix',
    'dmg',
    'pkg',
    'deb',
    'rpm',
    'appimage',
  ];

  static const List<String> desktopPackageExtensions = [
    'msi',
    'exe',
    'msix',
    'dmg',
    'pkg',
    'deb',
    'rpm',
    'appimage',
  ];

  static List<String>? getExtensionsForCategory(FileCategory category) {
    switch (category) {
      case FileCategory.documents:
        return documentExtensions;
      case FileCategory.images:
        return imageExtensions;
      case FileCategory.videos:
        return videoExtensions;
      case FileCategory.music:
        return musicExtensions;
      case FileCategory.apps:
        return appExtensions;
      case FileCategory.all:
        return null;
    }
  }

  static String getCategoryLabel(FileCategory category) {
    switch (category) {
      case FileCategory.documents:
        return 'Documents';
      case FileCategory.images:
        return 'Images';
      case FileCategory.videos:
        return 'Videos';
      case FileCategory.music:
        return 'Music';
      case FileCategory.apps:
        return 'Apps';
      case FileCategory.all:
        return 'All Files';
    }
  }

  static IconData getCategoryIcon(FileCategory category) {
    switch (category) {
      case FileCategory.documents:
        return Icons.description_rounded;
      case FileCategory.images:
        return Icons.image_rounded;
      case FileCategory.videos:
        return Icons.videocam_rounded;
      case FileCategory.music:
        return Icons.music_note_rounded;
      case FileCategory.apps:
        return Icons.apps_rounded;
      case FileCategory.all:
        return Icons.folder_open_rounded;
    }
  }

  static Color getCategoryColor(FileCategory category) {
    switch (category) {
      case FileCategory.documents:
        return const Color(0xFF2563EB); // Blue
      case FileCategory.images:
        return const Color(0xFF10B981); // Emerald
      case FileCategory.videos:
        return const Color(0xFFF59E0B); // Amber
      case FileCategory.music:
        return const Color(0xFFEC4899); // Pink
      case FileCategory.apps:
        return const Color(0xFF14B8A6); // Teal
      case FileCategory.all:
        return const Color(0xFF8B5CF6); // Purple
    }
  }

  static FileCategory getCategoryFromExtension(String? extension) {
    if (extension == null || extension.isEmpty) return FileCategory.all;
    final ext = extension.toLowerCase().replaceAll('.', '').trim();

    if (documentExtensions.contains(ext)) return FileCategory.documents;
    if (imageExtensions.contains(ext)) return FileCategory.images;
    if (videoExtensions.contains(ext)) return FileCategory.videos;
    if (musicExtensions.contains(ext)) return FileCategory.music;
    if (appExtensions.contains(ext)) return FileCategory.apps;

    return FileCategory.all;
  }

  static IconData getFileIcon(String? filename) {
    if (filename == null || filename.isEmpty) return Icons.insert_drive_file_rounded;
    final ext = filename.split('.').last.toLowerCase();
    if (desktopPackageExtensions.contains(ext)) {
      return Icons.install_desktop_rounded;
    }
    if (ext == 'apk' || ext == 'xapk' || ext == 'apks' || ext == 'apkm') {
      return Icons.inventory_2_rounded;
    }
    final category = getCategoryFromExtension(ext);
    return getCategoryIcon(category);
  }

  static Color getFileColor(String? filename) {
    if (filename == null || filename.isEmpty) return const Color(0xFF64748B);
    final ext = filename.split('.').last.toLowerCase();
    final category = getCategoryFromExtension(ext);
    return getCategoryColor(category);
  }

  static String formatBytes(int bytes, [int decimals = 1]) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    final i = (log(bytes) / log(1024)).floor();
    final safeIndex = i < suffixes.length ? i : suffixes.length - 1;
    final size = bytes / pow(1024, safeIndex);
    return '${size.toStringAsFixed(decimals)} ${suffixes[safeIndex]}';
  }

  /// Sanitizes filenames to prevent path traversal attacks (strips slashes, `..`, null bytes, control chars).
  static String sanitizeFilename(String rawName) {
    var clean = rawName.replaceAll(RegExp(r'[\r\n\t\x00]'), '');
    clean = clean.replaceAll(RegExp(r'[/\\]+'), '_');
    clean = clean.replaceAll('..', '_');
    clean = clean.trim();
    if (clean.isEmpty) {
      return 'unnamed_file_${DateTime.now().millisecondsSinceEpoch}';
    }
    return clean;
  }

  /// Sanitizes folder/participant path segments.
  static String sanitizePathSegment(String segment) {
    var clean = segment.replaceAll(RegExp(r'[^a-zA-Z0-9_\-\.]'), '_');
    clean = clean.replaceAll('..', '_');
    clean = clean.trim();
    if (clean.isEmpty) {
      return 'session_${DateTime.now().millisecondsSinceEpoch}';
    }
    return clean;
  }
}
