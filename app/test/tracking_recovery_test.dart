import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

// 全部使用系统临时目录和合成点，不访问设备上的真实轨迹库
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  const channel = MethodChannel('com.yixing.app/tracking');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<(AppDatabase, TripRepository, TrackingRepository, String)>
  fixture() async {
    final folder = await Directory.systemTemp.createTemp('yixing_i02_formal_');
    final path = '${folder.path}${Platform.pathSeparator}yixing.db';
    var database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
    );
    final trip = await TripRepository(
      database.connection,
    ).create('测试数据：残留采集会话');
    final at = trip.startedAt.millisecondsSinceEpoch;
    await database.connection.insert('tracking_segment', {
      'id': 'old-segment',
      'trip_id': trip.id,
      'started_at': at,
    });
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'RECORDING',
      'current_segment_id': 'old-segment',
      'updated_at': at,
    });
    await database.connection.insert('track_point', {
      'id': 'old-point',
      'trip_id': trip.id,
      'segment_id': 'old-segment',
      'recorded_at': at,
      'latitude': 30.0,
      'longitude': 120.0,
      'accuracy_meters': 5.0,
      'coordinate_system': 'GCJ02',
    });
    await database.close();
    database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
    );
    addTearDown(() async {
      await database.close();
      if (folder.parent.absolute.path == Directory.systemTemp.absolute.path &&
          folder.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('yixing_i02_formal_')) {
        await folder.delete(recursive: true);
      }
    });
    return (
      database,
      TripRepository(database.connection),
      TrackingRepository(database.connection, database.path),
      trip.id,
    );
  }

  test('文件库重开后显式恢复保留旧段和旧点，且只发一个带旧段身份的请求', () async {
    final (database, _, tracking, tripId) = await fixture();
    final starts = <Map<dynamic, dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') starts.add(call.arguments as Map);
      return null;
    });
    await tracking.start(tripId);
    expect(starts, hasLength(1));
    expect(starts.single['previousSegmentId'], 'old-segment');
    final session = (await database.connection.query(
      'tracking_session',
    )).single;
    expect(session['state'], 'STARTING');
    expect(session['current_segment_id'], 'old-segment');
    expect(session['updated_at'], starts.single['startToken']);
    expect(
      (await database.connection.query('tracking_segment')).single['ended_at'],
      isNull,
    );
    expect(
      (await database.connection.query('track_point')).single['segment_id'],
      'old-segment',
    );
  });

  test('原生恢复事务 SQL 封存旧段，新点只能写入新段', () async {
    final (database, _, tracking, tripId) = await fixture();
    late int token;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        token = (call.arguments as Map)['startToken'] as int;
      }
      return null;
    });
    await tracking.start(tripId);
    final source = await File(
      'android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt',
    ).readAsString();
    final startBody = source.split('fun start(')[1].split('fun save(')[0];
    final guard = RegExp(
      'db\\.rawQuery\\(\\s*"([^"]*tracking_session t JOIN tracking_segment[^"]*)"',
    ).firstMatch(startBody)!.group(1)!;
    final sql = RegExp(
      r'db\.execSQL\("([^"\n]+)"',
    ).allMatches(startBody).map((match) => match.group(1)!).toList();
    expect(sql, hasLength(4));
    final startedAt = DateTime.now().millisecondsSinceEpoch;
    await database.connection.transaction((tx) async {
      expect(
        await tx.rawQuery(guard, [tripId, 'old-segment', token]),
        hasLength(1),
      );
      await tx.execute(sql[0], [tripId]);
      await tx.execute(sql[1], ['new-segment', tripId, startedAt]);
      await tx.execute(sql[2], [tripId, startedAt]);
      await tx.execute(sql[3], ['new-segment', startedAt, tripId]);
    });
    await database.connection.insert('track_point', {
      'id': 'new-point',
      'trip_id': tripId,
      'segment_id': 'new-segment',
      'recorded_at': startedAt,
      'latitude': 30.001,
      'longitude': 120.001,
      'accuracy_meters': 4.0,
      'coordinate_system': 'GCJ02',
    });
    final segments = await database.connection.query(
      'tracking_segment',
      orderBy: 'started_at, id',
    );
    final oldSegment = segments.singleWhere(
      (row) => row['id'] == 'old-segment',
    );
    expect(oldSegment['end_reason'], 'INTERRUPTED');
    expect(oldSegment['ended_at'], isNull);
    final points = await database.connection.query(
      'track_point',
      orderBy: 'id',
    );
    expect(points.map((row) => row['segment_id']).toSet(), {
      'old-segment',
      'new-segment',
    });
    expect(
      (await database.connection.query(
        'tracking_session',
      )).single['current_segment_id'],
      'new-segment',
    );
  });

  test('服务存活、其他旅程占用和状态查询失败均不改残留会话', () async {
    final (database, _, tracking, tripId) = await fixture();
    final original = (await database.connection.query(
      'tracking_session',
    )).single;
    for (final active in [tripId, 'other-trip']) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'runningTripId');
        return active;
      });
      await expectLater(tracking.start(tripId), throwsStateError);
    }
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'runningTripId');
      throw PlatformException(code: 'status_unavailable');
    });
    await expectLater(
      tracking.start(tripId),
      throwsA(isA<PlatformException>()),
    );
    expect(
      (await database.connection.query('tracking_session')).single,
      original,
    );
    expect(
      (await database.connection.query(
        'tracking_segment',
      )).single['end_reason'],
      isNull,
    );
  });

  test('连续恢复由较新 token 接管，旧 token 的失败不能覆盖新请求', () async {
    final (database, _, tracking, tripId) = await fixture();
    final tokens = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        tokens.add((call.arguments as Map)['startToken'] as int);
      }
      return null;
    });
    await tracking.start(tripId);
    await tracking.start(tripId);
    expect(tokens, hasLength(2));
    expect(tokens.last, greaterThan(tokens.first));
    final staleRows = await database.connection.rawUpdate(
      "UPDATE tracking_session SET state = 'INTERRUPTED' WHERE trip_id = ? AND current_segment_id = ? AND state = 'STARTING' AND updated_at = ?",
      [tripId, 'old-segment', tokens.first],
    );
    expect(staleRows, 0);
    final session = (await database.connection.query(
      'tracking_session',
    )).single;
    expect(session['updated_at'], tokens.last);
    expect(session['state'], 'STARTING');
  });

  test('桥接失败保留旧段并允许明确重试，旧请求失败不覆盖后续 token', () async {
    final (database, _, tracking, tripId) = await fixture();
    var attempts = 0;
    final tokens = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        attempts++;
        tokens.add((call.arguments as Map)['startToken'] as int);
        if (attempts == 1) {
          throw PlatformException(code: 'service_start_failed');
        }
      }
      return null;
    });
    await expectLater(
      tracking.start(tripId),
      throwsA(isA<PlatformException>()),
    );
    final failed = (await database.connection.query('tracking_session')).single;
    expect(failed['current_segment_id'], 'old-segment');
    expect(failed['state'], 'RECORDING');
    expect(failed['error'], 'service_start_failed');
    await tracking.start(tripId);
    expect(attempts, 2);
    expect(tokens.last, greaterThan(tokens.first));
    final staleRows = await database.connection.rawUpdate(
      "UPDATE tracking_session SET state = 'INTERRUPTED' WHERE trip_id = ? AND current_segment_id = ? AND updated_at = ?",
      [tripId, 'old-segment', tokens.first],
    );
    expect(staleRows, 0);
    expect(
      (await database.connection.query('tracking_session')).single['state'],
      'STARTING',
    );
  });

  test('通知授权桥接失败不撤销已经接受的采集 token', () async {
    final (database, _, tracking, tripId) = await fixture();
    var starts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        starts++;
      }
      if (call.method == 'requestNotificationPermission') {
        throw MissingPluginException('通知授权不可用');
      }
      return null;
    });
    await tracking.start(tripId);
    expect(starts, 1);
    final session = (await database.connection.query(
      'tracking_session',
    )).single;
    expect(session['state'], 'STARTING');
    expect(session['current_segment_id'], 'old-segment');
    expect(session['error'], isNull);
  });

  test('恢复请求等待期间暂停、结束和删除使旧 token 无法建段', () async {
    for (final target in ['pause', 'end', 'delete']) {
      final (database, trips, tracking, tripId) = await fixture();
      late int token;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'runningTripId') return null;
        if (call.method == 'start') {
          token = (call.arguments as Map)['startToken'] as int;
        }
        return null;
      });
      await tracking.start(tripId);
      if (target == 'pause') {
        await trips.pause(tripId);
      } else {
        await trips.end(tripId);
        if (target == 'delete') await trips.deleteEnded(tripId);
      }
      final eligible = await database.connection.rawQuery(
        "SELECT 1 FROM tracking_session t JOIN trip p ON p.id = t.trip_id WHERE t.trip_id = ? AND t.state = 'STARTING' AND t.current_segment_id = ? AND t.updated_at = ? AND p.status = 'ACTIVE' AND p.deleted_at IS NULL",
        [tripId, 'old-segment', token],
      );
      expect(eligible, isEmpty, reason: target);
      expect(
        (await database.connection.query(
          'tracking_segment',
        )).single['end_reason'],
        target == 'pause' ? 'PAUSED' : 'ENDED',
      );
    }
  });

  test('前一请求写库后尚未获原生答复时后续恢复不能认领', () async {
    final (database, _, _, tripId) = await fixture();
    final tracking = TrackingRepository(database.connection, database.path);
    final bridgeEntered = Completer<void>();
    final accept = Completer<void>();
    var starts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        starts++;
        bridgeEntered.complete();
        await accept.future;
      }
      return null;
    });
    final first = tracking.start(tripId);
    await bridgeEntered.future;
    final token = (await database.connection.query(
      'tracking_session',
    )).single['updated_at'];
    await expectLater(tracking.start(tripId), throwsStateError);
    expect(
      (await database.connection.query(
        'tracking_session',
      )).single['updated_at'],
      token,
    );
    accept.complete();
    await first;
    expect(starts, 1);
  });

  for (final segmentCommitted in [false, true]) {
    test(
      segmentCommitted
          ? '前一服务已建段时迟到恢复不改变有效段与新点'
          : '前一服务已启动但未建段时迟到恢复不废弃已接受 token',
      () async {
        final (database, _, _, tripId) = await fixture();
        final gated = _DelayedSecondTransaction(database.connection);
        final firstRepository = TrackingRepository(gated, database.path);
        final secondRepository = TrackingRepository(gated, database.path);
        String? activeTripId;
        final accepted = <int>[];
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'runningTripId') return activeTripId;
          if (call.method == 'start') {
            if (activeTripId != null) {
              throw PlatformException(code: 'tracking_busy');
            }
            accepted.add((call.arguments as Map)['startToken'] as int);
            activeTripId = tripId;
          }
          return null;
        });

        Object? rejected;
        final first = firstRepository.start(tripId);
        final delayed = secondRepository.start(tripId).catchError((
          Object error,
        ) {
          rejected = error;
        });
        await gated.entered.future;
        await first;
        expect(accepted, hasLength(1));
        final token = accepted.single;

        if (segmentCommitted) {
          final at = DateTime.now().millisecondsSinceEpoch;
          await database.connection.transaction((tx) async {
            await tx.rawUpdate(
              "UPDATE tracking_segment SET end_reason = 'INTERRUPTED' WHERE id = ?",
              ['old-segment'],
            );
            await tx.insert('tracking_segment', {
              'id': 'accepted-segment',
              'trip_id': tripId,
              'started_at': at,
            });
            await tx.rawUpdate(
              "UPDATE tracking_session SET current_segment_id = ?, state = 'STARTING', updated_at = ? WHERE trip_id = ? AND updated_at = ?",
              ['accepted-segment', at, tripId, token],
            );
            await tx.insert('track_point', {
              'id': 'accepted-point',
              'trip_id': tripId,
              'segment_id': 'accepted-segment',
              'recorded_at': at,
              'latitude': 30.001,
              'longitude': 120.001,
              'accuracy_meters': 4.0,
              'coordinate_system': 'GCJ02',
            });
          });
        }
        gated.release.complete();
        await delayed;
        expect(rejected, isA<StateError>());
        expect(accepted, hasLength(1));
        final session = (await database.connection.query(
          'tracking_session',
        )).single;
        expect(
          session['current_segment_id'],
          segmentCommitted ? 'accepted-segment' : 'old-segment',
        );
        if (segmentCommitted) {
          expect(
            (await database.connection.query(
              'track_point',
              where: 'id = ?',
              whereArgs: ['accepted-point'],
            )).single['segment_id'],
            'accepted-segment',
          );
        } else {
          final source = await File(
            'android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt',
          ).readAsString();
          final guard = RegExp(
            'db\\.rawQuery\\(\\s*"([^"]*tracking_session t JOIN tracking_segment[^"]*)"',
          ).firstMatch(source)!.group(1)!;
          expect(
            await database.connection.rawQuery(guard, [
              tripId,
              'old-segment',
              token,
            ]),
            hasLength(1),
          );
        }
      },
    );
  }

  testWidgets('页面确认继续后显示等待，桥接失败提示原因且可重试', (tester) async {
    final (database, trips, tracking, tripId) =
        await tester.runAsync(fixture) ?? (throw StateError('测试数据库创建失败'));
    var fail = false;
    var starts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return null;
      if (call.method == 'start') {
        starts++;
        if (fail) throw PlatformException(code: 'service_start_failed');
      }
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyDetailPage(
          repository: trips,
          tripId: tripId,
          trackingRepository: tracking,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('确认继续记录'), findsOneWidget);
    fail = true;
    await tester.tap(find.text('确认继续记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始记录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('轨迹未开始：service_start_failed'), findsOneWidget);
    expect(
      (await database.connection.query(
        'tracking_session',
      )).single['current_segment_id'],
      'old-segment',
    );
    fail = false;
    await tester.tap(find.text('确认继续记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始记录'));
    await tester.pumpAndSettle();
    expect(starts, 2);
    expect(find.text('正在启动或等待首个位置'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}

// 两次状态查询均完成后，仅延迟第二次认领事务进入
class _DelayedSecondTransaction implements Database {
  _DelayedSecondTransaction(this.database);
  @override
  final Database database;
  final entered = Completer<void>();
  final release = Completer<void>();
  var calls = 0;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) async {
    if (++calls == 2) {
      entered.complete();
      await release.future;
    }
    return database.transaction(action, exclusive: exclusive);
  }

  @override
  Future<int> rawUpdate(String sql, [List<Object?>? arguments]) =>
      database.rawUpdate(sql, arguments);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
