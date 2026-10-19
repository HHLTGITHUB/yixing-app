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

  test('普通文字、单个表情和组合表情统一按用户可见字符校验', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    final chinese120 = List.filled(120, '旅').join();
    final suitcase120 = List.filled(120, '🧳').join();
    final familyEmoji = '👨‍👩‍👧‍👦';
    final family120 = List.filled(120, familyEmoji).join();

    final chineseTrip = await repository.create(chinese120);
    expect(chineseTrip.title, chinese120);
    await repository.end(chineseTrip.id);
    final suitcaseTrip = await repository.create(suitcase120);
    expect(suitcaseTrip.title, suitcase120);
    await repository.end(suitcaseTrip.id);
    final familyTrip = await repository.create(family120);
    expect(familyTrip.title, family120);
    await repository.end(familyTrip.id);

    await expectLater(
      repository.create(List.filled(121, '旅').join()),
      throwsA(isA<TripValidationException>()),
    );
    await expectLater(
      repository.create(List.filled(121, '🧳').join()),
      throwsA(isA<TripValidationException>()),
    );
    await expectLater(
      repository.create(List.filled(121, familyEmoji).join()),
      throwsA(isA<TripValidationException>()),
    );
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

  test('设备时间回拨时暂停继续结束均不写入，重复结束仍保持幂等', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    var now = DateTime.utc(2026, 9, 21, 10);
    final repository = TripRepository(database.connection, clock: () => now);
    final created = await repository.create('时间回拨');

    now = DateTime.utc(2026, 9, 21, 9);
    await expectLater(
      repository.pause(created.id),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    var stored = await repository.getById(created.id);
    expect(stored.status, TripStatus.active);
    expect(stored.updatedAt, created.updatedAt);

    now = DateTime.utc(2026, 9, 21, 11);
    final paused = await repository.pause(created.id);
    now = DateTime.utc(2026, 9, 21, 10);
    await expectLater(
      repository.resume(created.id),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    stored = await repository.getById(created.id);
    expect(stored.status, TripStatus.paused);
    expect(stored.updatedAt, paused.updatedAt);

    now = DateTime.utc(2026, 9, 21, 12);
    final resumed = await repository.resume(created.id);
    now = DateTime.utc(2026, 9, 21, 11);
    await expectLater(
      repository.end(created.id),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    stored = await repository.getById(created.id);
    expect(stored.status, TripStatus.active);
    expect(stored.updatedAt, resumed.updatedAt);

    now = DateTime.utc(2026, 9, 21, 13);
    final ended = await repository.end(created.id);
    now = DateTime.utc(2026, 9, 21, 8);
    final repeatedEnd = await repository.end(created.id);
    expect(repeatedEnd.endedAt, ended.endedAt);
    expect(repeatedEnd.updatedAt, ended.updatedAt);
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
      expect(await database.connection.getVersion(), 7);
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

  test('v1 冲突数据升级后保留状态、时间和关联事件并可逐条处理', () async {
    final directory = await Directory.systemTemp.createTemp(
      'yixing_migration_',
    );
    final path = '${directory.path}/test.db';
    final oldDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          // 复用旧表结构构造带冲突和关联事件的 v1 数据
          await _createLegacySchema(database, includeTitleLimit: false);
        },
      ),
    );
    await oldDatabase.insert('trip', {
      ..._legacyTrip('old-open', 1000),
      'status': 'PAUSED',
      'updated_at': 2000,
    });
    await oldDatabase.insert('trip', _legacyTrip('new-open', 2000));
    await oldDatabase.insert('trip', {
      ..._legacyTrip('ended', 500),
      'status': 'ENDED',
    });
    await oldDatabase.insert('place_event', {
      'id': 'event-old-open',
      'trip_id': 'old-open',
      'place_name': '测试地点',
      'category': 'OTHER',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': 2500,
      'departed_at': 3000,
      'updated_at': 3000,
    });
    await oldDatabase.close();

    final database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final repository = TripRepository(database.connection);
      final openTrips = await repository.listOpen();
      final oldOpen = await repository.getById('old-open');
      final ended = await repository.getById('ended');
      final event = (await database.connection.query(
        'place_event',
        where: 'id = ?',
        whereArgs: ['event-old-open'],
      )).single;

      expect(
        openTrips.map((trip) => trip.id),
        containsAll(['old-open', 'new-open']),
      );
      expect(oldOpen.status, TripStatus.paused);
      expect(oldOpen.startedAt.millisecondsSinceEpoch, 1000);
      expect(oldOpen.updatedAt.millisecondsSinceEpoch, 2000);
      expect(oldOpen.endedAt, isNull);
      expect(ended.status, TripStatus.ended);
      expect(ended.endedAt, isNull);
      expect(event['departed_at'], 3000);
      expect(await _tripCount(database), 3);
      await expectLater(
        database.connection.insert('trip', _legacyTrip('another-open', 3000)),
        throwsA(isA<DatabaseException>()),
      );
      final resumed = await repository.resume('old-open');
      expect(resumed.status, TripStatus.active);
      await repository.end('old-open');
      expect((await repository.listOpen()).single.id, 'new-open');
      expect(await database.connection.getVersion(), 7);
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

  test('v2 全新库升级后移除旧标题上限并保留外键数据', () async {
    final directory = await Directory.systemTemp.createTemp(
      'yixing_v2_migration_',
    );
    final path = '${directory.path}/test.db';
    final oldDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (database, version) async {
          // 复用旧表结构构造仍带标题 CHECK 的 v2 数据
          await _createLegacySchema(database, includeTitleLimit: true);
        },
      ),
    );
    await oldDatabase.insert('trip', {
      ..._legacyTrip('ended-v2', 1000),
      'status': 'ENDED',
      'ended_at': 2000,
    });
    await oldDatabase.insert('place_event', {
      'id': 'event-v2',
      'trip_id': 'ended-v2',
      'place_name': '旧地点',
      'category': 'OTHER',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': 1000,
      'departed_at': 2000,
      'updated_at': 2000,
    });
    await oldDatabase.close();

    final database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final repository = TripRepository(database.connection);
      final family120 = List.filled(120, '👨‍👩‍👧‍👦').join();
      final created = await repository.create(family120);

      expect(created.title, family120);
      expect(
        await database.connection.query(
          'place_event',
          where: 'id = ?',
          whereArgs: ['event-v2'],
        ),
        hasLength(1),
      );
      await expectLater(
        database.connection.insert('place_event', {
          'id': 'orphan',
          'trip_id': 'missing',
          'place_name': '无归属地点',
          'category': 'OTHER',
          'source': 'MANUAL',
          'confirmation': 'CONFIRMED',
          'arrived_at': 1000,
          'updated_at': 1000,
        }),
        throwsA(isA<DatabaseException>()),
      );
      expect(await database.connection.getVersion(), 7);
    } finally {
      await database.close();
      if (directory.path.startsWith(Directory.systemTemp.path) &&
          directory.uri.pathSegments.any(
            (part) => part.startsWith('yixing_v2_migration_'),
          )) {
        await directory.delete(recursive: true);
      }
    }
  });

  test('v3 文件升级保留旧轨迹、媒体和外键，旧点的记录段未知', () async {
    final directory = await Directory.systemTemp.createTemp(
      'yixing_v3_tracking_',
    );
    final path = '${directory.path}/test.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await _createLegacySchema(db, includeTitleLimit: false);
          await db.execute('''
          CREATE TABLE track_point (
            id TEXT PRIMARY KEY, trip_id TEXT NOT NULL REFERENCES trip(id),
            recorded_at INTEGER NOT NULL, latitude REAL NOT NULL,
            longitude REAL NOT NULL, accuracy_meters REAL NOT NULL,
            coordinate_system TEXT NOT NULL DEFAULT 'WGS84'
          )
        ''');
          await db.execute('''
          CREATE TABLE media (
            id TEXT PRIMARY KEY, trip_id TEXT NOT NULL,
            event_id TEXT NOT NULL, media_type TEXT NOT NULL,
            local_path TEXT NOT NULL, byte_size INTEGER NOT NULL,
            content_type TEXT NOT NULL,
            FOREIGN KEY(event_id, trip_id) REFERENCES place_event(id, trip_id)
          )
        ''');
        },
      ),
    );
    await old.insert('trip', _legacyTrip('legacy', 1000));
    await old.insert('place_event', {
      'id': 'place',
      'trip_id': 'legacy',
      'place_name': '旧地点',
      'category': 'OTHER',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': 1200,
      'updated_at': 1200,
    });
    await old.insert('track_point', {
      'id': 'point',
      'trip_id': 'legacy',
      'recorded_at': 1300,
      'latitude': 30.0,
      'longitude': 120.0,
      'accuracy_meters': 5.0,
      'coordinate_system': 'GCJ02',
    });
    await old.insert('media', {
      'id': 'media',
      'trip_id': 'legacy',
      'event_id': 'place',
      'media_type': 'IMAGE',
      'local_path': '/test-only',
      'byte_size': 1,
      'content_type': 'image/jpeg',
    });
    await old.close();

    final upgraded = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      expect(await upgraded.connection.getVersion(), 7);
      expect(
        (await upgraded.connection.query('track_point')).single['segment_id'],
        isNull,
      );
      expect(
        (await upgraded.connection.query(
          'track_point',
        )).single['coordinate_system'],
        'GCJ02',
      );
      expect(await upgraded.connection.query('place_event'), hasLength(1));
      expect(await upgraded.connection.query('media'), hasLength(1));
      expect(
        await upgraded.connection.rawQuery('PRAGMA foreign_key_check'),
        isEmpty,
      );
      expect(await upgraded.connection.query('tracking_session'), isEmpty);
      await expectLater(
        upgraded.connection.insert('tracking_segment', {
          'id': 'orphan',
          'trip_id': 'missing',
          'started_at': 2000,
        }),
        throwsA(isA<DatabaseException>()),
      );
    } finally {
      await upgraded.close();
      if (directory.path.startsWith(Directory.systemTemp.path) &&
          directory.uri.pathSegments.any(
            (part) => part.startsWith('yixing_v3_tracking_'),
          )) {
        await directory.delete(recursive: true);
      }
    }
  });

  test('暂停结束事务关闭记录段，结束时间不能早于已保存轨迹', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    final origin = DateTime.utc(2026, 9, 24, 10).millisecondsSinceEpoch;
    var now = origin;
    final repository = TripRepository(
      database.connection,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
    );
    final trip = await repository.create('记录段测试');
    await database.connection.insert('tracking_segment', {
      'id': 'segment-1',
      'trip_id': trip.id,
      'started_at': origin + 500,
    });
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'RECORDING',
      'current_segment_id': 'segment-1',
      'updated_at': origin + 500,
    });
    await database.connection.insert('track_point', {
      'id': 'point-1',
      'trip_id': trip.id,
      'segment_id': 'segment-1',
      'recorded_at': origin + 1000,
      'latitude': 30.0,
      'longitude': 120.0,
      'accuracy_meters': 5.0,
      'coordinate_system': 'GCJ02',
    });
    now = origin + 900;
    await expectLater(
      repository.pause(trip.id),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    expect(
      (await database.connection.query(
        'trip',
        where: 'id = ?',
        whereArgs: [trip.id],
      )).single['status'],
      'ACTIVE',
    );
    now = origin + 2000;
    await repository.pause(trip.id);
    expect(
      (await database.connection.query('tracking_segment')).single['ended_at'],
      now,
    );
    expect(
      (await database.connection.query(
        'tracking_session',
      )).single['current_segment_id'],
      isNull,
    );
    expect(
      (await database.connection.query('tracking_session')).single['state'],
      'PAUSED',
    );
    now = origin + 3000;
    await repository.resume(trip.id);
    expect(
      (await database.connection.query('tracking_session')).single['state'],
      'INTERRUPTED',
    );
    await database.connection.insert('track_point', {
      'id': 'point-2',
      'trip_id': trip.id,
      'recorded_at': origin + 4500,
      'latitude': 30.1,
      'longitude': 120.1,
      'accuracy_meters': 5.0,
      'coordinate_system': 'GCJ02',
    });
    now = origin + 4000;
    await expectLater(
      repository.end(trip.id),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    now = origin + 5000;
    await repository.end(trip.id);
    expect(
      (await database.connection.query('tracking_session')).single['state'],
      'ENDED',
    );
    expect(
      (await database.connection.query('tracking_session')).single['enabled'],
      0,
    );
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

/// 创建迁移测试使用的旧版表，字段与 v1/v2 已交付结构保持一致
Future<void> _createLegacySchema(
  Database database, {
  required bool includeTitleLimit,
}) async {
  final titleCheck = includeTitleLimit
      ? ', CHECK(length(trim(title)) BETWEEN 1 AND 120)'
      : '';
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
      $titleCheck
    )
  ''');
  await database.execute('''
    CREATE TABLE place_event (
      id TEXT PRIMARY KEY,
      trip_id TEXT NOT NULL REFERENCES trip(id),
      place_name TEXT NOT NULL,
      category TEXT NOT NULL,
      source TEXT NOT NULL,
      confirmation TEXT NOT NULL,
      latitude REAL,
      longitude REAL,
      coordinate_system TEXT NOT NULL DEFAULT 'WGS84',
      arrived_at INTEGER NOT NULL,
      departed_at INTEGER,
      memo TEXT,
      review TEXT,
      version INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL,
      deleted_at INTEGER,
      UNIQUE(id, trip_id)
    )
  ''');
}
