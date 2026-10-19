import '../../media/data/local_media_cleanup.dart';
import 'package:characters/characters.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/utils/uuid_v4.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';

sealed class PlaceEventRepositoryException implements Exception {
  const PlaceEventRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class PlaceEventValidationException
    extends PlaceEventRepositoryException {
  const PlaceEventValidationException(super.message);
}

final class PlaceEventTripNotFoundException
    extends PlaceEventRepositoryException {
  const PlaceEventTripNotFoundException() : super('旅程不存在或已删除');
}

final class PlaceEventNotFoundException extends PlaceEventRepositoryException {
  const PlaceEventNotFoundException() : super('地点记录不存在或已删除');
}

final class PlaceEventConflictException extends PlaceEventRepositoryException {
  const PlaceEventConflictException() : super('地点记录 ID 已被其他内容使用');
}

final class PlaceEventDeviceTimeRollbackException
    extends PlaceEventRepositoryException {
  const PlaceEventDeviceTimeRollbackException()
    : super('设备时间早于地点已有记录，请校正系统时间后重试');
}

final class UnsupportedJourneyTimeZoneException
    extends PlaceEventRepositoryException {
  const UnsupportedJourneyTimeZoneException()
    : super('该旅程时区暂不支持新增或编辑时间，可继续按 UTC 查看');
}

final class PlaceEventStorageException extends PlaceEventRepositoryException {
  const PlaceEventStorageException() : super('地点记录保存失败，请稍后重试');
}

/// 地点事件的数据入口，归属、时间和软删除规则都在 SQLite 事务中校验
class PlaceEventRepository {
  /// 未注入测试 ID 时使用共用 UUID v4 生成稳定事件 ID
  PlaceEventRepository(
    this._database, {
    DateTime Function()? clock,
    this.cleanup,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? newUuidV4;

  // 应用启动时创建的共享 SQLite 连接
  final Database _database;
  final LocalMediaCleanup? cleanup;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  String newEventId() => _idGenerator();

  /// 记录页只读概览：同一快照统计有效事件，按到达时间和 ID 倒序取最近 1～20 条
  /// 最近记录不读取备忘录与评价长文本，归属失效和存储失败沿用已有异常
  Future<({int total, List<PlaceEvent> recent})> overview(
    String tripId, {
    int limit = 5,
  }) async {
    if (limit < 1 || limit > 20) {
      throw const PlaceEventValidationException('最近记录数量必须在 1～20 之间');
    }
    try {
      return await _database.transaction((transaction) async {
        await _loadTrip(transaction, tripId);
        final total = Sqflite.firstIntValue(
          await transaction.rawQuery(
            'SELECT COUNT(*) FROM place_event WHERE trip_id = ? AND deleted_at IS NULL',
            [tripId],
          ),
        )!;
        final rows = await transaction.query(
          'place_event',
          columns: [
            'id',
            'trip_id',
            'place_name',
            'category',
            'source',
            'confirmation',
            'latitude',
            'longitude',
            'coordinate_system',
            'arrived_at',
            'departed_at',
            'version',
            'updated_at',
          ],
          where: 'trip_id = ? AND deleted_at IS NULL',
          whereArgs: [tripId],
          orderBy: 'arrived_at DESC, id DESC',
          limit: limit,
        );
        return (
          total: total,
          recent: rows.map(PlaceEvent.fromRow).toList(growable: false),
        );
      });
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<List<JourneyDate>> listDates(String tripId) async {
    try {
      final trip = await _loadTrip(_database, tripId);
      // 日期列表只读取到达时间，不加载长文本
      final rows = await _database.query(
        'place_event',
        columns: ['arrived_at'],
        where: 'trip_id = ? AND deleted_at IS NULL',
        whereArgs: [tripId],
        orderBy: 'arrived_at DESC, id DESC',
      );
      final dates = <JourneyDate>[];
      final seen = <JourneyDate>{};
      for (final row in rows) {
        // 使用旅程时区归组，未知时区按已标注的 UTC 兜底
        final date = journeyDateFromUtc(
          DateTime.fromMillisecondsSinceEpoch(
            row['arrived_at'] as int,
            isUtc: true,
          ),
          trip.timeZone,
        );
        if (seen.add(date)) dates.add(date);
      }
      return dates;
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<PlaceEventPage> listByDate(
    String tripId,
    JourneyDate date, {
    PlaceEventCursor? after,
    int pageSize = 50,
  }) async {
    if (pageSize < 1 || pageSize > 100) {
      throw const PlaceEventValidationException('每页数量必须在 1～100 之间');
    }
    try {
      final trip = await _loadTrip(_database, tripId);
      final queryTimeZone = journeyTimeZoneOffset(trip.timeZone) == null
          ? 'UTC'
          : trip.timeZone;
      // 日期边界统一转成 UTC，查询保持左闭右开
      final range = journeyDateUtcRange(date, queryTimeZone);
      final conditions = <String>[
        'trip_id = ?',
        'deleted_at IS NULL',
        'arrived_at >= ?',
        'arrived_at < ?',
      ];
      final arguments = <Object?>[
        tripId,
        range.start.millisecondsSinceEpoch,
        range.end.millisecondsSinceEpoch,
      ];
      if (after != null) {
        conditions.add('(arrived_at > ? OR (arrived_at = ? AND id > ?))');
        arguments.addAll([
          after.arrivedAt.millisecondsSinceEpoch,
          after.arrivedAt.millisecondsSinceEpoch,
          after.id,
        ]);
      }
      final rows = await _database.query(
        'place_event',
        where: conditions.join(' AND '),
        whereArgs: arguments,
        orderBy: 'arrived_at, id',
        limit: pageSize + 1,
      );
      final hasMore = rows.length > pageSize;
      final pageRows = hasMore ? rows.take(pageSize) : rows;
      final items = pageRows.map(PlaceEvent.fromRow).toList(growable: false);
      final last = items.lastOrNull;
      return PlaceEventPage(
        items: items,
        nextCursor: hasMore && last != null
            ? PlaceEventCursor(arrivedAt: last.arrivedAt, id: last.id)
            : null,
      );
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<PlaceEvent> getById(String tripId, String eventId) async {
    try {
      await _loadTrip(_database, tripId);
      final rows = await _database.query(
        'place_event',
        where: 'trip_id = ? AND id = ? AND deleted_at IS NULL',
        whereArgs: [tripId, eventId],
        limit: 1,
      );
      if (rows.isEmpty) throw const PlaceEventNotFoundException();
      return PlaceEvent.fromRow(rows.single);
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<PlaceEvent> create(
    String tripId,
    String eventId,
    PlaceEventInput input,
  ) async {
    if (!_uuidV4Pattern.hasMatch(eventId)) {
      throw const PlaceEventValidationException('地点记录 ID 不是有效的 UUID v4');
    }
    final normalized = _normalizeInput(input);
    try {
      return await _database.transaction((transaction) async {
        final trip = await _loadTrip(transaction, tripId);
        _ensureEditableTimeZone(trip);

        final existingRows = await transaction.query(
          'place_event',
          where: 'id = ?',
          whereArgs: [eventId],
          limit: 1,
        );
        if (existingRows.isNotEmpty) {
          final row = existingRows.single;
          if (row['trip_id'] == tripId &&
              row['deleted_at'] == null &&
              _matchesCreate(row, normalized)) {
            return PlaceEvent.fromRow(row);
          }
          throw const PlaceEventConflictException();
        }

        final now = _clock().toUtc();
        _validateClock(now, trip.updatedAt);
        _validateTimeRange(trip, normalized, now);
        final row = <String, Object?>{
          'id': eventId,
          'trip_id': tripId,
          'place_name': normalized.placeName,
          'category': _categoryValue(normalized.category),
          'source': 'MANUAL',
          'confirmation': 'CONFIRMED',
          'latitude': null,
          'longitude': null,
          'coordinate_system': 'WGS84',
          'arrived_at': normalized.arrivedAt.millisecondsSinceEpoch,
          'departed_at': normalized.departedAt?.millisecondsSinceEpoch,
          'memo': normalized.memo,
          'review': normalized.review,
          'version': 0,
          'updated_at': now.millisecondsSinceEpoch,
          'deleted_at': null,
        };
        await transaction.insert('place_event', row);
        return PlaceEvent.fromRow(row);
      });
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<PlaceEvent> update(
    String tripId,
    String eventId,
    PlaceEventInput input,
  ) async {
    final normalized = _normalizeInput(input);
    try {
      return await _database.transaction((transaction) async {
        final trip = await _loadTrip(transaction, tripId);
        _ensureEditableTimeZone(trip);
        final rows = await transaction.query(
          'place_event',
          where: 'trip_id = ? AND id = ? AND deleted_at IS NULL',
          whereArgs: [tripId, eventId],
          limit: 1,
        );
        if (rows.isEmpty) throw const PlaceEventNotFoundException();
        final existing = PlaceEvent.fromRow(rows.single);
        if (existing.source != PlaceEventSource.manual) {
          throw const PlaceEventValidationException('自动识别记录暂不支持编辑');
        }

        final now = _clock().toUtc();
        _validateClock(
          now,
          existing.updatedAt.isAfter(trip.updatedAt)
              ? existing.updatedAt
              : trip.updatedAt,
        );
        _validateTimeRange(trip, normalized, now);

        // 只更新表单字段，坐标、来源、确认状态和版本保持原样
        final updatedRows = await transaction.update(
          'place_event',
          {
            'place_name': normalized.placeName,
            'category': _categoryValue(normalized.category),
            'arrived_at': normalized.arrivedAt.millisecondsSinceEpoch,
            'departed_at': normalized.departedAt?.millisecondsSinceEpoch,
            'memo': normalized.memo,
            'review': normalized.review,
            'updated_at': now.millisecondsSinceEpoch,
          },
          where: 'trip_id = ? AND id = ? AND source = ? AND deleted_at IS NULL',
          whereArgs: [tripId, eventId, 'MANUAL'],
        );
        if (updatedRows != 1) throw const PlaceEventNotFoundException();
        final updated = await transaction.query(
          'place_event',
          where: 'trip_id = ? AND id = ?',
          whereArgs: [tripId, eventId],
          limit: 1,
        );
        return PlaceEvent.fromRow(updated.single);
      });
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }

  Future<PlaceEvent> delete(String tripId, String eventId) async {
    try {
      final deleted = await _database.transaction((transaction) async {
        final trip = await _loadTrip(transaction, tripId);
        final rows = await transaction.query(
          'place_event',
          where: 'trip_id = ? AND id = ?',
          whereArgs: [tripId, eventId],
          limit: 1,
        );
        if (rows.isEmpty) throw const PlaceEventNotFoundException();
        final row = rows.single;
        final existing = PlaceEvent.fromRow(row);
        if (row['deleted_at'] != null) return existing;

        final now = _clock().toUtc();
        _validateClock(
          now,
          existing.updatedAt.isAfter(trip.updatedAt)
              ? existing.updatedAt
              : trip.updatedAt,
        );
        final updatedRows = await transaction.update(
          'place_event',
          {
            'deleted_at': now.millisecondsSinceEpoch,
            'updated_at': now.millisecondsSinceEpoch,
          },
          where: 'trip_id = ? AND id = ? AND deleted_at IS NULL',
          whereArgs: [tripId, eventId],
        );
        if (updatedRows != 1) throw const PlaceEventStorageException();
        return existing;
      });
      // 关联行保留为重试依据，不依赖页面存活来完成清理
      await cleanup?.run(tripId: tripId, eventId: eventId);
      return deleted;
    } on PlaceEventRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const PlaceEventStorageException();
    }
  }
}

final RegExp _uuidV4Pattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
);

Future<Trip> _loadTrip(DatabaseExecutor database, String tripId) async {
  final rows = await database.query(
    'trip',
    where: 'id = ? AND deleted_at IS NULL',
    whereArgs: [tripId],
    limit: 1,
  );
  if (rows.isEmpty) throw const PlaceEventTripNotFoundException();
  return Trip.fromRow(rows.single);
}

void _ensureEditableTimeZone(Trip trip) {
  if (journeyTimeZoneOffset(trip.timeZone) == null) {
    throw const UnsupportedJourneyTimeZoneException();
  }
}

PlaceEventInput _normalizeInput(PlaceEventInput input) {
  final placeName = input.placeName.trim();
  final memo = _normalizeOptional(input.memo);
  final review = _normalizeOptional(input.review);
  if (placeName.isEmpty) {
    throw const PlaceEventValidationException('请输入地点名称');
  }
  if (placeName.characters.length > 120) {
    throw const PlaceEventValidationException('地点名称不能超过 120 个字符');
  }
  if (memo != null && memo.characters.length > 5000) {
    throw const PlaceEventValidationException('备忘录不能超过 5000 个字符');
  }
  if (review != null && review.characters.length > 2000) {
    throw const PlaceEventValidationException('个人评价不能超过 2000 个字符');
  }
  return PlaceEventInput(
    placeName: placeName,
    category: input.category,
    arrivedAt: input.arrivedAt.toUtc(),
    departedAt: input.departedAt?.toUtc(),
    memo: memo,
    review: review,
  );
}

String? _normalizeOptional(String? value) {
  final normalized = value?.trim();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

void _validateClock(DateTime now, DateTime earliest) {
  if (now.isBefore(earliest)) {
    throw const PlaceEventDeviceTimeRollbackException();
  }
}

void _validateTimeRange(Trip trip, PlaceEventInput input, DateTime now) {
  if (input.arrivedAt.isBefore(trip.startedAt)) {
    throw const PlaceEventValidationException('到达时间不能早于旅程开始时间');
  }
  if (input.arrivedAt.isAfter(now)) {
    throw const PlaceEventValidationException('到达时间不能晚于当前时间');
  }
  if (input.departedAt case final departedAt?) {
    if (departedAt.isBefore(input.arrivedAt)) {
      throw const PlaceEventValidationException('离开时间不能早于到达时间');
    }
    if (departedAt.isAfter(now)) {
      throw const PlaceEventValidationException('离开时间不能晚于当前时间');
    }
  }
  if (trip.status == TripStatus.ended) {
    if (trip.endedAt case final endedAt?) {
      if (input.arrivedAt.isAfter(endedAt) ||
          (input.departedAt?.isAfter(endedAt) ?? false)) {
        throw const PlaceEventValidationException('地点时间不能晚于旅程结束时间');
      }
    }
  }
}

bool _matchesCreate(Map<String, Object?> row, PlaceEventInput input) =>
    row['source'] == 'MANUAL' &&
    row['confirmation'] == 'CONFIRMED' &&
    row['place_name'] == input.placeName &&
    row['category'] == _categoryValue(input.category) &&
    row['arrived_at'] == input.arrivedAt.millisecondsSinceEpoch &&
    row['departed_at'] == input.departedAt?.millisecondsSinceEpoch &&
    row['memo'] == input.memo &&
    row['review'] == input.review;

String _categoryValue(PlaceCategory category) => switch (category) {
  PlaceCategory.sight => 'SIGHT',
  PlaceCategory.food => 'FOOD',
  PlaceCategory.stay => 'STAY',
  PlaceCategory.other => 'OTHER',
};
