import 'dart:io';
import 'package:file_picker/file_picker.dart';
import '../core/utils/file_utils.dart';
import '../models/file_item_model.dart';

class FilePickerService {
  static Future<List<FileItemModel>> pickFiles({
    FileCategory category = FileCategory.all,
    bool allowMultiple = true,
  }) async {
    try {
      FileType pickerType;
      List<String>? allowedExtensions;

      switch (category) {
        case FileCategory.images:
          pickerType = FileType.image;
          break;
        case FileCategory.videos:
          pickerType = FileType.video;
          break;
        case FileCategory.music:
          pickerType = FileType.audio;
          break;
        case FileCategory.documents:
          pickerType = FileType.custom;
          allowedExtensions = FileUtils.documentExtensions;
          break;
        case FileCategory.apps:
          pickerType = FileType.custom;
          allowedExtensions = FileUtils.appExtensions;
          break;
        case FileCategory.all:
          pickerType = FileType.any;
          break;
      }

      final result = await FilePicker.pickFiles(
        type: pickerType,
        allowedExtensions: allowedExtensions,
      );

      if (result.isEmpty) {
        return [];
      }

      final items = <FileItemModel>[];
      for (final f in result) {
        int size = 0;
        try {
          size = await f.xFile.length();
        } catch (_) {
          if (f.path != null) {
            try {
              size = await File(f.path!).length();
            } catch (_) {
              size = 0;
            }
          }
        }

        final extension = f.extension ?? (f.name.contains('.') ? f.name.split('.').last : '');

        items.add(
          FileItemModel(
            id: 'file_${DateTime.now().millisecondsSinceEpoch}_${f.name.hashCode.abs()}',
            name: f.name,
            path: f.path,
            size: size,
            extension: extension,
          ),
        );
      }

      return items;
    } catch (e) {
      return [];
    }
  }
}
