import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

/// 已提交轨迹的聚合结果，旧点没有记录段时仍计入点数
class TrackingSummary {
  const TrackingSummary({
    required this.count,
    this.firstAt,
    this.lastAt,
    required this.segments,
    this.state,
    this.error,
    this.statusError,
    required this.enabled,
    required this.running,
  });

  final int count;
  final int? firstAt;
  final int? lastAt;
  final int segments;
  final String? state;
  final String? error;
  final String? statusError;
  final bool enabled;
  final bool running;
}

class TrackingRepository {
  TrackingRepository(this._database, this._path);

  final Database _database;
  final String _path;
  static const _channel = MethodChannel('com.yixing.app/tracking');
  static final Map<(String, String), _StartGate> _startGates = {};
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // 旅程状态提交后只读本机会话，不依赖原生服务状态查询
  Future<bool> isEnabled(String tripId) async {
    final rows = await _database.query(
      'tracking_session',
      columns: ['enabled'],
      where: 'trip_id = ?',
      whereArgs: [tripId],
      limit: 1,
    );
    return rows.isNotEmpty && rows.single['enabled'] == 1;
  }

  Future<TrackingSummary> summary(String tripId) async {
    final points = (await _database.rawQuery(
      '''
      SELECT COUNT(*) AS count, MIN(recorded_at) AS first_at, MAX(recorded_at) AS last_at
      FROM track_point WHERE trip_id = ?
    ''',
      [tripId],
    )).single;
    final segments = Sqflite.firstIntValue(
      await _database.rawQuery(
        'SELECT COUNT(*) FROM tracking_segment WHERE trip_id = ?',
        [tripId],
      ),
    )!;
    final rows = await _database.query(
      'tracking_session',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      limit: 1,
    );
    final row = rows.isEmpty ? null : rows.single;
    String? runningTripId;
    String? statusError;
    // 无采集意图或旅程已暂停时，本地摘要不依赖原生服务查询
    if (isSupported &&
        row?['enabled'] == 1 &&
        row?['state'] != 'PAUSED' &&
        row?['state'] != 'ENDED') {
      try {
        runningTripId = await _channel.invokeMethod<String>('runningTripId');
      } catch (error) {
        statusError = error is PlatformException
            ? error.message ?? error.code
            : error.toString();
      }
    }
    return TrackingSummary(
      count: points['count'] as int,
      firstAt: points['first_at'] as int?,
      lastAt: points['last_at'] as int?,
      segments: segments,
      state: row?['state'] as String?,
      error: row?['error'] as String?,
      statusError: statusError,
      enabled: row?['enabled'] == 1,
      running: runningTripId == tripId,
    );
  }

  Future<void> start(String tripId) async {
    if (!isSupported) {
      throw StateError('当前平台暂不支持轨迹采集');
    }
    // 同一进程的所有仓储实例共用认领代数，覆盖状态查询与事务之间的异步间隙
    final gate = _startGates.putIfAbsent((_path, tripId), _StartGate.new);
    final observedGeneration = gate.generation;
    final observedInFlight = gate.inFlight;
    // 原生启动中也属于正在处理，查询失败时不得认领残留会话
    final activeTripId = await _channel.invokeMethod<String>('runningTripId');
    if (activeTripId != null) {
      throw StateError(activeTripId == tripId ? '已有轨迹服务正在处理该旅程' : '另一段旅程正在记录');
    }
    late int requestToken;
    String? previousSegmentId;
    String? previousState;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    var claimed = false;
    try {
      await _database.transaction((tx) async {
        if (observedInFlight ||
            gate.generation != observedGeneration ||
            gate.inFlight) {
          throw StateError('已有轨迹服务正在处理该旅程');
        }
        final trip = await tx.query(
          'trip',
          columns: ['status'],
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [tripId],
          limit: 1,
        );
        if (trip.isEmpty || trip.single['status'] != 'ACTIVE') {
          throw StateError('旅程不在进行中');
        }
        final sessions = await tx.query(
          'tracking_session',
          where: 'trip_id = ?',
          whereArgs: [tripId],
          limit: 1,
        );
        final session = sessions.isEmpty ? null : sessions.single;
        previousSegmentId = session?['current_segment_id'] as String?;
        previousState = session?['state'] as String?;
        if (previousSegmentId != null) {
          if (session?['enabled'] != 1 ||
              ![
                'STARTING',
                'RECORDING',
                'INTERRUPTED',
              ].contains(previousState)) {
            throw StateError('当前记录段不能恢复');
          }
          final segment = await tx.query(
            'tracking_segment',
            columns: ['id'],
            where: 'id = ? AND trip_id = ? AND ended_at IS NULL',
            whereArgs: [previousSegmentId, tripId],
            limit: 1,
          );
          if (segment.isEmpty) throw StateError('当前记录段无效');
        }
        final previousToken = sessions.isEmpty
            ? now - 1
            : session!['updated_at'] as int;
        // 同一毫秒内重复启停也要生成可区分的启动请求标记
        requestToken = now > previousToken ? now : previousToken + 1;
        await tx.rawInsert(
          '''
        INSERT OR IGNORE INTO tracking_session(trip_id, enabled, state, updated_at)
        VALUES(?, 0, 'STARTING', ?)
      ''',
          [tripId, requestToken],
        );
        // 快照条件防止状态查询后另一个启动或旅程状态事务改写同一会话
        final updatedRows = await tx.rawUpdate(
          previousSegmentId == null
              ? '''
        UPDATE tracking_session SET state = 'STARTING', error = NULL,
          updated_at = ? WHERE trip_id = ? AND current_segment_id IS NULL
          AND updated_at = ?
      '''
              : '''
        UPDATE tracking_session SET state = 'STARTING', error = NULL,
          updated_at = ? WHERE trip_id = ? AND current_segment_id = ?
          AND state = ? AND enabled = 1 AND updated_at = ?
      ''',
          previousSegmentId == null
              ? [
                  requestToken,
                  tripId,
                  session == null ? requestToken : previousToken,
                ]
              : [
                  requestToken,
                  tripId,
                  previousSegmentId,
                  previousState,
                  previousToken,
                ],
        );
        if (updatedRows != 1) {
          throw StateError('已有轨迹服务正在处理该旅程');
        }
        gate.generation++;
        gate.inFlight = true;
        claimed = true;
      });
      try {
        await _channel.invokeMethod<void>('start', {
          'tripId': tripId,
          'path': _path,
          'startToken': requestToken,
          'previousSegmentId': previousSegmentId,
        });
      } catch (error) {
        final failureTime = DateTime.now().toUtc().millisecondsSinceEpoch;
        await _database.rawUpdate(
          previousSegmentId == null
              ? '''
        UPDATE tracking_session SET state = 'INTERRUPTED', error = ?, updated_at = ?
        WHERE trip_id = ? AND current_segment_id IS NULL AND state = 'STARTING'
          AND updated_at = ?
      '''
              : '''
        UPDATE tracking_session SET state = ?, error = ?, updated_at = ?
        WHERE trip_id = ? AND current_segment_id = ? AND state = 'STARTING'
          AND updated_at = ?
      ''',
          [
            if (previousSegmentId != null) previousState,
            error is PlatformException
                ? error.message ?? error.code
                : error.toString(),
            failureTime > requestToken ? failureTime : requestToken + 1,
            tripId,
            ?previousSegmentId,
            requestToken,
          ],
        );
        rethrow;
      }
    } finally {
      if (claimed) gate.inFlight = false;
    }
    // 通知授权与已接受的采集请求独立，授权调用失败不得回滚启动 token
    try {
      await _channel.invokeMethod<bool>('requestNotificationPermission');
    } catch (_) {
      // 通知授权失败不改变定位启动结果
    }
  }

  Future<void> stop(String tripId) async {
    if (isSupported) {
      await _channel.invokeMethod<void>('stop', {'tripId': tripId});
    }
  }
}

class _StartGate {
  int generation = 0;
  bool inFlight = false;
}
