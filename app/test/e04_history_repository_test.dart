import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip_history.dart';
import 'package:yixing_app/features/journeys/domain/journey_time.dart';

import 'support/e02_fixture.dart';

// 独立隔离 SQLite 与标记测试数据，不访问用户库
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('超过50条全量搜索、同时间游标不重复不遗漏、真实总数', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    for (var i = 0; i < 83; i++) {
      await addHistoryTrip(
        db,
        'trip-${i.toString().padLeft(3, '0')}',
        stamp: i < 70 ? 1000 : 500,
      );
    }
    final repository = TripRepository(db.connection).history;
    final ids = <String>[];
    TripHistoryCursor? cursor;
    do {
      final page = await repository.list(after: cursor, limit: 7);
      expect(page.items.length, lessThanOrEqualTo(7));
      ids.addAll(page.items.map((item) => item.trip.id));
      cursor = page.nextCursor;
    } while (cursor != null);
    expect(ids.length, 83);
    expect(ids.toSet().length, 83);
    expect(
      ids,
      List.generate(83, (i) => 'trip-${i.toString().padLeft(3, '0')}'),
    );
    final match = await repository.list(
      filter: const TripHistoryFilter(search: 'trip-082'),
    );
    expect(match.items.single.trip.id, 'trip-082');
    expect((await repository.statistics(const TripHistoryFilter())).trips, 83);
    expect(
      (await repository.statistics(
        const TripHistoryFilter(search: 'trip-082'),
      )).trips,
      1,
    );
  });

  test('字面搜索空白、通配符、反斜杠、引号、ASCII大小写及有效地点', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    await addHistoryTrip(db, 'literal', title: r"测试数据 100%_\ O'Reilly AbC");
    await addHistoryTrip(db, 'other', title: '测试数据 普通记录');
    await addHistoryEvent(db, 'place', 'other', name: '测试数据 西湖码头');
    await addHistoryEvent(
      db,
      'deleted-event',
      'other',
      name: '已删除地点',
      deleted: true,
    );
    await addHistoryTrip(db, 'deleted-trip', title: '已删除标题', deleted: true);
    await addHistoryEvent(
      db,
      'deleted-parent',
      'deleted-trip',
      name: '已删除父对象地点',
    );
    final repository = TripRepository(db.connection).history;
    for (final input in [' 100% ', '_', r'\', "O'Reilly", 'abc']) {
      expect(
        (await repository.list(
          filter: TripHistoryFilter(search: input),
        )).items.map((e) => e.trip.id),
        ['literal'],
      );
    }
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(search: ' 西湖 '),
      )).items.single.trip.id,
      'other',
    );
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(search: '  \n\t'),
      )).items.length,
      2,
    );
    for (final input in ['已删除', "' OR 1=1 --", '%普通%']) {
      expect(
        (await repository.list(filter: TripHistoryFilter(search: input))).items,
        isEmpty,
      );
    }
    expect((await repository.statistics(const TripHistoryFilter())).events, 1);
    final summary = (await repository.summaries(['other']))['other']!;
    expect(summary.events, 1);
    expect(summary.sights, 1);
  });

  test('开始时间左闭右开，跨月跨天与未结束旅程，不按结束时间过滤', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final start = DateTime.utc(2026, 4, 30, 16),
        end = DateTime.utc(2026, 5, 31, 16);
    for (final entry in {
      'before': start.millisecondsSinceEpoch - 1,
      'start': start.millisecondsSinceEpoch,
      'last': end.millisecondsSinceEpoch - 1,
      'end': end.millisecondsSinceEpoch,
    }.entries) {
      await addHistoryTrip(db, entry.key, stamp: entry.value);
    }
    await db.connection.update(
      'trip',
      {'status': 'PAUSED', 'ended_at': null},
      where: 'id = ?',
      whereArgs: ['start'],
    );
    final repository = TripRepository(db.connection).history;
    const filter = TripHistoryFilter(
      startDate: JourneyDate(2026, 5, 1),
      endDate: JourneyDate(2026, 5, 31),
    );
    expect(
      (await repository.list(filter: filter)).items.map((e) => e.trip.id),
      ['last', 'start'],
    );
    expect((await repository.statistics(filter)).trips, 2);
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(
          search: 'start',
          startDate: JourneyDate(2026, 5, 1),
          endDate: JourneyDate(2026, 5, 31),
        ),
      )).items.single.trip.id,
      'start',
    );
  });

  test('上海、UTC与未知时区按同一开始日期筛选，末日边界不混用', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    for (final zone in ['Asia/Shanghai', 'UTC', 'Europe/Paris']) {
      final offset = zone == 'Asia/Shanghai' ? 8 : 0;
      final start = DateTime.utc(
        2026,
        5,
        31,
      ).subtract(Duration(hours: offset)).millisecondsSinceEpoch;
      final end = DateTime.utc(
        2026,
        6,
        1,
      ).subtract(Duration(hours: offset)).millisecondsSinceEpoch;
      for (final entry in {
        'before': start - 1,
        'start': start,
        'last': end - 1,
        'end': end,
      }.entries) {
        final id = '$zone-${entry.key}';
        await addHistoryTrip(db, id, stamp: entry.value);
        await db.connection.update(
          'trip',
          {'time_zone': zone},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    }
    const filter = TripHistoryFilter(
      startDate: JourneyDate(2026, 5, 31),
      endDate: JourneyDate(2026, 5, 31),
    );
    final repository = TripRepository(db.connection).history;
    final ids = <String>[];
    TripHistoryCursor? cursor;
    do {
      final page = await repository.list(
        filter: filter,
        after: cursor,
        limit: 1,
      );
      ids.addAll(page.items.map((e) => e.trip.id));
      cursor = page.nextCursor;
    } while (cursor != null);
    expect(ids.toSet(), {
      for (final zone in ['Asia/Shanghai', 'UTC', 'Europe/Paris'])
        for (final suffix in ['start', 'last']) '$zone-$suffix',
    });
    expect((await repository.statistics(filter)).trips, 6);
    final unknown = (await repository.summaries([
      'Europe/Paris-start',
    ]))['Europe/Paris-start']!.trip;
    expect(
      formatJourneyDateTime(unknown.startedAt, unknown.timeZone),
      contains('UTC'),
    );
  });

  test('相对一周、本月、今年按各时区当前日计算并固定分页参考时间', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    for (final entry in {
      'utc-early': (DateTime.utc(2026, 12, 26, 8), 'UTC'),
      'shanghai-late': (DateTime.utc(2027, 1, 2, 8), 'Asia/Shanghai'),
      'shanghai-year': (DateTime.utc(2026, 12, 31, 20), 'Asia/Shanghai'),
      'utc-last-year': (DateTime.utc(2026, 12, 31, 20), 'UTC'),
      'unknown-last-year': (DateTime.utc(2026, 12, 31, 20), 'Europe/Paris'),
    }.entries) {
      await addHistoryTrip(
        db,
        entry.key,
        stamp: entry.value.$1.millisecondsSinceEpoch,
      );
      await db.connection.update(
        'trip',
        {'time_zone': entry.value.$2},
        where: 'id = ?',
        whereArgs: [entry.key],
      );
    }
    final repository = TripRepository(db.connection).history;
    final reference = DateTime.utc(2027, 1, 1, 18);
    for (final period in [TripHistoryPeriod.month, TripHistoryPeriod.year]) {
      expect(
        (await repository.list(
          filter: TripHistoryFilter(period: period, referenceTime: reference),
        )).items.map((e) => e.trip.id).toSet(),
        {'shanghai-late', 'shanghai-year'},
      );
    }
    final week = TripHistoryFilter(
      period: TripHistoryPeriod.week,
      referenceTime: reference,
    );
    final first = await repository.list(filter: week, limit: 2);
    final second = await repository.list(
      filter: week,
      after: first.nextCursor,
      limit: 10,
    );
    expect(
      [...first.items, ...second.items].map((e) => e.trip.id).toSet().length,
      5,
    );
    expect((await repository.statistics(week)).trips, 5);
  });

  test('手动城市trim、字素上限、控制字符、清除、时间回拨和删除保护', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    final now = DateTime.utc(2026, 5, 6);
    final repository = TripRepository(f.database.connection, clock: () => now);
    await repository.setCity('trip-a', '  杭州 西湖  ');
    final row = (await f.database.connection.query(
      'trip',
      where: 'id = ?',
      whereArgs: ['trip-a'],
    )).single;
    expect(row['city_name'], '杭州 西湖');
    expect(row['updated_at'], now.millisecondsSinceEpoch);
    await repository.setCity('trip-a', '👨‍👩‍👧‍👦' * 40);
    for (final input in ['城' * 41, '杭州\n西湖', '杭\u0000州', '杭\u0085州']) {
      await expectLater(
        repository.setCity('trip-a', input),
        throwsA(isA<TripValidationException>()),
      );
    }
    final rollback = TripRepository(
      f.database.connection,
      clock: () => DateTime.utc(2026, 5, 4),
    );
    await expectLater(
      rollback.setCity('trip-a', '上海'),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    await repository.setCity('trip-a', '   ');
    expect((await repository.getById('trip-a')).cityName, isNull);
    await f.database.connection.update(
      'trip',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await expectLater(
      repository.setCity('trip-a', '杭州'),
      throwsA(isA<TripNotFoundException>()),
    );
  });

  test('真实城市来源、未标注入口、城市搜索与时间组合，不从标题推测', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    final trips = TripRepository(f.database.connection);
    await trips.setCity('trip-a', r'杭%_\州');
    await trips.setCity('trip-b', '上海');
    await addHistoryTrip(
      f.database,
      'unknown',
      title: '测试数据 成都标题',
      stamp: DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
    );
    await addHistoryTrip(f.database, 'deleted-city', deleted: true);
    await f.database.connection.update(
      'trip',
      {'city_name': '已删除城市'},
      where: 'id = ?',
      whereArgs: ['deleted-city'],
    );
    final repository = trips.history;
    expect((await repository.cities()).toSet(), {r'杭%_\州', '上海'});
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(search: r'%_\'),
      )).items.single.trip.id,
      'trip-a',
    );
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(search: '上海'),
      )).items.single.trip.id,
      'trip-b',
    );
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(unmarkedCity: true),
      )).items.single.trip.id,
      'unknown',
    );
    expect((await repository.statistics(const TripHistoryFilter())).cities, 2);
    final combined = await repository.list(
      filter: const TripHistoryFilter(
        cityName: '上海',
        startDate: JourneyDate(2026, 5, 1),
        endDate: JourneyDate(2026, 5, 1),
      ),
    );
    expect(combined.items.single.trip.id, 'trip-b');
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(cityName: '上海', search: '杭'),
      )).items,
      isEmpty,
    );
    expect(
      (await repository.list(
        filter: const TripHistoryFilter(cityName: '成都'),
      )).items,
      isEmpty,
    );
  });

  test('v6到v7只增城市列，保留封面与全部旧列；新建升级结构一致', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    final photo = await f.add('v6-cover');
    await TripRepository(
      f.database.connection,
    ).history.setCover('trip-a', photo.id);
    final tables = [
      'trip',
      'place_event',
      'media',
      'track_point',
      'tracking_session',
      'tracking_segment',
      'trip_cover',
    ];
    final before = {
      for (final table in tables)
        table: await f.database.connection.query(table),
    };
    await f.database.connection.execute('DROP INDEX idx_trip_city_history');
    await f.database.connection.execute(
      'ALTER TABLE trip DROP COLUMN city_name',
    );
    await f.database.connection.setVersion(6);
    await f.reopen();
    expect(await f.database.connection.getVersion(), 7);
    for (final table in tables) {
      expect(
        await f.database.connection.query(table),
        before[table],
        reason: table,
      );
    }
    expect(
      (await TripRepository(
        f.database.connection,
      ).history.summaries(['trip-a']))['trip-a']!.cover!.id,
      photo.id,
    );
    expect(
      await f.database.connection.rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
    final fresh = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(fresh.close);
    for (final table in tables) {
      expect(
        await f.database.connection.rawQuery('PRAGMA table_info($table)'),
        await fresh.connection.rawQuery('PRAGMA table_info($table)'),
        reason: table,
      );
    }
  });

  test('旧ACTIVE/PAUSED冲突记录均可访问，不按结束状态截掉', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    await db.connection.execute('DROP TRIGGER trip_single_open_insert');
    await db.connection.execute('DROP INDEX idx_trip_single_open');
    for (final state in ['ACTIVE', 'PAUSED', 'ENDED']) {
      await addHistoryTrip(db, state, status: state);
    }
    expect(
      (await TripRepository(db.connection).history.list()).items.length,
      3,
    );
    expect((await TripRepository(db.connection).listOpen()).length, 2);
  });

  test('封面归属、媒体类型与父对象有效性在提交事务中检查', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    final own = await f.add('own');
    final other = await f.add('other', tripId: 'trip-b', eventId: 'event-2');
    final repository = TripRepository(f.database.connection).history;
    await repository.setCover('trip-a', own.id);
    await expectLater(
      repository.setCover('trip-a', other.id),
      throwsA(isA<TripValidationException>()),
    );
    await f.database.connection.update(
      'media',
      {'media_type': 'VIDEO'},
      where: 'id = ?',
      whereArgs: [own.id],
    );
    await expectLater(
      repository.setCover('trip-a', own.id),
      throwsA(isA<TripValidationException>()),
    );
    await f.database.connection.update(
      'media',
      {'media_type': 'IMAGE', 'deleted_at': 1},
      where: 'id = ?',
      whereArgs: [own.id],
    );
    await expectLater(
      repository.setCover('trip-a', own.id),
      throwsA(isA<TripValidationException>()),
    );
    final invalid = (await repository.summaries(['trip-a']))['trip-a']!;
    expect(invalid.cover, isNull);
    expect(invalid.coverId, own.id);
    await f.database.connection.update('media', {'deleted_at': null});
    await f.database.connection.update(
      'place_event',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    expect(await repository.coverCandidates('trip-a'), isEmpty);
    await expectLater(
      repository.setCover('trip-a', own.id),
      throwsA(isA<TripValidationException>()),
    );
    await f.database.connection.update(
      'trip',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await expectLater(
      repository.setCover('trip-a', null),
      throwsA(isA<TripNotFoundException>()),
    );
    expect(await repository.summaries(['trip-a']), isEmpty);
    await expectLater(
      f.database.connection.insert('trip_cover', {
        'trip_id': 'trip-b',
        'media_id': own.id,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('封面更换清除和排序后重开保持稳定身份，统计只数有效素材', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    final first = await f.add('first'), second = await f.add('second');
    await TripRepository(
      f.database.connection,
    ).history.setCover('trip-a', second.id);
    await f.database.connection.update(
      'media',
      {'sort_order': 99},
      where: 'id = ?',
      whereArgs: [second.id],
    );
    await f.reopen();
    final repository = TripRepository(f.database.connection).history;
    final summary = (await repository.summaries(['trip-a']))['trip-a']!;
    expect(summary.cover!.id, second.id);
    expect(summary.events, 2);
    expect(summary.food, 1);
    expect(summary.media, 2);
    await File(second.localPath).delete();
    expect(
      (await repository.summaries(['trip-a']))['trip-a']!.coverId,
      second.id,
    );
    await repository.setCover('trip-a', first.id);
    expect(
      (await repository.summaries(['trip-a']))['trip-a']!.cover!.id,
      first.id,
    );
    await repository.setCover('trip-a', null);
    expect((await repository.summaries(['trip-a']))['trip-a']!.coverId, isNull);
    expect(await File(first.localPath).exists(), isTrue);
    expect((await f.database.connection.query('media')).length, 2);
  });

  test('候选超过一页保持ID顺序，排除删除事件和其他旅程', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    for (var i = 0; i < 52; i++) {
      await f.add('image-${i.toString().padLeft(3, '0')}');
    }
    await f.add('other', tripId: 'trip-b', eventId: 'event-2');
    final repository = TripRepository(f.database.connection).history;
    final first = await repository.coverCandidates('trip-a', limit: 24);
    final second = await repository.coverCandidates(
      'trip-a',
      after: first.last.id,
      limit: 24,
    );
    final third = await repository.coverCandidates(
      'trip-a',
      after: second.last.id,
      limit: 24,
    );
    expect([...first, ...second, ...third].map((e) => e.id).toSet().length, 52);
    expect(third.length, 4);
  });

  test('v5增量迁移保留全部旧表列值和外键完整性', () async {
    final f = await E02Fixture.open();
    addTearDown(f.dispose);
    await f.add('migration-photo');
    final db = f.database.connection;
    await db.insert('tracking_session', {
      'trip_id': 'trip-a',
      'enabled': 0,
      'state': 'ENDED',
      'updated_at': 123,
    });
    await db.insert('tracking_segment', {
      'id': 'segment',
      'trip_id': 'trip-a',
      'started_at': 10,
      'ended_at': 20,
      'end_reason': '测试数据',
    });
    await db.insert('track_point', {
      'id': 'point',
      'trip_id': 'trip-a',
      'recorded_at': 15,
      'latitude': 31,
      'longitude': 120,
      'accuracy_meters': 5,
      'segment_id': 'segment',
    });
    await db.update('media', {
      'sort_order': 23,
      'updated_at': 456,
      'deleted_at': 789,
      'duration_ms': 1500,
    });
    final tables = [
      'trip',
      'place_event',
      'media',
      'track_point',
      'tracking_session',
      'tracking_segment',
    ];
    final before = {for (final table in tables) table: await db.query(table)};
    // 移除本批新增结构，恢复精确 v5 schema 后关闭再由生产迁移打开
    await db.execute('DROP TABLE trip_cover');
    await db.execute('DROP INDEX idx_trip_city_history');
    await db.execute('ALTER TABLE trip DROP COLUMN city_name');
    for (final index in [
      'idx_media_trip_identity',
      'idx_trip_history',
      'idx_event_history',
    ]) {
      await db.execute('DROP INDEX $index');
    }
    await db.setVersion(5);
    await f.reopen();
    expect(await f.database.connection.getVersion(), 7);
    for (final table in tables) {
      expect(
        await f.database.connection.query(table),
        before[table],
        reason: table,
      );
    }
    expect(
      await f.database.connection.rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
    expect(
      (await f.database.connection.rawQuery(
        'PRAGMA integrity_check',
      )).single.values.single,
      'ok',
    );
    expect(await f.database.connection.query('trip_cover'), isEmpty);
  });
}

Future<void> addHistoryTrip(
  AppDatabase db,
  String id, {
  String? title,
  int stamp = 1000,
  String status = 'ENDED',
  bool deleted = false,
}) => db.connection
    .insert('trip', {
      'id': id,
      'title': title ?? '测试数据 $id',
      'status': status,
      'time_zone': 'Asia/Shanghai',
      'started_at': stamp,
      'ended_at': status == 'ENDED' ? stamp + 3600000 : null,
      'updated_at': stamp + 3600000,
      'deleted_at': deleted ? 1 : null,
    })
    .then((_) {});

Future<void> addHistoryEvent(
  AppDatabase db,
  String id,
  String tripId, {
  String? name,
  bool deleted = false,
}) => db.connection
    .insert('place_event', {
      'id': id,
      'trip_id': tripId,
      'place_name': name ?? '测试数据 $id',
      'category': 'SIGHT',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': 1000,
      'updated_at': 1000,
      'deleted_at': deleted ? 1 : null,
    })
    .then((_) {});
