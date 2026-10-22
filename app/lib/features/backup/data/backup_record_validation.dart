import 'package:sqflite/sqflite.dart';

import '../../journeys/domain/place_event.dart';
import '../../journeys/domain/trip.dart';
import '../../media/domain/image_media.dart';
import '../../media/domain/video_media.dart';

/// 导出和恢复共用 v7 列类型与领域读取校验，不依赖 SQLite 的宽松类型转换
class BackupRecordValidation {
  BackupRecordValidation._(this._columns);
  static const tables = [
    'trip',
    'place_event',
    'tracking_segment',
    'track_point',
    'media',
    'trip_cover',
  ];
  final Map<String, List<Map<String, Object?>>> _columns;

  static Future<BackupRecordValidation> load(DatabaseExecutor db) async {
    final columns = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      columns[table] = await db.rawQuery('PRAGMA table_info($table)');
    }
    return BackupRecordValidation._(columns);
  }

  void validate(String table, Map<String, Object?> row) {
    final columns = _columns[table];
    if (columns == null ||
        row.length != columns.length ||
        columns.any((c) => !row.containsKey(c['name']))) {
      throw const FormatException('备份表或列无效');
    }
    for (final column in columns) {
      final name = column['name'] as String;
      final value = row[name];
      if (value == null) {
        if (column['notnull'] == 1 || column['pk'] != 0) {
          throw FormatException('备份必填字段无效：$table.$name');
        }
        continue;
      }
      final validType = switch (column['type']) {
        'TEXT' => value is String,
        'INTEGER' => value is int,
        'REAL' => value is num && value.isFinite,
        _ => false,
      };
      if (!validType) throw FormatException('备份字段类型无效：$table.$name');
      if ((name == 'id' || name.endsWith('_id')) &&
          (value is! String ||
              value.trim().isEmpty ||
              value.contains('\u0000'))) {
        throw FormatException('备份稳定 ID 无效：$table.$name');
      }
      // 包括可空拍摄/结束/删除时间，保持 Dart DateTime 可表示的完整毫秒范围
      if (name.endsWith('_at') &&
          (value is! int ||
              value < -8640000000000000 ||
              value > 8640000000000000)) {
        throw FormatException('备份时间范围无效：$table.$name');
      }
    }
    // 保留未知时区、旧可空字段和非 UUID 历史 ID，只核实现有读取契约
    switch (table) {
      case 'trip':
        Trip.fromRow(row);
      case 'place_event':
        PlaceEvent.fromRow(row);
      case 'media':
        if (row['media_type'] == 'IMAGE') {
          ImageMedia.fromRow(row);
        } else {
          final media = VideoMedia.fromRow(row);
          if (media.metadata case final metadata?) {
            if (metadata.width <= 0 ||
                metadata.height <= 0 ||
                metadata.durationMs < 0) {
              throw const FormatException('备份视频元数据无效');
            }
          }
        }
    }
  }
}
