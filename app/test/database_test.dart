import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('有效名称创建 ACTIVE 旅程并按本地约定保存', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final repository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 8, 30),
    );

    final trip = await repository.create('  周末去看海  ');
    final row = (await database.connection.query('trip')).single;

    expect(
      trip.id,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
    expect(trip.title, '周末去看海');
    expect(trip.status, TripStatus.active);
    expect(row['owner_id'], isNull);
    expect(row['time_zone'], 'Asia/Shanghai');
    expect(
      row['started_at'],
      DateTime.utc(2026, 9, 21, 8, 30).millisecondsSinceEpoch,
    );
    expect(row['updated_at'], row['started_at']);
    expect(row['sync_state'], 'LOCAL');
    expect(row['version'], 0);
  });

  test('空名称和超长名称不会写入', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);

    await expectLater(
      repository.create('   '),
      throwsA(isA<TripValidationException>()),
    );
    await expectLater(
      repository.create(List.filled(121, '旅').join()),
      throwsA(isA<TripValidationException>()),
    );
    await expectLater(
      repository.create('错误时区', timeZone: 'CST'),
      throwsA(isA<TripValidationException>()),
    );
    expect(await _tripCount(database), 0);
  });

  test('连续创建和并发 repository 创建只保留一段未结束旅程', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final firstRepository = TripRepository(database.connection);
    final secondRepository = TripRepository(database.connection);

    await firstRepository.create('第一段');
    await expectLater(
      secondRepository.create('第二段'),
      throwsA(isA<OpenTripExistsException>()),
    );
    expect(await _openTripCount(database), 1);

    await database.connection.delete('trip');
    final results = await Future.wait<Object>([
      firstRepository
          .create('并发一')
          .then<Object>((trip) => trip)
          .catchError((Object error) => error),
      secondRepository
          .create('并发二')
          .then<Object>((trip) => trip)
          .catchError((Object error) => error),
    ]);
    expect(results.whereType<Trip>(), hasLength(1));
    expect(results.whereType<OpenTripExistsException>(), hasLength(1));
    expect(await _openTripCount(database), 1);
  });

  test('ACTIVE 到 PAUSED 到 ACTIVE 到 ENDED 不会重置开始时间', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    var minute = 0;
    final repository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 8, minute++),
      idGenerator: () => 'trip-status-flow',
    );

    final created = await repository.create('状态流转');
    final paused = await repository.pause(created.id);
    final pausedAgain = await repository.pause(created.id);
    final resumed = await repository.resume(created.id);
    final resumedAgain = await repository.resume(created.id);
    final ended = await repository.end(created.id);

    expect(paused.status, TripStatus.paused);
    expect(resumed.status, TripStatus.active);
    expect(ended.status, TripStatus.ended);
    expect(paused.startedAt, created.startedAt);
    expect(resumed.startedAt, created.startedAt);
    expect(ended.startedAt, created.startedAt);
    expect(pausedAgain.updatedAt, paused.updatedAt);
    expect(resumedAgain.updatedAt, resumed.updatedAt);
    expect(ended.endedAt, DateTime.utc(2026, 9, 21, 8, 3));
    expect(await repository.getCurrent(), isNull);
  });

  test('PAUSED 可以直接结束，ENDED 不能恢复', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    final created = await repository.create('暂停后结束');

    await repository.pause(created.id);
    final ended = await repository.end(created.id);

    expect(ended.status, TripStatus.ended);
    await expectLater(
      repository.resume(created.id),
      throwsA(isA<InvalidTripTransitionException>()),
    );
    await expectLater(
      repository.pause(created.id),
      throwsA(isA<InvalidTripTransitionException>()),
    );
    await expectLater(
      repository.pause('missing-trip'),
      throwsA(isA<TripNotFoundException>()),
    );
  });

  test('重复结束不改变原结束时间和更新时间', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    var minute = 0;
    final repository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 8, minute++),
    );
    final created = await repository.create('重复结束');
    final firstEnd = await repository.end(created.id);
    final secondEnd = await repository.end(created.id);

    expect(secondEnd.endedAt, firstEnd.endedAt);
    expect(secondEnd.updatedAt, firstEnd.updatedAt);
  });

  test('已软删除记录不参与当前旅程和正常列表', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    final deleted = await repository.create('已删除');
    await database.connection.update(
      'trip',
      {'deleted_at': 1000},
      where: 'id = ?',
      whereArgs: [deleted.id],
    );

    expect(await repository.getCurrent(), isNull);
    final replacement = await repository.create('新的旅程');
    await repository.end(replacement.id);
    await database.connection.update(
      'trip',
      {'deleted_at': 2000},
      where: 'id = ?',
      whereArgs: [replacement.id],
    );
    expect(await repository.listEnded(), isEmpty);
  });

  test('当前旅程独立查询，不受历史列表五十条限制', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final batch = database.connection.batch();
    for (var index = 0; index < 60; index++) {
      batch.insert('trip', {
        ..._legacyTrip('ended-$index', 1000 + index),
        'status': 'ENDED',
        'ended_at': 2000 + index,
      });
    }
    await batch.commit(noResult: true);
    await database.connection.insert('trip', _legacyTrip('current', 1));

    final repository = TripRepository(database.connection);
    expect((await repository.getCurrent())?.id, 'current');
    expect(await repository.listEnded(), hasLength(50));
  });

  test('文件数据库关闭后重新打开可恢复旅程和状态', () async {
    // 临时目录只用于这个用例，验证真正的文件持久化
    final directory = await Directory.systemTemp.createTemp('yixing_database_');
    final path = '${directory.path}/test.db';
    var database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final repository = TripRepository(database.connection);
      final created = await repository.create('持久化旅程');
      await repository.pause(created.id);
      await database.close();

      database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final restored = await TripRepository(database.connection).getCurrent();
      expect(restored?.title, '持久化旅程');
      expect(restored?.status, TripStatus.paused);
      expect(await database.connection.getVersion(), 2);
    } finally {
      await database.close();
      // 只移除本用例创建的临时目录
      if (directory.path.startsWith(Directory.systemTemp.path) &&
          directory.uri.pathSegments.any(
            (part) => part.startsWith('yixing_database_'),
          )) {
        await directory.delete(recursive: true);
      }
    }
  });

  test('v1 数据升级后保留记录并建立未结束唯一约束', () async {
    final directory = await Directory.systemTemp.createTemp(
      'yixing_migration_',
    );
    final path = '${directory.path}/test.db';
    final oldDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          await database.execute('''
            CREATE TABLE trip (
              id TEXT PRIMARY KEY,
              owner_id TEXT,
              title TEXT NOT NULL,
              status TEXT NOT NULL CHECK(status IN ('ACTIVE', 'PAUSED', 'ENDED')),
              time_zone TEXT NOT NULL,
              started_at INTEGER NOT NULL,
              ended_at INTEGER,
              version INTEGER NOT NULL DEFAULT 0,
              updated_at INTEGER NOT NULL,
              deleted_at INTEGER,
              sync_state TEXT NOT NULL DEFAULT 'LOCAL'
            )
          ''');
        },
      ),
    );
    await oldDatabase.insert('trip', _legacyTrip('old-open', 1000));
    await oldDatabase.insert('trip', _legacyTrip('new-open', 2000));
    await oldDatabase.insert('trip', {
      ..._legacyTrip('ended', 500),
      'status': 'ENDED',
    });
    await oldDatabase.close();

    final database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final repository = TripRepository(database.connection);
      final current = await repository.getCurrent();
      final history = await repository.listEnded();

      expect(current?.id, 'new-open');
      expect(
        history.map((trip) => trip.id),
        containsAll(['old-open', 'ended']),
      );
      expect(history.every((trip) => trip.endedAt != null), isTrue);
      expect(await _tripCount(database), 3);
      await expectLater(
        database.connection.insert('trip', _legacyTrip('another-open', 3000)),
        throwsA(isA<DatabaseException>()),
      );
      expect(await database.connection.getVersion(), 2);
    } finally {
      await database.close();
      if (directory.path.startsWith(Directory.systemTemp.path) &&
          directory.uri.pathSegments.any(
            (part) => part.startsWith('yixing_migration_'),
          )) {
        await directory.delete(recursive: true);
      }
    }
  });
}

Future<AppDatabase> _openMemoryDatabase() =>
    AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);

Future<int> _tripCount(AppDatabase database) async => Sqflite.firstIntValue(
  await database.connection.rawQuery('SELECT COUNT(*) FROM trip'),
)!;

Future<int> _openTripCount(AppDatabase database) async => Sqflite.firstIntValue(
  await database.connection.rawQuery(
    "SELECT COUNT(*) FROM trip WHERE status IN ('ACTIVE', 'PAUSED') AND deleted_at IS NULL",
  ),
)!;

Map<String, Object?> _legacyTrip(String id, int time) => {
  'id': id,
  'title': id,
  'status': 'ACTIVE',
  'time_zone': 'Asia/Shanghai',
  'started_at': time,
  'updated_at': time,
};
