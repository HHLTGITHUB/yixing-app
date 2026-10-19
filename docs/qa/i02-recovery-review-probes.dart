import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

// 独立复审探针，只使用合成数据和模拟桥接，不访问设备或真实轨迹
// 文件库关闭重开保留原生未清理会话，模拟进程退出后显式恢复的入口状态
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  const channel = MethodChannel('com.yixing.app/tracking');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory folder;
  late AppDatabase database;
  late String tripId;
  late TrackingRepository tracking;
  String? runningTripId;
  late int startCalls;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    startCalls = 0;
    runningTripId = null;
    folder = await Directory.systemTemp.createTemp('yixing_i02_recovery_');
    final path = '${folder.path}${Platform.pathSeparator}yixing.db';
    database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
    );
    final trip = await TripRepository(
      database.connection,
    ).create('测试数据：进程退出后的显式恢复');
    tripId = trip.id;
    final timestamp = trip.startedAt.millisecondsSinceEpoch;
    await database.connection.insert('tracking_segment', {
      'id': 'orphan-segment',
      'trip_id': tripId,
      'started_at': timestamp,
    });
    await database.connection.insert('tracking_session', {
      'trip_id': tripId,
      'enabled': 1,
      'state': 'RECORDING',
      'current_segment_id': 'orphan-segment',
      'updated_at': timestamp,
    });
    await database.connection.insert('track_point', {
      'id': 'synthetic-saved-point',
      'trip_id': tripId,
      'segment_id': 'orphan-segment',
      'recorded_at': timestamp,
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
    tracking = TrackingRepository(database.connection, database.path);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') return runningTripId;
      if (call.method == 'start') {
        startCalls++;
        return null;
      }
      if (call.method == 'requestNotificationPermission') return true;
      return null;
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
    await database.close();
    // 只清理本探针创建的系统临时目录，先核对父目录与唯一前缀
    if (folder.parent.absolute.path == Directory.systemTemp.absolute.path &&
        folder.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('yixing_i02_recovery_')) {
      await folder.delete(recursive: true);
    }
  });

  test('原生进程消失后明确继续记录应发出新启动请求并保留旧点', () async {
    final before = await tracking.summary(tripId);
    expect(before.running, isFalse);
    expect(before.enabled, isTrue);
    expect(before.count, 1);
    Object? startError;
    try {
      await tracking.start(tripId);
    } catch (error) {
      startError = error;
    }
    final session = (await database.connection.query(
      'tracking_session',
    )).single;
    final saved = await database.connection.query('track_point');
    print(
      '审查证据：重开后 running=${before.running}，start 调用=$startCalls，'
      '错误=$startError，当前段=${session['current_segment_id']}，旧点数=${saved.length}',
    );
    expect(saved, hasLength(1));
    expect(saved.single['segment_id'], 'orphan-segment');
    expect(startError, isNull, reason: '没有原生采集服务时不能仅因残留当前段拒绝用户明确恢复');
    expect(startCalls, 1);
  });

  test('原生服务仍存活时不得覆盖当前记录段或重复启动', () async {
    runningTripId = tripId;
    expect((await tracking.summary(tripId)).running, isTrue);
    await expectLater(tracking.start(tripId), throwsA(isA<StateError>()));
    expect(startCalls, 0);
    final session = (await database.connection.query(
      'tracking_session',
    )).single;
    expect(session['state'], 'RECORDING');
    expect(session['current_segment_id'], 'orphan-segment');
  });
}
