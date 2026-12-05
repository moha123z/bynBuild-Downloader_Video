class MediaOption {
  final String formatId;
  final String label;
  final String extension;
  final String resolution;
  final int sizeBytes;
  final bool isAudioOnly;
  final String audioQuality;

  const MediaOption({
    required this.formatId,
    required this.label,
    required this.extension,
    required this.resolution,
    required this.sizeBytes,
    required this.isAudioOnly,
    required this.audioQuality,
  });

  factory MediaOption.fromMap(Map<dynamic, dynamic> map) {
    return MediaOption(
      formatId: (map['formatId'] ?? '').toString(),
      label: (map['label'] ?? '').toString(),
      extension: (map['extension'] ?? 'mp4').toString(),
      resolution: (map['resolution'] ?? '').toString(),
      sizeBytes: (map['sizeBytes'] is num) ? (map['sizeBytes'] as num).toInt() : 0,
      isAudioOnly: map['isAudioOnly'] == true,
      audioQuality: (map['audioQuality'] ?? '0').toString(),
    );
  }
}

class VideoMetadata {
  final String title;
  final String uploader;
  final String thumbnail;
  final int durationSeconds;
  final List<MediaOption> options;

  const VideoMetadata({
    required this.title,
    required this.uploader,
    required this.thumbnail,
    required this.durationSeconds,
    required this.options,
  });

  factory VideoMetadata.fromMap(Map<dynamic, dynamic> map) {
    final rawOptions = (map['options'] as List<dynamic>?) ?? [];
    return VideoMetadata(
      title: (map['title'] ?? 'فيديو بدون عنوان').toString(),
      uploader: (map['uploader'] ?? '').toString(),
      thumbnail: (map['thumbnail'] ?? '').toString(),
      durationSeconds: (map['duration'] is num) ? (map['duration'] as num).toInt() : 0,
      options: rawOptions
          .whereType<Map<dynamic, dynamic>>()
          .map(MediaOption.fromMap)
          .toList(),
    );
  }
}

class DownloadedItem {
  final String id;
  final String title;
  final String filePath;
  final String fileName;
  final int sizeBytes;
  final bool isAudioOnly;
  final String qualityLabel;
  final String createdAtIso;

  const DownloadedItem({
    required this.id,
    required this.title,
    required this.filePath,
    required this.fileName,
    required this.sizeBytes,
    required this.isAudioOnly,
    required this.qualityLabel,
    required this.createdAtIso,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'filePath': filePath,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'isAudioOnly': isAudioOnly,
        'qualityLabel': qualityLabel,
        'createdAtIso': createdAtIso,
      };

  factory DownloadedItem.fromJson(Map<String, dynamic> json) {
    return DownloadedItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      sizeBytes: (json['sizeBytes'] is num) ? (json['sizeBytes'] as num).toInt() : 0,
      isAudioOnly: json['isAudioOnly'] == true,
      qualityLabel: (json['qualityLabel'] ?? '').toString(),
      createdAtIso: (json['createdAtIso'] ?? '').toString(),
    );
  }
}
