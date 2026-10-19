/// 视频实际读取的信息，尺寸为编码尺寸，旋转由本机媒体读取器提供
class VideoMetadata {
  const VideoMetadata({
    required this.durationMs,
    required this.width,
    required this.height,
    required this.rotation,
    required this.codec,
    this.contentType = 'video/mp4',
  });
  final int durationMs;
  final int width;
  final int height;
  final int rotation;
  final String codec;
  final String contentType;
  double get displayAspectRatio =>
      rotation == 90 || rotation == 270 ? height / width : width / height;
  factory VideoMetadata.fromMap(Map<Object?, Object?> row) => VideoMetadata(
    durationMs: (row['durationMs'] as num).toInt(),
    width: (row['width'] as num).toInt(),
    height: (row['height'] as num).toInt(),
    rotation: (row['rotation'] as num).toInt(),
    codec: row['codec'] as String,
  );
}

/// 稳定 ID 绑定本机视频，派生封面不进入原素材记录
class VideoMedia {
  const VideoMedia({
    required this.id,
    required this.tripId,
    required this.eventId,
    required this.localPath,
    required this.byteSize,
    required this.sortOrder,
    required this.metadata,
  });
  final String id;
  final String tripId;
  final String eventId;
  final String localPath;
  final int byteSize;
  final int sortOrder;
  // 旧库已有 VIDEO 行可能没有真实元数据，保留未知而不伪造
  final VideoMetadata? metadata;
  factory VideoMedia.fromRow(Map<String, Object?> row) => VideoMedia(
    id: row['id'] as String,
    tripId: row['trip_id'] as String,
    eventId: row['event_id'] as String,
    localPath: row['local_path'] as String,
    byteSize: row['byte_size'] as int,
    sortOrder: row['sort_order'] as int,
    metadata: row['duration_ms'] == null
        ? null
        : VideoMetadata(
            durationMs: row['duration_ms'] as int,
            width: row['video_width'] as int,
            height: row['video_height'] as int,
            rotation: row['video_rotation'] as int,
            codec: row['video_codec'] as String,
            contentType: row['content_type'] as String,
          ),
  );
  String get durationLabel =>
      metadata == null ? '时长未知' : formatVideoDuration(metadata!.durationMs);
}

/// 按整秒展示，短于一秒的有效视频显示一秒，数据库仍保留真实毫秒
String formatVideoDuration(int milliseconds) {
  final seconds = milliseconds > 0 && milliseconds < 1000
      ? 1
      : milliseconds ~/ 1000;
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class EventVideoSummary {
  const EventVideoSummary({required this.count, required this.preview});
  final int count;
  final List<VideoMedia> preview;
}

class MediaCounts {
  const MediaCounts({required this.images, required this.videos});
  final int images;
  final int videos;
  int get total => images + videos;
  String get label => '$images 张照片 · $videos 段视频';
}
