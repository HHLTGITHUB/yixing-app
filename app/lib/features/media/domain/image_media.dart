/// 已保存的本地图片，拍摄时间和云端标识继续保留为未知
final class ImageMedia {
  const ImageMedia({
    required this.id,
    required this.tripId,
    required this.eventId,
    required this.localPath,
    required this.byteSize,
    required this.contentType,
    required this.sortOrder,
    this.updatedAt = 0,
  });

  final String id;
  final String tripId;
  final String eventId;
  final String localPath;
  final int byteSize;
  final String contentType;
  final int sortOrder;
  // 已提交快照的更新时间，用于排序并发校验
  final int updatedAt;

  factory ImageMedia.fromRow(Map<String, Object?> row) => ImageMedia(
    id: row['id'] as String,
    tripId: row['trip_id'] as String,
    eventId: row['event_id'] as String,
    localPath: row['local_path'] as String,
    byteSize: row['byte_size'] as int,
    contentType: row['content_type'] as String,
    sortOrder: row['sort_order'] as int,
    updatedAt: row['updated_at'] as int,
  );
}

/// 当前页每个事件的真实计数和有限照片摘要，不包含原图像素
final class EventImageSummary {
  const EventImageSummary({required this.count, required this.preview});
  final int count;
  final List<ImageMedia> preview;
}
