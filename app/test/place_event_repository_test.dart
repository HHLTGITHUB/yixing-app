import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/journey_time.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('新增读取编辑清空文字及软删除均保留稳定归属和元数据', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-crud');
    var now = DateTime.utc(2026, 9, 21, 12);
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => now,
    );
    final eventId = _eventId(1);
    final created = await repository.create(
      'trip-crud',
      eventId,
      PlaceEventInput(
        placeName: '  西湖边  ',
        category: PlaceCategory.sight,
        arrivedAt: DateTime.utc(2026, 9, 21, 9),
        departedAt: DateTime.utc(2026, 9, 21, 10),
        memo: '  第一行\n第二行  ',
        review: '  很喜欢  ',
      ),
    );

    expect(created.id, eventId);
    expect(created.tripId, 'trip-crud');
    expect(created.source, PlaceEventSource.manual);
    expect(created.confirmation, PlaceEventConfirmation.confirmed);
    expect(created.latitude, isNull);
    expect(created.longitude, isNull);
    expect(created.memo, '第一行\n第二行');
    expect(created.version, 0);

    await database.connection.update(
      'place_event',
      {'latitude': 30.25, 'longitude': 120.16},
      where: 'id = ?',
      whereArgs: [eventId],
    );

    now = DateTime.utc(2026, 9, 21, 13);
    final updated = await repository.update(
      'trip-crud',
      eventId,
      PlaceEventInput(
        placeName: '西湖边',
        category: PlaceCategory.other,
        arrivedAt: created.arrivedAt,
        memo: '   ',
        review: '',
      ),
    );
    expect(updated.id, eventId);
    expect(updated.tripId, 'trip-crud');
    expect(updated.departedAt, isNull);
    expect(updated.memo, isNull);
    expect(updated.review, isNull);
    expect(updated.latitude, 30.25);
    expect(updated.longitude, 120.16);

    now = DateTime.utc(2026, 9, 21, 14);
    final deleted = await repository.delete('trip-crud', eventId);
    expect(deleted.id, eventId);
    expect(
      await database.connection.query(
        'place_event',
        where: 'id = ?',
        whereArgs: [eventId],
      ),
      hasLength(1),
    );
    await expectLater(
      repository.getById('trip-crud', eventId),
      throwsA(isA<PlaceEventNotFoundException>()),
    );
    await expectLater(
      repository.update(
        'trip-crud',
        eventId,
        PlaceEventInput(
          placeName: '不能复活',
          category: PlaceCategory.other,
          arrivedAt: created.arrivedAt,
        ),
      ),
      throwsA(isA<PlaceEventNotFoundException>()),
    );
    expect(
      (await database.connection.query(
        'place_event',
        columns: ['deleted_at'],
        where: 'id = ?',
        whereArgs: [eventId],
      )).single['deleted_at'],
      now.millisecondsSinceEpoch,
    );
  });

  test('同一表单重试幂等，不覆盖不同内容或已删除记录', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-retry');
    var now = DateTime.utc(2026, 9, 21, 12);
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => now,
    );
    final eventId = _eventId(2);
    final input = PlaceEventInput(
      placeName: '重试地点',
      category: PlaceCategory.food,
      arrivedAt: DateTime.utc(2026, 9, 21, 9),
    );

    final first = await repository.create('trip-retry', eventId, input);
    now = DateTime.utc(2026, 9, 21, 13);
    final retried = await repository.create('trip-retry', eventId, input);
    expect(retried.updatedAt, first.updatedAt);
    expect(await _eventCount(database.connection), 1);

    await expectLater(
      repository.create(
        'trip-retry',
        eventId,
        PlaceEventInput(
          placeName: '不同内容',
          category: PlaceCategory.food,
          arrivedAt: input.arrivedAt,
        ),
      ),
      throwsA(isA<PlaceEventConflictException>()),
    );
    await repository.delete('trip-retry', eventId);
    await expectLater(
      repository.create('trip-retry', eventId, input),
      throwsA(isA<PlaceEventConflictException>()),
    );
    expect(await _eventCount(database.connection), 1);
  });

  test('跨旅程事件 ID、缺失旅程和已删除旅程均被数据层拒绝', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-owner');
    await _insertTrip(database.connection, id: 'trip-other');
    await _insertTrip(
      database.connection,
      id: 'trip-deleted',
      deletedAt: DateTime.utc(2026, 9, 21, 11),
    );
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 12),
    );
    final eventId = _eventId(3);
    final input = PlaceEventInput(
      placeName: '归属测试',
      category: PlaceCategory.other,
      arrivedAt: DateTime.utc(2026, 9, 21, 9),
    );
    await repository.create('trip-owner', eventId, input);

    await expectLater(
      repository.getById('trip-other', eventId),
      throwsA(isA<PlaceEventNotFoundException>()),
    );
    await expectLater(
      repository.update('trip-other', eventId, input),
      throwsA(isA<PlaceEventNotFoundException>()),
    );
    await expectLater(
      repository.delete('trip-other', eventId),
      throwsA(isA<PlaceEventNotFoundException>()),
    );
    await expectLater(
      repository.create('missing-trip', _eventId(4), input),
      throwsA(isA<PlaceEventTripNotFoundException>()),
    );
    await expectLater(
      repository.create('trip-deleted', _eventId(5), input),
      throwsA(isA<PlaceEventTripNotFoundException>()),
    );
  });

  test('地点、备忘录和评价按用户可见字符执行边界校验', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-length');
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 12),
    );
    final family = '👨‍👩‍👧‍👦';
    final valid = PlaceEventInput(
      placeName: List.filled(120, family).join(),
      category: PlaceCategory.other,
      arrivedAt: DateTime.utc(2026, 9, 21, 9),
      memo: List.filled(5000, family).join(),
      review: List.filled(2000, family).join(),
    );
    await repository.create('trip-length', _eventId(6), valid);

    for (final input in [
      PlaceEventInput(
        placeName: '   ',
        category: PlaceCategory.other,
        arrivedAt: valid.arrivedAt,
      ),
      PlaceEventInput(
        placeName: List.filled(121, family).join(),
        category: PlaceCategory.other,
        arrivedAt: valid.arrivedAt,
      ),
      PlaceEventInput(
        placeName: '备忘录过长',
        category: PlaceCategory.other,
        arrivedAt: valid.arrivedAt,
        memo: List.filled(5001, family).join(),
      ),
      PlaceEventInput(
        placeName: '评价过长',
        category: PlaceCategory.other,
        arrivedAt: valid.arrivedAt,
        review: List.filled(2001, family).join(),
      ),
    ]) {
      await expectLater(
        repository.create('trip-length', _eventId(7), input),
        throwsA(isA<PlaceEventValidationException>()),
      );
    }
    expect(await _eventCount(database.connection), 1);
  });

  test('暂停和已结束旅程可补记，时间范围及未知结束时间保持真实', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-paused', status: 'PAUSED');
    await _insertTrip(
      database.connection,
      id: 'trip-ended',
      status: 'ENDED',
      endedAt: DateTime.utc(2026, 9, 21, 11),
    );
    await _insertTrip(
      database.connection,
      id: 'trip-ended-unknown',
      status: 'ENDED',
    );
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 12),
    );
    await repository.create(
      'trip-paused',
      _eventId(8),
      _input(DateTime.utc(2026, 9, 21, 9)),
    );
    await repository.create(
      'trip-ended',
      _eventId(9),
      _input(
        DateTime.utc(2026, 9, 21, 10),
        departedAt: DateTime.utc(2026, 9, 21, 11),
      ),
    );
    await repository.create(
      'trip-ended-unknown',
      _eventId(10),
      _input(DateTime.utc(2026, 9, 21, 10)),
    );

    final invalidInputs = [
      _input(DateTime.utc(2026, 9, 21, 7, 59)),
      _input(
        DateTime.utc(2026, 9, 21, 10),
        departedAt: DateTime.utc(2026, 9, 21, 9),
      ),
      _input(DateTime.utc(2026, 9, 21, 12, 1)),
      _input(
        DateTime.utc(2026, 9, 21, 10),
        departedAt: DateTime.utc(2026, 9, 21, 12, 1),
      ),
    ];
    for (var index = 0; index < invalidInputs.length; index++) {
      await expectLater(
        repository.create(
          'trip-paused',
          _eventId(20 + index),
          invalidInputs[index],
        ),
        throwsA(isA<PlaceEventValidationException>()),
      );
    }
    await expectLater(
      repository.create(
        'trip-ended',
        _eventId(23),
        _input(DateTime.utc(2026, 9, 21, 11, 1)),
      ),
      throwsA(isA<PlaceEventValidationException>()),
    );
    await expectLater(
      repository.create(
        'trip-ended',
        _eventId(24),
        _input(
          DateTime.utc(2026, 9, 21, 10),
          departedAt: DateTime.utc(2026, 9, 21, 11, 1),
        ),
      ),
      throwsA(isA<PlaceEventValidationException>()),
    );
    final unknown = await TripRepository(
      database.connection,
    ).getById('trip-ended-unknown');
    expect(unknown.endedAt, isNull);
  });

  test('编辑删除遇到时钟回拨不写入，重复删除保持首次删除时间', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-clock');
    var now = DateTime.utc(2026, 9, 21, 12);
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => now,
    );
    final eventId = _eventId(24);
    final input = _input(DateTime.utc(2026, 9, 21, 9));
    await repository.create('trip-clock', eventId, input);

    now = DateTime.utc(2026, 9, 21, 11);
    await expectLater(
      repository.update('trip-clock', eventId, input),
      throwsA(isA<PlaceEventDeviceTimeRollbackException>()),
    );
    await expectLater(
      repository.delete('trip-clock', eventId),
      throwsA(isA<PlaceEventDeviceTimeRollbackException>()),
    );
    expect(
      (await repository.getById('trip-clock', eventId)).updatedAt,
      DateTime.utc(2026, 9, 21, 12),
    );

    now = DateTime.utc(2026, 9, 21, 13);
    await repository.delete('trip-clock', eventId);
    final firstDeletedAt = (await database.connection.query(
      'place_event',
      columns: ['deleted_at'],
      where: 'id = ?',
      whereArgs: [eventId],
    )).single['deleted_at'];
    now = DateTime.utc(2026, 9, 21, 8);
    await repository.delete('trip-clock', eventId);
    final repeatedDeletedAt = (await database.connection.query(
      'place_event',
      columns: ['deleted_at'],
      where: 'id = ?',
      whereArgs: [eventId],
    )).single['deleted_at'];
    expect(repeatedDeletedAt, firstDeletedAt);
  });

  test('结束旅程不能早于已有未删除地点，未知离开时间不被无限延续', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(
      database.connection,
      id: 'trip-end-range',
      status: 'ACTIVE',
    );
    final eventRepository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 12),
    );
    await eventRepository.create(
      'trip-end-range',
      _eventId(25),
      _input(
        DateTime.utc(2026, 9, 21, 9),
        departedAt: DateTime.utc(2026, 9, 21, 11),
      ),
    );
    await expectLater(
      TripRepository(
        database.connection,
        clock: () => DateTime.utc(2026, 9, 21, 10),
      ).end('trip-end-range'),
      throwsA(isA<TripValidationException>()),
    );
    expect(
      (await TripRepository(
        database.connection,
      ).getById('trip-end-range')).status,
      TripStatus.active,
    );

    await eventRepository.update(
      'trip-end-range',
      _eventId(25),
      _input(DateTime.utc(2026, 9, 21, 9)),
    );
    final ended = await TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 10),
    ).end('trip-end-range');
    expect(ended.endedAt, DateTime.utc(2026, 9, 21, 10));
  });

  test('Asia Shanghai 跨 UTC 日期归组，跨午夜事件只属于到达日', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-timezone');
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 23),
    );
    final crossDay = await repository.create(
      'trip-timezone',
      _eventId(26),
      _input(
        DateTime.utc(2026, 9, 21, 15),
        departedAt: DateTime.utc(2026, 9, 22),
      ),
    );
    await repository.create(
      'trip-timezone',
      _eventId(27),
      _input(DateTime.utc(2026, 9, 21, 16, 30)),
    );

    final dates = await repository.listDates('trip-timezone');
    expect(dates, [
      const JourneyDate(2026, 9, 22),
      const JourneyDate(2026, 9, 21),
    ]);
    final arrivalDay = await repository.listByDate(
      'trip-timezone',
      const JourneyDate(2026, 9, 21),
    );
    final departureDay = await repository.listByDate(
      'trip-timezone',
      const JourneyDate(2026, 9, 22),
    );
    expect(arrivalDay.items.single.id, crossDay.id);
    expect(
      departureDay.items.map((event) => event.id),
      isNot(contains(crossDay.id)),
    );
    expect(crossDay.departedAt, DateTime.utc(2026, 9, 22));
  });

  test('UTC 可新增，其他 IANA 时区只允许按 UTC 兜底查看', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 21, 8),
      idGenerator: () => 'trip-utc',
    ).create('UTC 旅程', timeZone: 'UTC');
    await _insertTrip(
      database.connection,
      id: 'trip-unsupported-zone',
      timeZone: 'America/New_York',
    );
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 22),
    );
    await repository.create(
      'trip-utc',
      _eventId(28),
      _input(DateTime.utc(2026, 9, 21, 16, 30)),
    );
    await database.connection.insert('place_event', {
      'id': _eventId(29),
      'trip_id': 'trip-unsupported-zone',
      'place_name': '只读地点',
      'category': 'OTHER',
      'source': 'AUTO',
      'confirmation': 'SUGGESTED',
      'arrived_at': DateTime.utc(2026, 9, 21, 16, 30).millisecondsSinceEpoch,
      'updated_at': DateTime.utc(2026, 9, 21, 17).millisecondsSinceEpoch,
    });

    expect(await repository.listDates('trip-unsupported-zone'), [
      const JourneyDate(2026, 9, 21),
    ]);
    await expectLater(
      repository.create(
        'trip-unsupported-zone',
        _eventId(30),
        _input(DateTime.utc(2026, 9, 21, 17)),
      ),
      throwsA(isA<UnsupportedJourneyTimeZoneException>()),
    );
    await expectLater(
      repository.update(
        'trip-unsupported-zone',
        _eventId(29),
        _input(DateTime.utc(2026, 9, 21, 17)),
      ),
      throwsA(isA<UnsupportedJourneyTimeZoneException>()),
    );
  });

  test('同时间按 ID 稳定分页，其他旅程和软删除记录不会混入', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-page');
    await _insertTrip(database.connection, id: 'trip-page-other');
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 9, 22),
    );
    final arrivedAt = DateTime.utc(2026, 9, 21, 9);
    for (var index = 0; index < 56; index++) {
      await repository.create(
        'trip-page',
        _eventId(100 + index),
        PlaceEventInput(
          placeName: '分页测试 $index',
          category: PlaceCategory.other,
          arrivedAt: arrivedAt,
        ),
      );
    }
    await repository.create(
      'trip-page-other',
      _eventId(200),
      _input(arrivedAt),
    );
    await repository.delete('trip-page', _eventId(155));

    final first = await repository.listByDate(
      'trip-page',
      const JourneyDate(2026, 9, 21),
    );
    final second = await repository.listByDate(
      'trip-page',
      const JourneyDate(2026, 9, 21),
      after: first.nextCursor,
    );
    final ids = [
      ...first.items,
      ...second.items,
    ].map((event) => event.id).toList();
    expect(first.items, hasLength(50));
    expect(ids, hasLength(55));
    expect(ids.toSet(), hasLength(55));
    expect(ids, orderedEquals([...ids]..sort()));
    expect(ids, isNot(contains(_eventId(155))));
    expect(ids, isNot(contains(_eventId(200))));
  });

  test('跨日编辑和删除当天最后一条后日期列表立即更新', () async {
    final database = await _openMemoryDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, id: 'trip-date-refresh');
    var now = DateTime.utc(2026, 9, 24);
    final repository = PlaceEventRepository(
      database.connection,
      clock: () => now,
    );
    final eventId = _eventId(301);
    await repository.create(
      'trip-date-refresh',
      eventId,
      _input(DateTime.utc(2026, 9, 21, 15)),
    );
    expect(await repository.listDates('trip-date-refresh'), [
      const JourneyDate(2026, 9, 21),
    ]);

    now = DateTime.utc(2026, 9, 24, 1);
    await repository.update(
      'trip-date-refresh',
      eventId,
      _input(DateTime.utc(2026, 9, 22, 16, 30)),
    );
    expect(await repository.listDates('trip-date-refresh'), [
      const JourneyDate(2026, 9, 23),
    ]);

    now = DateTime.utc(2026, 9, 24, 2);
    await repository.delete('trip-date-refresh', eventId);
    expect(await repository.listDates('trip-date-refresh'), isEmpty);
  });

  test('文件数据库关闭重开后地点和文字仍正确保留', () async {
    final directory = await Directory.systemTemp.createTemp('yixing_events_');
    final path = '${directory.path}/test.db';
    var database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      await _insertTrip(database.connection, id: 'trip-file');
      await PlaceEventRepository(
        database.connection,
        clock: () => DateTime.utc(2026, 9, 21, 12),
      ).create(
        'trip-file',
        _eventId(300),
        PlaceEventInput(
          placeName: '重启后还在',
          category: PlaceCategory.stay,
          arrivedAt: DateTime.utc(2026, 9, 21, 9),
          memo: '保留的备忘录',
          review: '保留的评价',
        ),
      );
      await database.close();

      database = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      final restored = await PlaceEventRepository(
        database.connection,
      ).getById('trip-file', _eventId(300));
      expect(restored.placeName, '重启后还在');
      expect(restored.memo, '保留的备忘录');
      expect(restored.review, '保留的评价');
    } finally {
      await database.close();
      if (directory.path.startsWith(Directory.systemTemp.path) &&
          directory.uri.pathSegments.any(
            (part) => part.startsWith('yixing_events_'),
          )) {
        await directory.delete(recursive: true);
      }
    }
  });
}

Future<AppDatabase> _openMemoryDatabase() =>
    AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);

Future<void> _insertTrip(
  Database database, {
  required String id,
  String status = 'ENDED',
  String timeZone = 'Asia/Shanghai',
  DateTime? endedAt,
  DateTime? deletedAt,
}) async {
  final startedAt = DateTime.utc(2026, 9, 21, 8);
  await database.insert('trip', {
    'id': id,
    'title': '测试旅程 $id',
    'status': status,
    'time_zone': timeZone,
    'started_at': startedAt.millisecondsSinceEpoch,
    'ended_at': endedAt?.millisecondsSinceEpoch,
    'updated_at': startedAt.millisecondsSinceEpoch,
    'deleted_at': deletedAt?.millisecondsSinceEpoch,
  });
}

PlaceEventInput _input(DateTime arrivedAt, {DateTime? departedAt}) =>
    PlaceEventInput(
      placeName: '测试地点',
      category: PlaceCategory.other,
      arrivedAt: arrivedAt,
      departedAt: departedAt,
    );

String _eventId(int value) =>
    '00000000-0000-4000-8000-${value.toString().padLeft(12, '0')}';

Future<int> _eventCount(Database database) async => Sqflite.firstIntValue(
  await database.rawQuery('SELECT COUNT(*) FROM place_event'),
)!;
