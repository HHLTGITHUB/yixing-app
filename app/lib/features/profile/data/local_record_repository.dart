import 'package:sqflite/sqflite.dart';

import '../domain/local_record_summary.dart';

final class LocalRecordStorageException implements Exception {
  const LocalRecordStorageException();
}

/// 只读取统计值，不把旅程或文字内容载入内存
class LocalRecordRepository {
  const LocalRecordRepository(this._database);

  final Database _database;

  /// 一条 SQLite 查询读取四项本机记录数量
  Future<LocalRecordSummary> readSummary() async {
    try {
      // 单条查询内读取各项计数，避免不同统计对应不同数据库状态
      final rows = await _database.rawQuery('''
        SELECT
          (SELECT COUNT(*) FROM trip WHERE deleted_at IS NULL) AS trip_count,
          (SELECT COUNT(*) FROM trip
            WHERE deleted_at IS NULL AND status IN ('ACTIVE', 'PAUSED'))
            AS open_trip_count,
          (SELECT COUNT(*) FROM trip
            WHERE deleted_at IS NULL AND status = 'ENDED') AS ended_trip_count,
          (SELECT COUNT(*) FROM place_event AS event
            INNER JOIN trip ON trip.id = event.trip_id
            WHERE event.deleted_at IS NULL AND trip.deleted_at IS NULL)
            AS place_event_count
      ''');
      return LocalRecordSummary.fromRow(rows.single);
    } on DatabaseException {
      throw const LocalRecordStorageException();
    }
  }
}
