import 'package:sqflite/sqflite.dart';

import '../../media/domain/image_media.dart';
import '../domain/trip.dart';
import '../domain/journey_time.dart';
import '../domain/trip_history.dart';
import 'trip_repository.dart';

/// 复用共享连接，历史查询与封面写入独立于旅程生命周期
final class TripHistoryRepository {
  TripHistoryRepository(this._database);
  final Database _database;

  // 所有子查询均走旅程/事件索引，只回传当前页的元数据
  static const _projection = <String>[
    't.*',
    '(SELECT COUNT(*) FROM place_event e WHERE e.trip_id = t.id AND e.deleted_at IS NULL) AS event_count',
    "(SELECT COUNT(*) FROM place_event e WHERE e.trip_id = t.id AND e.deleted_at IS NULL AND e.category = 'FOOD') AS food_count",
    "(SELECT COUNT(*) FROM place_event e WHERE e.trip_id = t.id AND e.deleted_at IS NULL AND e.category = 'SIGHT') AS sight_count",
    '(SELECT COUNT(*) FROM media m JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id WHERE m.trip_id = t.id AND m.deleted_at IS NULL AND e.deleted_at IS NULL) AS media_count',
    '(SELECT media_id FROM trip_cover WHERE trip_id = t.id) AS cover_id',
  ];

  Future<TripHistoryPage> list({
    TripHistoryFilter filter = const TripHistoryFilter(),
    TripHistoryCursor? after,
    int limit = 30,
  }) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    final condition = _condition(filter);
    final arguments = [...condition.arguments];
    var where = condition.sql;
    if (after != null) {
      // 外层时间上界让 SQLite 可直接使用范围索引，不从第一页反复扫描
      where += ' AND t.started_at <= ? AND (t.started_at < ? OR t.id > ?)';
      arguments.addAll([after.startedAt, after.startedAt, after.id]);
    }
    final rows = await _database.query(
      'trip t',
      columns: _projection,
      where: where,
      whereArgs: arguments,
      orderBy: 't.started_at DESC, t.id ASC',
      limit: limit + 1,
    );
    final visible = rows.take(limit).toList();
    final items = await _items(visible);
    return TripHistoryPage(
      items,
      rows.length > limit
          ? TripHistoryCursor(
              visible.last['started_at'] as int,
              visible.last['id'] as String,
            )
          : null,
    );
  }

  /// 主页和旅记复用同一投影，一批取封面，不改变既有 listEnded 接口
  Future<Map<String, TripHistoryItem>> summaries(List<String> tripIds) async {
    if (tripIds.isEmpty) return {};
    if (tripIds.length > 100) throw ArgumentError('旅程摘要每批最多 100 条');
    final rows = await _database.query(
      'trip t',
      columns: _projection,
      where:
          't.deleted_at IS NULL AND t.id IN (${List.filled(tripIds.length, '?').join(',')})',
      whereArgs: tripIds,
    );
    return {for (final item in await _items(rows)) item.trip.id: item};
  }

  Future<TripHistoryStatistics> statistics(TripHistoryFilter filter) async {
    final condition = _condition(filter);
    final row = (await _database.rawQuery('''
      WITH filtered AS (SELECT t.id, t.city_name FROM trip t WHERE ${condition.sql})
      SELECT (SELECT COUNT(*) FROM filtered) AS trips,
        (SELECT COUNT(DISTINCT city_name) FROM filtered WHERE city_name IS NOT NULL) AS cities,
        (SELECT COUNT(*) FROM place_event e JOIN filtered f ON f.id = e.trip_id
         WHERE e.deleted_at IS NULL) AS events
    ''', condition.arguments)).single;
    return TripHistoryStatistics(
      trips: row['trips'] as int,
      events: row['events'] as int,
      cities: row['cities'] as int,
    );
  }

  /// 城市选项只取有效旅程已保存的真实标签，不从标题猜测或预置热门城市
  Future<List<String>> cities() async => (await _database.rawQuery('''
    SELECT DISTINCT city_name FROM trip WHERE deleted_at IS NULL
      AND city_name IS NOT NULL AND TRIM(city_name) <> '' ORDER BY city_name
  ''')).map((row) => row['city_name'] as String).toList();

  Future<List<TripHistoryItem>> _items(List<Map<String, Object?>> rows) async {
    final ids = rows
        .map((row) => row['cover_id'])
        .whereType<String>()
        .toSet()
        .toList();
    final covers = <String, ImageMedia>{};
    if (ids.isNotEmpty) {
      final saved = await _database.rawQuery('''
        SELECT m.* FROM media m
        JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
        JOIN trip t ON t.id = m.trip_id
        WHERE m.id IN (${List.filled(ids.length, '?').join(',')})
        AND m.media_type = 'IMAGE' AND m.deleted_at IS NULL
        AND e.deleted_at IS NULL AND t.deleted_at IS NULL
      ''', ids);
      for (final row in saved) {
        covers[row['id'] as String] = ImageMedia.fromRow(row);
      }
    }
    return [
      for (final row in rows)
        TripHistoryItem(
          trip: Trip.fromRow(row),
          events: row['event_count'] as int,
          food: row['food_count'] as int,
          sights: row['sight_count'] as int,
          media: row['media_count'] as int,
          coverId: row['cover_id'] as String?,
          cover: covers[row['cover_id']]?.tripId == row['id']
              ? covers[row['cover_id']]
              : null,
        ),
    ];
  }

  /// 候选仅返回本旅程有效照片元数据，按 ID 游标分页而不扫描磁盘
  Future<List<ImageMedia>> coverCandidates(
    String tripId, {
    String? after,
    int limit = 24,
  }) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    return (await _database.rawQuery(
      '''
      SELECT m.* FROM media m
      JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
      JOIN trip t ON t.id = m.trip_id
      WHERE t.id = ? AND t.deleted_at IS NULL AND e.deleted_at IS NULL
        AND m.deleted_at IS NULL AND m.media_type = 'IMAGE'
        ${after == null ? '' : 'AND m.id > ?'}
      ORDER BY m.id LIMIT ?
    ''',
      [tripId, ?after, limit],
    )).map(ImageMedia.fromRow).toList();
  }

  /// 提交时复核父对象和媒体归属，失效读取不自动清除用户关联
  Future<void> setCover(String tripId, String? mediaId) async {
    await _database.transaction((tx) async {
      final trips = await tx.query(
        'trip',
        columns: ['id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [tripId],
      );
      if (trips.isEmpty) throw const TripNotFoundException();
      if (mediaId == null) {
        await tx.delete(
          'trip_cover',
          where: 'trip_id = ?',
          whereArgs: [tripId],
        );
        return;
      }
      final candidates = await tx.rawQuery(
        '''
        SELECT m.id FROM media m JOIN place_event e ON e.id = m.event_id AND e.trip_id = m.trip_id
        WHERE m.id = ? AND m.trip_id = ? AND m.media_type = 'IMAGE'
          AND m.deleted_at IS NULL AND e.deleted_at IS NULL
      ''',
        [mediaId, tripId],
      );
      if (candidates.isEmpty) {
        throw const TripValidationException('这张照片已失效或不属于本旅程');
      }
      // 兼容 Android 低版本 SQLite，不依赖 3.24 才新增的 UPSERT
      final changed = await tx.update(
        'trip_cover',
        {'media_id': mediaId},
        where: 'trip_id = ?',
        whereArgs: [tripId],
      );
      if (changed == 0) {
        await tx.insert('trip_cover', {'trip_id': tripId, 'media_id': mediaId});
      }
    });
  }
}

/// 全部输入都经占位符传入，LIKE 通配字符按字面匹配
({String sql, List<Object?> arguments}) _condition(TripHistoryFilter filter) {
  final clauses = ['t.deleted_at IS NULL'];
  final arguments = <Object?>[];
  final search = filter.search.trim();
  if (search.isNotEmpty) {
    final literal = search
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    clauses.add(
      r"(t.title LIKE ? ESCAPE '\' OR t.city_name LIKE ? ESCAPE '\' OR EXISTS (SELECT 1 FROM place_event e WHERE e.trip_id = t.id AND e.deleted_at IS NULL AND e.place_name LIKE ? ESCAPE '\'))",
    );
    arguments.addAll(['%$literal%', '%$literal%', '%$literal%']);
  }
  if (filter.unmarkedCity) {
    clauses.add('t.city_name IS NULL');
  } else if (filter.cityName != null) {
    clauses.add('t.city_name = ?');
    arguments.add(filter.cityName);
  }
  if (filter.startDate != null ||
      filter.endDate != null ||
      filter.period != TripHistoryPeriod.all) {
    final shanghai = _dateBounds(filter, 'Asia/Shanghai');
    final utc = _dateBounds(filter, 'UTC');
    // 先给索引一个宽范围，再用时区分支精确过滤，不对 started_at 做函数计算
    if (shanghai.start != null) {
      clauses.add('t.started_at >= ?');
      arguments.add(shanghai.start! < utc.start! ? shanghai.start : utc.start);
    }
    if (utc.end != null) {
      clauses.add('t.started_at < ?');
      arguments.add(shanghai.end! > utc.end! ? shanghai.end : utc.end);
    }
    final branches = <String>[];
    for (final entry in [
      ("t.time_zone = 'Asia/Shanghai'", shanghai),
      ("t.time_zone <> 'Asia/Shanghai'", utc),
    ]) {
      final conditions = [entry.$1];
      if (entry.$2.start != null) {
        conditions.add('t.started_at >= ?');
        arguments.add(entry.$2.start);
      }
      if (entry.$2.end != null) {
        conditions.add('t.started_at < ?');
        arguments.add(entry.$2.end);
      }
      branches.add('(${conditions.join(' AND ')})');
    }
    clauses.add('(${branches.join(' OR ')})');
  }
  return (sql: clauses.join(' AND '), arguments: arguments);
}

/// 仅使用已确认的固定时区支持，未知时区由调用处归入明确的 UTC 回退分支
({int? start, int? end}) _dateBounds(
  TripHistoryFilter filter,
  String timeZone,
) {
  var start = filter.startDate, end = filter.endDate;
  if (filter.period != TripHistoryPeriod.all) {
    final wall = journeyWallTime(
      filter.referenceTime ?? DateTime.now(),
      timeZone,
    );
    final first = switch (filter.period) {
      TripHistoryPeriod.week => DateTime.utc(
        wall.year,
        wall.month,
        wall.day - 6,
      ),
      TripHistoryPeriod.month => DateTime.utc(wall.year, wall.month),
      TripHistoryPeriod.year => DateTime.utc(wall.year),
      TripHistoryPeriod.all => throw StateError('日期条件无效'),
    };
    start = JourneyDate(first.year, first.month, first.day);
    end = JourneyDate(wall.year, wall.month, wall.day);
  }
  return (
    start: start == null
        ? null
        : journeyWallTimeToUtc(start, 0, 0, timeZone).millisecondsSinceEpoch,
    end: end == null
        ? null
        : journeyWallTimeToUtc(
            JourneyDate(end.year, end.month, end.day + 1),
            0,
            0,
            timeZone,
          ).millisecondsSinceEpoch,
  );
}
