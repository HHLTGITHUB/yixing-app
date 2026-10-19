import '../../media/data/local_media_cleanup.dart';
import 'package:characters/characters.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/utils/uuid_v4.dart';
import '../domain/trip.dart';
import 'trip_history_repository.dart';

/// 旅程业务错误，页面直接展示这里的明确提示
sealed class TripRepositoryException implements Exception {
  const TripRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class TripValidationException extends TripRepositoryException {
  const TripValidationException(super.message);
}

final class OpenTripExistsException extends TripRepositoryException {
  const OpenTripExistsException(this.trip) : super('已有未结束的旅程');

  final Trip trip;
}

final class TripNotFoundException extends TripRepositoryException {
  const TripNotFoundException() : super('旅程不存在或已删除');
}

final class InvalidTripTransitionException extends TripRepositoryException {
  const InvalidTripTransitionException() : super('当前状态不允许执行此操作');
}

final class TripDeletionNotAllowedException extends TripRepositoryException {
  const TripDeletionNotAllowedException() : super('请先结束旅程，再删除记录');
}

final class DeviceTimeRollbackException extends TripRepositoryException {
  const DeviceTimeRollbackException() : super('设备时间早于旅程已有记录，请校正系统时间后重试');
}

final class TripStorageException extends TripRepositoryException {
  const TripStorageException() : super('本机记录保存失败，请稍后重试');
}

/// 旅程的数据入口，创建和状态变化都在事务中完成
final class TripRepository {
  /// 未注入测试 ID 时使用共用 UUID v4 生成稳定旅程 ID
  TripRepository(
    this._database, {
    DateTime Function()? clock,
    this.cleanup,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? newUuidV4;

  // 由应用启动时创建的共享 SQLite 连接
  final Database _database;
  final LocalMediaCleanup? cleanup;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  /// 历史页和跨页封面共用连接，不影响旅程生命周期接口
  late final history = TripHistoryRepository(_database);

  /// 手动城市是旅程标签，修改不申请定位或改变地点与采集状态
  Future<void> setCity(String id, String? cityName) async {
    final normalized = cityName?.trim();
    final value = normalized == null || normalized.isEmpty ? null : normalized;
    if (value != null &&
        (value.characters.length > 40 ||
            RegExp(
              r'[\u0000-\u001F\u007F-\u009F\u2028\u2029]',
            ).hasMatch(cityName!))) {
      throw const TripValidationException('城市标签最多 40 个字符，不能包含换行或控制字符');
    }
    try {
      await _database.transaction((tx) async {
        final rows = await tx.query(
          'trip',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) throw const TripNotFoundException();
        if (rows.single['city_name'] == value) return;
        final trip = Trip.fromRow(rows.single);
        final now = _clock().toUtc();
        if (now.isBefore(trip.startedAt) ||
            now.isBefore(trip.updatedAt) ||
            trip.endedAt != null && now.isBefore(trip.endedAt!)) {
          throw const DeviceTimeRollbackException();
        }
        await tx.update(
          'trip',
          {'city_name': value, 'updated_at': now.millisecondsSinceEpoch},
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id],
        );
      });
    } on TripRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<Trip> create(String title, {String timeZone = 'Asia/Shanghai'}) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw const TripValidationException('请输入旅程名称');
    }
    if (normalizedTitle.characters.length > 120) {
      throw const TripValidationException('旅程名称不能超过 120 个字符');
    }
    if (!_isIanaTimeZone(timeZone)) {
      throw const TripValidationException('旅程时区不是有效的 IANA 标识');
    }

    // 创建时间同时用于开始和更新时间，SQLite 统一保存 UTC 毫秒
    final now = _clock().toUtc();
    final row = <String, Object?>{
      'id': _idGenerator(),
      'owner_id': null,
      'title': normalizedTitle,
      'status': 'ACTIVE',
      'time_zone': timeZone,
      'started_at': now.millisecondsSinceEpoch,
      'ended_at': null,
      'version': 0,
      'updated_at': now.millisecondsSinceEpoch,
      'deleted_at': null,
      'sync_state': 'LOCAL',
    };

    try {
      await _database.transaction((transaction) async {
        // 事务先检查便于给出当前旅程，唯一索引负责拦截并发写入
        final currentRows = await transaction.query(
          'trip',
          where: "status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL",
          limit: 1,
        );
        if (currentRows.isNotEmpty) {
          throw OpenTripExistsException(Trip.fromRow(currentRows.single));
        }
        await transaction.insert('trip', row);
      });
      return Trip.fromRow(row);
    } on TripRepositoryException {
      rethrow;
    } on DatabaseException {
      // 其他连接可能在事务检查后先完成创建，再读取一次并引导进入
      final current = await _findCurrentAfterConflict();
      if (current != null) {
        throw OpenTripExistsException(current);
      }
      throw const TripStorageException();
    }
  }

  /// 首页只读聚合，不使用最近 50 条列表估算总量
  Future<({int weeklyTrips, int events})> homeStatistics() async {
    final local = _clock().toLocal();
    // 用本地日历构造两端，避免夏令时切换周被固定 168 小时截断
    final start = DateTime(
      local.year,
      local.month,
      local.day - local.weekday + 1,
    );
    final end = DateTime(start.year, start.month, start.day + 7);
    final rows = await _database.rawQuery(
      '''
      SELECT
        (SELECT COUNT(*) FROM trip
         WHERE deleted_at IS NULL AND started_at >= ? AND started_at < ?)
          AS weekly_trips,
        (SELECT COUNT(*) FROM place_event e
         INNER JOIN trip t ON t.id = e.trip_id
         WHERE e.deleted_at IS NULL AND t.deleted_at IS NULL) AS events
      ''',
      [
        start.toUtc().millisecondsSinceEpoch,
        end.toUtc().millisecondsSinceEpoch,
      ],
    );
    return (
      weeklyTrips: rows.single['weekly_trips'] as int,
      events: rows.single['events'] as int,
    );
  }

  Future<Trip?> getCurrent() async {
    final openTrips = await listOpen();
    return openTrips.isEmpty ? null : openTrips.first;
  }

  Future<List<Trip>> listOpen() async {
    try {
      final rows = await _database.query(
        'trip',
        where: "status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL",
        orderBy: 'updated_at DESC, id',
      );
      return rows.map(Trip.fromRow).toList(growable: false);
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<List<Trip>> listEnded() async {
    try {
      final rows = await _database.query(
        'trip',
        where: "status = 'ENDED' AND deleted_at IS NULL",
        orderBy: 'started_at DESC, id',
        limit: 50,
      );
      return rows.map(Trip.fromRow).toList(growable: false);
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<Trip> getById(String id) async {
    try {
      final rows = await _database.query(
        'trip',
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const TripNotFoundException();
      }
      return Trip.fromRow(rows.single);
    } on TripRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<Trip> pause(String id) => _changeStatus(id, TripStatus.paused);

  Future<Trip> resume(String id) => _changeStatus(id, TripStatus.active);

  Future<Trip> end(String id) => _changeStatus(id, TripStatus.ended);

  /// 逻辑删除已结束旅程，不改关联记录或同步标记
  Future<void> deleteEnded(String id) async {
    try {
      await _database.transaction((transaction) async {
        // 在事务内读取最新状态，重复删除保留第一次删除时间
        final rows = await transaction.query(
          'trip',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) throw const TripNotFoundException();
        final row = rows.single;
        if (row['deleted_at'] != null) return;

        final trip = Trip.fromRow(row);
        if (trip.status != TripStatus.ended) {
          throw const TripDeletionNotAllowedException();
        }

        final nowMillis = _clock().toUtc().millisecondsSinceEpoch;
        // 删除时间不能早于任何已保存的旅程时间
        var latestKnownMillis = trip.startedAt.millisecondsSinceEpoch;
        if (trip.updatedAt.millisecondsSinceEpoch > latestKnownMillis) {
          latestKnownMillis = trip.updatedAt.millisecondsSinceEpoch;
        }
        if (trip.endedAt case final endedAt?) {
          if (endedAt.millisecondsSinceEpoch > latestKnownMillis) {
            latestKnownMillis = endedAt.millisecondsSinceEpoch;
          }
        }
        if (nowMillis < latestKnownMillis) {
          throw const DeviceTimeRollbackException();
        }

        // 只给这段已结束旅程写逻辑删除时间，不改关联行或同步字段
        final updatedRows = await transaction.update(
          'trip',
          {'deleted_at': nowMillis, 'updated_at': nowMillis},
          where: "id = ? AND deleted_at IS NULL AND status = 'ENDED'",
          whereArgs: [id],
        );
        if (updatedRows == 1) return;

        final latestRows = await transaction.query(
          'trip',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        if (latestRows.isEmpty) throw const TripNotFoundException();
        if (latestRows.single['deleted_at'] != null) return;
        if (latestRows.single['status'] != 'ENDED') {
          throw const TripDeletionNotAllowedException();
        }
        throw const TripStorageException();
      });
      // 只有删除持久化成功后才释放文件，清理失败不冒充记录删除失败
      await cleanup?.run(tripId: id);
    } on TripRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<Trip> _changeStatus(String id, TripStatus target) async {
    try {
      return await _database.transaction((transaction) async {
        final rows = await transaction.query(
          'trip',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id],
          limit: 1,
        );
        if (rows.isEmpty) {
          throw const TripNotFoundException();
        }

        final trip = Trip.fromRow(rows.single);
        if (trip.status == target) {
          return trip;
        }
        if (!_canTransition(trip.status, target)) {
          throw const InvalidTripTransitionException();
        }

        // 拒绝墙上时钟回拨，避免状态时间早于旅程已有记录
        final nowMillis = _clock().toUtc().millisecondsSinceEpoch;
        final earliestNextTime = trip.updatedAt.isAfter(trip.startedAt)
            ? trip.updatedAt.millisecondsSinceEpoch
            : trip.startedAt.millisecondsSinceEpoch;
        if (nowMillis < earliestNextTime) {
          throw const DeviceTimeRollbackException();
        }

        // 轨迹点和记录段可能由原生服务并发提交，状态事务统一保护时间边界
        final trackBoundary =
            (await transaction.rawQuery(
                  '''
          SELECT MAX(value) AS latest FROM (
            SELECT MAX(recorded_at) AS value FROM track_point WHERE trip_id = ?
            UNION ALL
            SELECT MAX(started_at) AS value FROM tracking_segment WHERE trip_id = ?
          )
        ''',
                  [id, id],
                )).single['latest']
                as int?;
        if (trackBoundary != null && nowMillis < trackBoundary) {
          throw const DeviceTimeRollbackException();
        }

        if (target == TripStatus.ended) {
          // 结束时间不能早于仍保留的地点事实
          final latestEventRows = await transaction.rawQuery(
            '''
            SELECT MAX(
              CASE
                WHEN departed_at IS NOT NULL AND departed_at > arrived_at
                  THEN departed_at
                ELSE arrived_at
              END
            ) AS latest_event_at
            FROM place_event
            WHERE trip_id = ? AND deleted_at IS NULL
            ''',
            [id],
          );
          final latestEventAt =
              latestEventRows.single['latest_event_at'] as int?;
          if (latestEventAt != null && nowMillis < latestEventAt) {
            throw const TripValidationException('结束时间不能早于已有地点记录');
          }
        }

        // 状态和结束时间在同一条更新中落盘，条件状态用于防止并发覆盖
        final updatedRows = await transaction.update(
          'trip',
          {
            'status': _statusValue(target),
            'updated_at': nowMillis,
            if (target == TripStatus.ended) 'ended_at': nowMillis,
          },
          where: 'id = ? AND status = ? AND deleted_at IS NULL',
          whereArgs: [id, _statusValue(trip.status)],
        );
        if (updatedRows != 1) {
          throw const TripStorageException();
        }
        if (target == TripStatus.paused || target == TripStatus.ended) {
          final nextState = target == TripStatus.paused ? 'PAUSED' : 'ENDED';
          await transaction.rawUpdate(
            '''
            UPDATE tracking_segment SET ended_at = COALESCE(ended_at, ?),
              end_reason = COALESCE(end_reason, ?)
            WHERE id = (SELECT current_segment_id FROM tracking_session WHERE trip_id = ?)
          ''',
            [nowMillis, nextState, id],
          );
          await transaction.rawUpdate(
            '''
            UPDATE tracking_session SET state = ?, current_segment_id = NULL,
              enabled = CASE WHEN ? = 'ENDED' THEN 0 ELSE enabled END,
              error = NULL, updated_at = ? WHERE trip_id = ?
          ''',
            [nextState, nextState, nowMillis, id],
          );
        } else if (target == TripStatus.active) {
          await transaction.rawUpdate(
            '''
            UPDATE tracking_session SET state = 'INTERRUPTED', error = '等待重新启动记录',
              updated_at = ? WHERE trip_id = ? AND enabled = 1
          ''',
            [nowMillis, id],
          );
        }
        final updated = await transaction.query(
          'trip',
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        return Trip.fromRow(updated.single);
      });
    } on TripRepositoryException {
      rethrow;
    } on DatabaseException {
      throw const TripStorageException();
    }
  }

  Future<Trip?> _findCurrentAfterConflict() async {
    try {
      return await getCurrent();
    } on TripRepositoryException {
      return null;
    }
  }
}

bool _canTransition(TripStatus current, TripStatus target) => switch (current) {
  TripStatus.active =>
    target == TripStatus.paused || target == TripStatus.ended,
  TripStatus.paused =>
    target == TripStatus.active || target == TripStatus.ended,
  TripStatus.ended => false,
};

String _statusValue(TripStatus status) => switch (status) {
  TripStatus.active => 'ACTIVE',
  TripStatus.paused => 'PAUSED',
  TripStatus.ended => 'ENDED',
};

bool _isIanaTimeZone(String value) {
  if (value == 'UTC') return true;
  final parts = value.split('/');
  return parts.length >= 2 && parts.every((part) => part.trim().isNotEmpty);
}
