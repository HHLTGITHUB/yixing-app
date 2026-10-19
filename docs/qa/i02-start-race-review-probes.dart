import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

// 独立复审：真实内存 SQLite 与生产仓库，桥接只控制服务占用的交错时序
// 不运行 Android 服务，不访问真实轨迹，不改写原探针
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('较迟认领的恢复被存活服务拒绝时，不得使已接受请求的建段 token 失效', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final trip = await TripRepository(db.connection).create('测试数据：启动交错');
    final at = trip.startedAt.millisecondsSinceEpoch;
    await db.connection.insert('tracking_segment', {
      'id': 'orphan',
      'trip_id': trip.id,
      'started_at': at,
    });
    await db.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'RECORDING',
      'current_segment_id': 'orphan',
      'updated_at': at,
    });
    const channel = MethodChannel('com.yixing.app/tracking');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final gated = _DelayedSecondTransaction(db.connection);
    String? activeTrip;
    final accepted = <Map<dynamic, dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') {
        return activeTrip;
      }
      if (call.method == 'start') {
        // 对应 MainActivity 对 activeTripId 的实际拒绝分支
        if (activeTrip != null) {
          throw PlatformException(code: 'tracking_busy');
        }
        accepted.add(call.arguments as Map);
        activeTrip = trip.id;
        // 模拟服务已 onStartCommand，worker 建段尚未获得执行机会
      }
      return null;
    });
    final tracking = TrackingRepository(gated, db.path);
    Object? rejected;
    final first = tracking.start(trip.id);
    final delayed = tracking.start(trip.id).catchError((Object error) {
      rejected = error;
    });
    await gated.entered.future;
    await first;
    expect(accepted, hasLength(1));
    final acceptedToken = accepted.single['startToken'] as int;
    gated.release.complete();
    await delayed;

    // 从当前原生源码提取恢复 guard，确认真正已被服务接收的请求还能建段
    final native = await File(
      'android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt',
    ).readAsString();
    final guard = RegExp(
      'db\\.rawQuery\\(\\s*"([^"]*tracking_session t JOIN tracking_segment[^"]*)"',
    ).firstMatch(native)!.group(1)!;
    final eligible = await db.connection.rawQuery(guard, [
      trip.id,
      'orphan',
      acceptedToken,
    ]);
    final session = (await db.connection.query('tracking_session')).single;
    print(
      '独立审查：已接受请求=$acceptedToken，当前 token=${session['updated_at']}，'
      '迟到请求错误=$rejected，已接受请求建段资格=${eligible.length}',
    );
    expect(accepted, hasLength(1));
    expect(eligible, hasLength(1), reason: '被服务拒绝的并发请求不能废弃服务已接受的恢复请求');
  });
}

// 两次查询均先返回无占用，只延迟第二次事务进入，保持原有请求顺序
// 复现后一次数据库操作排队期间，前一次请求已被原生服务接收的边界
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
