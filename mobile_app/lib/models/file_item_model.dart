enum TransferItemStatus {
  pending,
  transferring,
  completed,
  failed,
}

class FileItemModel {
  final String id;
  final String name;
  final String? path;
  final int size;
  final String? extension;
  final double progress;
  final int bytesTransferred;
  final TransferItemStatus status;
  final String? error;

  FileItemModel({
    required this.id,
    required this.name,
    this.path,
    required this.size,
    this.extension,
    this.progress = 0.0,
    this.bytesTransferred = 0,
    this.status = TransferItemStatus.pending,
    this.error,
  });

  FileItemModel copyWith({
    String? id,
    String? name,
    String? path,
    int? size,
    String? extension,
    double? progress,
    int? bytesTransferred,
    TransferItemStatus? status,
    String? error,
  }) {
    return FileItemModel(
      id: id ?? this.id,
      name: name ?? this.name,
      path: path ?? this.path,
      size: size ?? this.size,
      extension: extension ?? this.extension,
      progress: progress ?? this.progress,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      status: status ?? this.status,
      error: error ?? this.error,
    );
  }
}
