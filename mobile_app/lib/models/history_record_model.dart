class HistoryRecordModel {
  final String id;
  final String fileName;
  final String filePath;
  final int fileSize;
  final DateTime timestamp;
  final bool isSent;
  final bool isBulk;
  final String? bulkCode;
  final String? participantName;
  final String? contentUri;

  HistoryRecordModel({
    required this.id,
    required this.fileName,
    required this.filePath,
    required this.fileSize,
    required this.timestamp,
    required this.isSent,
    this.isBulk = false,
    this.bulkCode,
    this.participantName,
    this.contentUri,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'fileName': fileName,
      'filePath': filePath,
      'fileSize': fileSize,
      'timestamp': timestamp.toIso8601String(),
      'isSent': isSent,
      'isBulk': isBulk,
      'bulkCode': bulkCode,
      'participantName': participantName,
      if (contentUri != null) 'contentUri': contentUri,
    };
  }

  factory HistoryRecordModel.fromJson(Map<String, dynamic> json) {
    return HistoryRecordModel(
      id: json['id'] as String? ?? '',
      fileName: json['fileName'] as String? ?? 'unknown',
      filePath: json['filePath'] as String? ?? '',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
          : DateTime.now(),
      isSent: json['isSent'] == true,
      isBulk: json['isBulk'] == true,
      bulkCode: json['bulkCode'] as String?,
      participantName: json['participantName'] as String?,
      contentUri: json['contentUri'] as String?,
    );
  }
}
