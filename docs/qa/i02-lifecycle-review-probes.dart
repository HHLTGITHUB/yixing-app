import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';

// 独立审查探针，断言应有行为，不运行 Android 服务或访问真实轨迹
// 从当前 Kotlin 提取原生 SQL，重放允许发生的迟到建段顺序，避免复制陈旧 SQL
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('已销毁服务的迟到建段不得使新服务记录段失效', () async {
    final folder = await Directory.systemTemp.createTemp('yixing_i02_review_');
    final path = '${folder.path}${Platform.pathSeparator}yixing.db';
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
    );
    final native = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    addTearDown(() async {
      await native.close();
      await database.close();
      // 只清理由此探针创建且位于系统临时目录下的测试目录
      if (folder.parent.absolute.path == Directory.systemTemp.absolute.path &&
          folder.path
              .split(Platform.pathSeparator)
              .last
              .startsWith('yixing_i02_review_')) {
        await folder.delete(recursive: true);
      }
    });

    final storeFile = File(
      'android/app/src/main/kotlin/com/yixing/app/TrackingStore.kt',
    );
    final source = await storeFile.readAsString();
    final startBody = source.split('fun start(')[1].split('fun save(')[0];
    final interruptBody = source.split('fun interrupt(')[1];
    final markFailureBody = source
        .split('fun markFailure(')[1]
        .split('fun interrupt(')[0];
    final saveBody = source.split('fun save(')[1].split('fun markFailure(')[0];
    final sqlPattern = RegExp(r'db\.execSQL\("([^"\n]+)"');
    final startSql = sqlPattern
        .allMatches(startBody)
        .map((m) => m.group(1)!)
        .toList();
    final interruptSql = sqlPattern
        .allMatches(interruptBody)
        .map((m) => m.group(1)!)
        .toList();
    final markFailureSql = sqlPattern
        .allMatches(markFailureBody)
        .map((m) => m.group(1)!)
        .toList();
    final startGuardSql = RegExp(
      r'db\.rawQuery\(\s*"([^\"]*tracking_session[^\"]*)"',
      dotAll: true,
    ).firstMatch(startBody)!.group(1)!;
    final guardSql = RegExp(
      r'db\.rawQuery\("""(.*?)"""',
      dotAll: true,
    ).firstMatch(saveBody)!.group(1)!.trim();
    expect(startSql, hasLength(4));
    expect(startBody, contains('requestToken: Long'));
    expect(startGuardSql, contains('updated_at'));
    expect(markFailureBody, contains('requestToken: Long'));
    expect(markFailureSql, hasLength(1));
    expect(markFailureSql.single, contains('updated_at = ?'));
    expect(interruptSql, hasLength(2));

    var now = DateTime.utc(2026, 9, 25).millisecondsSinceEpoch;
    final trips = TripRepository(
      database.connection,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
    );
    final trip = await trips.create('测试数据：迟到启动审查');
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 0,
      'state': 'STARTING',
      'updated_at': now,
    });

    Future<bool> nativeStart(
      String segmentId,
      int requestToken,
    ) => native.transaction((tx) async {
      final tokenRow = await tx.rawQuery(startGuardSql, [
        trip.id,
        requestToken,
      ]);
      if (tokenRow.isEmpty) return false;
      // 与原生 start 的 ACTIVE、时间检查一致；延迟请求在恢复后仍会通过
      final row = (await tx.query(
        'trip',
        where: 'id = ?',
        whereArgs: [trip.id],
      )).single;
      expect(row['status'], 'ACTIVE');
      expect(now, greaterThanOrEqualTo(row['started_at'] as int));
      expect(now, greaterThanOrEqualTo(row['updated_at'] as int));
      for (final boundary in [
        'SELECT MAX(recorded_at) AS latest FROM track_point WHERE trip_id = ?',
        'SELECT MAX(started_at) AS latest FROM tracking_segment WHERE trip_id = ?',
      ]) {
        final latest =
            (await tx.rawQuery(boundary, [trip.id])).single['latest'] as int?;
        if (latest != null) expect(now, greaterThanOrEqualTo(latest));
      }
      await tx.execute(startSql[0], [trip.id]);
      await tx.execute(startSql[1], [segmentId, trip.id, now]);
      await tx.execute(startSql[2], [trip.id, now]);
      await tx.execute(startSql[3], [segmentId, now, trip.id]);
      return true;
    });

    // 旧服务的 worker 尚未取得写事务，用户暂停并销毁旧服务，然后继续
    final oldRequestToken = now;
    now += 1000;
    await trips.pause(trip.id);
    now += 1000;
    await trips.resume(trip.id);
    now += 1000;
    final newRequestToken = now;
    final markedStarting = await database.connection.rawUpdate(
      "UPDATE tracking_session SET state = 'STARTING', error = NULL, updated_at = ? WHERE trip_id = ? AND current_segment_id IS NULL",
      [newRequestToken, trip.id],
    );
    expect(markedStarting, 1);
    final staleFailureRows = await native.rawUpdate(markFailureSql.single, [
      '旧服务启动失败',
      now,
      trip.id,
      oldRequestToken,
    ]);
    expect(staleFailureRows, 0);
    final pendingSession = (await native.query('tracking_session')).single;
    expect(pendingSession['state'], 'STARTING');
    expect(pendingSession['updated_at'], newRequestToken);
    expect(await nativeStart('new-service-segment', newRequestToken), isTrue);
    expect(
      await native.rawQuery(guardSql, [trip.id, 'new-service-segment']),
      hasLength(1),
    );

    // shutdown 不取消旧 worker；旧任务晚于新任务取得事务时，token 已被新服务替换
    now += 1000;
    expect(
      await nativeStart('destroyed-service-segment', oldRequestToken),
      isFalse,
    );
    // token 校验失败时旧请求没有创建段，因此不会执行旧段清理
    final session = (await native.query('tracking_session')).single;
    final eligible = await native.rawQuery(guardSql, [
      trip.id,
      'new-service-segment',
    ]);
    // 仅输出合成测试状态，不打印坐标或用户资料
    print(
      '审查证据：新服务 save 候选=${eligible.length}，会话=${session['state']}，当前段=${session['current_segment_id']}',
    );
    expect(eligible, hasLength(1), reason: '旧请求不得让仍存活的新服务下一次 save 返回 false');
  });
}
