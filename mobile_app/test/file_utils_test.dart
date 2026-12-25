import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/utils/file_utils.dart';

void main() {
  group('FileUtils Unit Tests', () {
    test('formatBytes formats sizes accurately', () {
      expect(FileUtils.formatBytes(0), '0 B');
      expect(FileUtils.formatBytes(1024), '1.0 KB');
      expect(FileUtils.formatBytes(1048576), '1.0 MB');
      expect(FileUtils.formatBytes(5242880), '5.0 MB');
    });

    test('sanitizeFilename removes path traversal and invalid characters', () {
      expect(FileUtils.sanitizeFilename('../../etc/passwd'), '____etc_passwd');
      expect(FileUtils.sanitizeFilename('test/file\\name.pdf'), 'test_file_name.pdf');
      expect(FileUtils.sanitizeFilename('document.pdf'), 'document.pdf');
      expect(FileUtils.sanitizeFilename(''), startsWith('unnamed_file_'));
    });

    test('sanitizePathSegment sanitizes bulk and participant folders', () {
      expect(FileUtils.sanitizePathSegment('session/../123'), 'session___123');
      expect(FileUtils.sanitizePathSegment('Om Deshmukh'), 'Om_Deshmukh');
      expect(FileUtils.sanitizePathSegment('Room-9821'), 'Room-9821');
    });

    test('getCategoryFromExtension detects correct category including apps & packages', () {
      expect(FileUtils.getCategoryFromExtension('pdf'), FileCategory.documents);
      expect(FileUtils.getCategoryFromExtension('.png'), FileCategory.images);
      expect(FileUtils.getCategoryFromExtension('mp4'), FileCategory.videos);
      expect(FileUtils.getCategoryFromExtension('mp3'), FileCategory.music);
      expect(FileUtils.getCategoryFromExtension('apk'), FileCategory.apps);
      expect(FileUtils.getCategoryFromExtension('msi'), FileCategory.apps);
      expect(FileUtils.getCategoryFromExtension('exe'), FileCategory.apps);
      expect(FileUtils.getCategoryFromExtension('unknown_ext'), FileCategory.all);
      expect(FileUtils.getCategoryIcon(FileCategory.apps), isNot(Icons.android_rounded));
      expect(FileUtils.getFileIcon('installer.msi'), Icons.install_desktop_rounded);
      expect(FileUtils.getFileIcon('setup.exe'), Icons.install_desktop_rounded);
      expect(FileUtils.getFileIcon('app.apk'), Icons.inventory_2_rounded);
    });
  });
}
