import 'media_file_access.dart';
import 'package:sqflite/sqflite.dart';
import 'dart:math' as math;

import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';
import '../domain/video_media.dart';
import '../domain/video_import_exception.dart';

/// 复用现有 media 表，归属与父对象状态在同一 SQLite 事务内复核
class MediaRepository {
  MediaRepository(this._database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Database _database;
  final DateTime Function() _clock;

  Future<void> validateTarget(String tripId, String eventId) =>
      _database.transaction((tx) => _validateTarget(tx, tripId, eventId));

  Future<List<VideoMedia>> listVideos(String tripId, String eventId) async {
    await validateTarget(tripId, eventId);
    final rows = await _database.query(
      'media',
      where:
          'trip_id = ? AND event_id = ? AND media_type = ? AND deleted_at IS NULL',
      whereArgs: [tripId, eventId, 'VIDEO'],
      orderBy: 'sort_order, id',
    );
    return rows.map(VideoMedia.fromRow).toList(growable: false);
  }

  /// 播放和恢复都核实稳定 ID 的原归属，不借用当前事件或其他媒体类型
  Future<VideoMedia?> findVideoOperation(
    String id,
    String tripId,
    String eventId,
  ) async {
    final rows = await _database.query(
      'media',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row['trip_id'] != tripId ||
        row['event_id'] != eventId ||
        row['media_type'] != 'VIDEO' ||
        row['deleted_at'] != null) {
      throw const VideoImportException(
        '这段视频已失效，请返回重新读取',
        code: 'operation_conflict',
      );
    }
    await validateTarget(tripId, eventId);
    return VideoMedia.fromRow(row);
  }

  Future<VideoMedia> commitVideo({
    required String operationId,
    required String tripId,
    required String eventId,
    required String localPath,
    required int byteSize,
    required VideoMetadata metadata,
  }) async {
    // 持有路径直到关联提交结束，清理中拒绝新增悬空引用
    void Function()? releaseFile;
    try {
      releaseFile = MediaFileAccess.use(localPath);
      return await _database.transaction((tx) async {
        await _validateTarget(tx, tripId, eventId);
        final existing = await tx.query(
          'media',
          where: 'id = ?',
          whereArgs: [operationId],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final row = existing.single;
          if (row['trip_id'] == tripId &&
              row['event_id'] == eventId &&
              row['media_type'] == 'VIDEO' &&
              row['local_path'] == localPath &&
              row['byte_size'] == byteSize &&
              row['duration_ms'] == metadata.durationMs &&
              row['video_width'] == metadata.width &&
              row['video_height'] == metadata.height &&
              row['video_rotation'] == metadata.rotation &&
              row['video_codec'] == metadata.codec &&
              row['deleted_at'] == null) {
            return VideoMedia.fromRow(row);
          }
          throw const VideoImportException(
            '这次视频导入已失效，请重新选择',
            code: 'operation_conflict',
          );
        }
        // 视频单独追加排序；照片排序只写 IMAGE，因此互不改变各自的相对顺序
        final order = Sqflite.firstIntValue(
          await tx.rawQuery(
            "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM media WHERE trip_id = ? AND event_id = ? AND media_type = 'VIDEO'",
            [tripId, eventId],
          ),
        )!;
        final row = <String, Object?>{
          'id': operationId,
          'trip_id': tripId,
          'event_id': eventId,
          'media_type': 'VIDEO',
          'local_path': localPath,
          'byte_size': byteSize,
          'content_type': metadata.contentType,
          'captured_at': null,
          'sort_order': order,
          'updated_at': _clock().millisecondsSinceEpoch,
          'duration_ms': metadata.durationMs,
          'video_width': metadata.width,
          'video_height': metadata.height,
          'video_rotation': metadata.rotation,
          'video_codec': metadata.codec,
        };
        await tx.insert('media', row);
        return VideoMedia.fromRow(row);
      });
    } on VideoImportException {
      rethrow;
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const VideoImportException('视频保存失败，请重试', code: 'database_failed');
    } finally {
      releaseFile?.call();
    }
  }

  /// 按页只取每个事件的一段视频，保留既有图片摘要接口及其刷新契约
  Future<Map<String, EventVideoSummary>> videoSummaries(
    String tripId,
    List<String> eventIds,
  ) async {
    if (eventIds.isEmpty) return {};
    if (eventIds.length > 100 || eventIds.toSet().length != eventIds.length) {
      throw ArgumentError('视频摘要每批最多 100 个不同事件');
    }
    return _database.transaction((tx) async {
      final parents = await tx.rawQuery(
        'SELECT e.id FROM place_event e JOIN trip t ON t.id = e.trip_id WHERE t.id = ? AND t.deleted_at IS NULL AND e.deleted_at IS NULL AND e.id IN (${List.filled(eventIds.length, '?').join(',')})',
        [tripId, ...eventIds],
      );
      if (parents.length != eventIds.length) {
        throw const VideoImportException(
          '旅程或地点已失效，请重新读取',
          code: 'target_invalid',
        );
      }
      final rows = await tx.rawQuery(
        '''
        WITH candidates AS (
          SELECT * FROM media WHERE trip_id = ? AND media_type = 'VIDEO' AND deleted_at IS NULL
          AND event_id IN (${List.filled(eventIds.length, '?').join(',')})
        ), counts AS (SELECT event_id, COUNT(*) AS total FROM candidates GROUP BY event_id)
        SELECT c.*, counts.total FROM counts JOIN candidates c ON c.id =
        (SELECT p.id FROM candidates p WHERE p.event_id = counts.event_id ORDER BY p.sort_order, p.id LIMIT 1)
      ''',
        [tripId, ...eventIds],
      );
      return {
        for (final id in eventIds)
          id: const EventVideoSummary(count: 0, preview: []),
        for (final row in rows)
          row['event_id'] as String: EventVideoSummary(
            count: row['total'] as int,
            preview: [VideoMedia.fromRow(row)],
          ),
      };
    });
  }

  /// 统计整个旅程的有效素材，不以最近事件或分页条数估算
  Future<MediaCounts> tripCounts(String tripId) async {
    final rows = await _database.rawQuery(
      '''SELECT m.media_type, COUNT(*) AS total FROM media m
      JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
      JOIN trip t ON t.id = m.trip_id
      WHERE t.id = ? AND t.deleted_at IS NULL AND e.deleted_at IS NULL AND m.deleted_at IS NULL
      GROUP BY m.media_type''',
      [tripId],
    );
    var images = 0;
    var videos = 0;
    for (final row in rows) {
      if (row['media_type'] == 'IMAGE') images = row['total'] as int;
      if (row['media_type'] == 'VIDEO') videos = row['total'] as int;
    }
    return MediaCounts(images: images, videos: videos);
  }

  Future<List<ImageMedia>> listImages(String tripId, String eventId) async {
    try {
      return await _database.transaction((tx) async {
        await _validateTarget(tx, tripId, eventId);
        final rows = await tx.query(
          'media',
          where:
              'trip_id = ? AND event_id = ? AND media_type = ? AND deleted_at IS NULL',
          whereArgs: [tripId, eventId, 'IMAGE'],
          orderBy: 'sort_order, id',
        );
        return rows.map(ImageMedia.fromRow).toList(growable: false);
      });
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('照片读取失败，请重试', code: 'query_failed');
    }
  }

  /// 仅提交完整事件集合，事务内阻止旧快照覆盖新增、删除或其他排序
  Future<void> reorderImages({
    required String tripId,
    required String eventId,
    required List<ImageMedia> expected,
    required List<String> orderedIds,
  }) async {
    try {
      await _database.transaction((tx) async {
        await _validateTarget(tx, tripId, eventId);
        final rows = await tx.query(
          'media',
          where:
              'trip_id = ? AND event_id = ? AND media_type = ? AND deleted_at IS NULL',
          whereArgs: [tripId, eventId, 'IMAGE'],
          orderBy: 'sort_order, id',
        );
        final current = rows.map(ImageMedia.fromRow).toList();
        final ids = current.map((image) => image.id).toSet();
        if (orderedIds.length != ids.length ||
            orderedIds.toSet().length != orderedIds.length ||
            !orderedIds.toSet().containsAll(ids) ||
            expected.length != ids.length ||
            expected.map((image) => image.id).toSet().length !=
                expected.length ||
            !expected.map((image) => image.id).toSet().containsAll(ids) ||
            expected.any(
              (image) => image.tripId != tripId || image.eventId != eventId,
            )) {
          throw const ImageImportException(
            '照片已变化，请重新读取后排序',
            code: 'sort_conflict',
          );
        }
        // 重复提交已经保存的完整顺序无需再写，新增照片仍会触发集合冲突
        if (List.generate(
          current.length,
          (i) => current[i].id == orderedIds[i],
        ).every((v) => v)) {
          return;
        }
        for (var i = 0; i < current.length; i++) {
          final actual = current[i];
          final before = expected[i];
          if (actual.id != before.id ||
              actual.sortOrder != before.sortOrder ||
              actual.updatedAt != before.updatedAt ||
              actual.localPath != before.localPath) {
            throw const ImageImportException(
              '照片已变化，请重新读取后排序',
              code: 'sort_conflict',
            );
          }
        }
        final batch = tx.batch();
        // 现有更新时间作为单调快照标记，避免同毫秒内往返排序掩盖冲突
        final updatedAt = math.max(
          _clock().millisecondsSinceEpoch,
          current.fold<int>(
                0,
                (latest, image) => math.max(latest, image.updatedAt),
              ) +
              1,
        );
        for (var i = 0; i < orderedIds.length; i++) {
          batch.update(
            'media',
            {'sort_order': i, 'updated_at': updatedAt},
            where: 'id = ? AND trip_id = ? AND event_id = ?',
            whereArgs: [orderedIds[i], tripId, eventId],
          );
        }
        await batch.commit(noResult: true);
      });
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('顺序暂未保存，请重试', code: 'sort_failed');
    }
  }

  /// 整页批量读取有效计数和最多三张摘要，卡片不自行扫描媒体表
  Future<Map<String, EventImageSummary>> imageSummaries(
    String tripId,
    List<String> eventIds,
  ) async {
    if (eventIds.isEmpty) return {};
    if (eventIds.length > 100 || eventIds.toSet().length != eventIds.length) {
      throw ArgumentError('媒体摘要每批最多 100 个不同事件');
    }
    try {
      return await _database.transaction((tx) async {
        final parents = await tx.rawQuery(
          'SELECT e.id FROM place_event e JOIN trip t ON t.id = e.trip_id WHERE t.id = ? AND t.deleted_at IS NULL AND e.deleted_at IS NULL AND e.id IN (${List.filled(eventIds.length, '?').join(',')})',
          [tripId, ...eventIds],
        );
        if (parents.length != eventIds.length) {
          throw const ImageImportException(
            '旅程或地点已失效，请重新读取',
            code: 'target_invalid',
          );
        }
        // 先限定整页候选集合，再在同一只读快照中提取计数及前三项
        final rows = await tx.rawQuery(
          '''
          WITH candidates AS (
            SELECT id, trip_id, event_id, local_path, byte_size, content_type, sort_order, updated_at
            FROM media WHERE trip_id = ? AND media_type = 'IMAGE' AND deleted_at IS NULL
              AND event_id IN (${List.filled(eventIds.length, '?').join(',')})
          ), counts AS (SELECT event_id, COUNT(*) AS total FROM candidates GROUP BY event_id)
          SELECT c.*, counts.total FROM counts JOIN media c
          ON c.id IN (SELECT p.id FROM candidates p WHERE p.event_id = counts.event_id ORDER BY p.sort_order, p.id LIMIT 3)
          ORDER BY c.event_id, c.sort_order, c.id
        ''',
          [tripId, ...eventIds],
        );
        final previews = {for (final id in eventIds) id: <ImageMedia>[]};
        final counts = {for (final id in eventIds) id: 0};
        for (final row in rows) {
          final id = row['event_id'] as String;
          previews[id]!.add(ImageMedia.fromRow(row));
          counts[id] = row['total'] as int;
        }
        return {
          for (final id in eventIds)
            id: EventImageSummary(
              count: counts[id]!,
              preview: List.unmodifiable(previews[id]!),
            ),
        };
      });
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('照片摘要读取失败，请重试', code: 'query_failed');
    }
  }

  /// 恢复时按原操作 ID 识别已经提交的结果，不把旧操作移到新事件
  Future<ImageMedia?> findOperation(
    String operationId,
    String tripId,
    String eventId,
  ) async {
    final rows = await _database.query(
      'media',
      where: 'id = ?',
      whereArgs: [operationId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row['trip_id'] != tripId ||
        row['event_id'] != eventId ||
        row['media_type'] != 'IMAGE' ||
        row['deleted_at'] != null) {
      throw const ImageImportException(
        '这次照片导入已失效，请重新选择',
        code: 'operation_conflict',
      );
    }
    await validateTarget(tripId, eventId);
    return ImageMedia.fromRow(row);
  }

  /// 同一操作只能提交同一内容，不同操作选择同一照片仍各自保留一份
  Future<ImageMedia> commitImage({
    required String operationId,
    required String tripId,
    required String eventId,
    required String localPath,
    required int byteSize,
    required String contentType,
  }) async {
    // 持有路径直到关联提交结束，清理中拒绝新增悬空引用
    void Function()? releaseFile;
    try {
      releaseFile = MediaFileAccess.use(localPath);
      return await _database.transaction((tx) async {
        await _validateTarget(tx, tripId, eventId);
        final existing = await tx.query(
          'media',
          where: 'id = ?',
          whereArgs: [operationId],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final row = existing.single;
          if (row['trip_id'] == tripId &&
              row['event_id'] == eventId &&
              row['media_type'] == 'IMAGE' &&
              row['local_path'] == localPath &&
              row['byte_size'] == byteSize &&
              row['content_type'] == contentType &&
              row['deleted_at'] == null) {
            return ImageMedia.fromRow(row);
          }
          throw const ImageImportException(
            '这次照片导入已失效，请重新选择',
            code: 'operation_conflict',
          );
        }
        final order = Sqflite.firstIntValue(
          await tx.rawQuery(
            'SELECT COALESCE(MAX(sort_order), -1) + 1 FROM media WHERE trip_id = ? AND event_id = ?',
            [tripId, eventId],
          ),
        )!;
        final row = <String, Object?>{
          'id': operationId,
          'trip_id': tripId,
          'event_id': eventId,
          'media_type': 'IMAGE',
          'local_path': localPath,
          'byte_size': byteSize,
          'content_type': contentType,
          'object_key': null,
          'captured_at': null,
          'sort_order': order,
          'updated_at': _clock().millisecondsSinceEpoch,
        };
        await tx.insert('media', row);
        return ImageMedia.fromRow(row);
      });
    } on ImageImportException {
      rethrow;
    } catch (_) {
      throw const ImageImportException('照片保存失败，请重试', code: 'database_failed');
    } finally {
      releaseFile?.call();
    }
  }

  /// 补偿只允许删除本次文件，任何已有记录引用都保留给后续清理规则
  Future<bool> isPathReferenced(String localPath) async =>
      (await _database.query(
        'media',
        columns: ['id'],
        where: 'local_path = ?',
        whereArgs: [localPath],
        limit: 1,
      )).isNotEmpty;

  Future<void> _validateTarget(
    DatabaseExecutor db,
    String tripId,
    String eventId,
  ) async {
    final rows = await db.rawQuery(
      '''
      SELECT e.id FROM place_event e JOIN trip t ON t.id = e.trip_id
      WHERE t.id = ? AND e.id = ? AND t.deleted_at IS NULL AND e.deleted_at IS NULL
      ''',
      [tripId, eventId],
    );
    if (rows.isEmpty) {
      throw const ImageImportException(
        '旅程或地点已删除，无法添加照片',
        code: 'target_invalid',
      );
    }
  }
}
