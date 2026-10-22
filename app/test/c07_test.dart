import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/journeys/presentation/journeys_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/profile/domain/local_record_summary.dart';
import 'package:yixing_app/features/profile/presentation/local_record_page.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  group('本机记录统计', () {
    test('空库统计为零，且读取失败返回错误而非零值', () async {
      final database = await _openMemoryDatabase();
      final repository = LocalRecordRepository(database.connection);

      final summary = await repository.readSummary();
      expect(summary.tripCount, 0);
      expect(summary.openTripCount, 0);
      expect(summary.endedTripCount, 0);
      expect(summary.placeEventCount, 0);

      await database.close();
      await expectLater(
        repository.readSummary(),
        throwsA(isA<LocalRecordStorageException>()),
      );
    });

    test('统计包含所有旅程状态并排除各类已删除记录', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      await database.connection.execute('DROP INDEX idx_trip_single_open');
      await database.connection.execute('DROP TRIGGER trip_single_open_insert');
      await database.connection.execute('DROP TRIGGER trip_single_open_update');
      await _insertTrip(database.connection, 'active', 'ACTIVE');
      await _insertTrip(database.connection, 'paused', 'PAUSED');
      await _insertTrip(database.connection, 'ended', 'ENDED');
      await _insertTrip(
        database.connection,
        'deleted-trip',
        'ENDED',
        deletedAt: 9,
      );
      await _insertPlace(database.connection, 'event-active', 'active');
      await _insertPlace(database.connection, 'event-ended', 'ended');
      await _insertPlace(
        database.connection,
        'event-deleted',
        'ended',
        deletedAt: 9,
      );
      await _insertPlace(
        database.connection,
        'event-parent-deleted',
        'deleted-trip',
      );

      final summary = await LocalRecordRepository(
        database.connection,
      ).readSummary();
      expect(summary.tripCount, 3);
      expect(summary.openTripCount, 2);
      expect(summary.endedTripCount, 1);
      expect(summary.placeEventCount, 2);
    });

    test('超过五十段历史时概览全量统计，列表仍只返回五十段', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      final batch = database.connection.batch();
      for (var index = 0; index < 60; index++) {
        batch.insert('trip', _tripRow('ended-$index', 'ENDED'));
      }
      await batch.commit(noResult: true);

      final summary = await LocalRecordRepository(
        database.connection,
      ).readSummary();
      expect(summary.tripCount, 60);
      expect(summary.endedTripCount, 60);
      expect(
        await TripRepository(database.connection).listEnded(),
        hasLength(50),
      );
    });
  });

  group('旅程逻辑删除', () {
    test('只标记目标已结束旅程并保留元数据和全部关联行', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      const now = 100000;
      final row = _tripRow(
        'target',
        'ENDED',
        startedAt: 1000,
        endedAt: 3000,
        updatedAt: 4000,
        version: 7,
        ownerId: 'owner-local',
        syncState: 'LOCAL',
      );
      await database.connection.insert('trip', row);
      await _insertTrip(database.connection, 'other', 'ENDED');
      await _insertPlace(database.connection, 'event-target', 'target');
      await database.connection.insert('track_point', {
        'id': 'track-target',
        'trip_id': 'target',
        'recorded_at': 2000,
        'latitude': 25.0,
        'longitude': 121.0,
        'accuracy_meters': 5.0,
      });
      // 测试只保留媒体关联行，不创建对应文件
      await database.connection.insert('media', {
        'id': 'media-target',
        'trip_id': 'target',
        'event_id': 'event-target',
        'media_type': 'IMAGE',
        'local_path': 'test-only/not-a-real-file.jpg',
        'byte_size': 10,
        'content_type': 'image/jpeg',
        'updated_at': 2500,
      });
      final before = (await database.connection.query(
        'trip',
        where: 'id = ?',
        whereArgs: ['target'],
      )).single;

      await TripRepository(
        database.connection,
        clock: () => DateTime.fromMillisecondsSinceEpoch(now, isUtc: true),
      ).deleteEnded('target');

      final after = (await database.connection.query(
        'trip',
        where: 'id = ?',
        whereArgs: ['target'],
      )).single;
      expect(after['deleted_at'], now);
      expect(after['updated_at'], now);
      for (final key in before.keys.where(
        (key) => key != 'deleted_at' && key != 'updated_at',
      )) {
        expect(after[key], before[key], reason: '$key should be preserved');
      }
      expect(
        await _rowsFor(database.connection, 'trip', 'other'),
        hasLength(1),
      );
      expect(
        await _rowsFor(database.connection, 'place_event', 'event-target'),
        hasLength(1),
      );
      expect(
        await _rowsFor(database.connection, 'track_point', 'track-target'),
        hasLength(1),
      );
      expect(
        await _rowsFor(database.connection, 'media', 'media-target'),
        hasLength(1),
      );
      expect(
        await TripRepository(database.connection).listEnded(),
        hasLength(1),
      );
      final summary = await LocalRecordRepository(
        database.connection,
      ).readSummary();
      expect(summary.tripCount, 1);
      expect(summary.openTripCount, 0);
      expect(summary.endedTripCount, 1);
      expect(summary.placeEventCount, 0);
      await expectLater(
        TripRepository(database.connection).getById('target'),
        throwsA(isA<TripNotFoundException>()),
      );
      final eventRepository = PlaceEventRepository(database.connection);
      await expectLater(
        eventRepository.listDates('target'),
        throwsA(isA<PlaceEventTripNotFoundException>()),
      );
      await expectLater(
        eventRepository.create(
          'target',
          '10000000-0000-4000-8000-000000000001',
          PlaceEventInput(
            placeName: '新地点',
            category: PlaceCategory.other,
            arrivedAt: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
          ),
        ),
        throwsA(isA<PlaceEventTripNotFoundException>()),
      );
      await expectLater(
        eventRepository.update(
          'target',
          'event-target',
          PlaceEventInput(
            placeName: '修改地点',
            category: PlaceCategory.other,
            arrivedAt: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
          ),
        ),
        throwsA(isA<PlaceEventTripNotFoundException>()),
      );
      await expectLater(
        eventRepository.delete('target', 'event-target'),
        throwsA(isA<PlaceEventTripNotFoundException>()),
      );
    });

    test('ACTIVE、PAUSED 和不存在的 ID 均拒绝删除', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      await _insertTrip(database.connection, 'open', 'ACTIVE');
      final repository = TripRepository(database.connection);

      await expectLater(
        repository.deleteEnded('open'),
        throwsA(isA<TripDeletionNotAllowedException>()),
      );
      await database.connection.update(
        'trip',
        {'status': 'PAUSED'},
        where: 'id = ?',
        whereArgs: ['open'],
      );
      await expectLater(
        repository.deleteEnded('open'),
        throwsA(isA<TripDeletionNotAllowedException>()),
      );
      await expectLater(
        repository.deleteEnded('missing'),
        throwsA(isA<TripNotFoundException>()),
      );
      expect(
        (await _rowsFor(
          database.connection,
          'trip',
          'open',
        )).single['deleted_at'],
        isNull,
      );
    });

    test('幂等重试保留首次时间，未知 ended_at 不会被补造', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      await database.connection.insert(
        'trip',
        _tripRow(
          'unknown-ended',
          'ENDED',
          startedAt: 1000,
          endedAt: null,
          updatedAt: 2000,
        ),
      );
      var now = DateTime.fromMillisecondsSinceEpoch(3000, isUtc: true);
      final repository = TripRepository(database.connection, clock: () => now);

      await repository.deleteEnded('unknown-ended');
      final first = (await _rowsFor(
        database.connection,
        'trip',
        'unknown-ended',
      )).single;
      now = DateTime.fromMillisecondsSinceEpoch(9000, isUtc: true);
      await repository.deleteEnded('unknown-ended');
      final second = (await _rowsFor(
        database.connection,
        'trip',
        'unknown-ended',
      )).single;

      expect(first['ended_at'], isNull);
      expect(second['ended_at'], isNull);
      expect(second['deleted_at'], 3000);
      expect(second['updated_at'], 3000);
    });

    test('设备时间回拨和数据库写入失败都回滚删除', () async {
      final database = await _openMemoryDatabase();
      addTearDown(database.close);
      await database.connection.insert(
        'trip',
        _tripRow(
          'rollback',
          'ENDED',
          startedAt: 1000,
          endedAt: 4000,
          updatedAt: 5000,
        ),
      );
      final before = (await _rowsFor(
        database.connection,
        'trip',
        'rollback',
      )).single;
      await expectLater(
        TripRepository(
          database.connection,
          clock: () => DateTime.fromMillisecondsSinceEpoch(4999, isUtc: true),
        ).deleteEnded('rollback'),
        throwsA(isA<DeviceTimeRollbackException>()),
      );
      expect(
        (await _rowsFor(database.connection, 'trip', 'rollback')).single,
        before,
      );

      await database.connection.execute('''
        CREATE TRIGGER reject_trip_delete BEFORE UPDATE OF deleted_at ON trip
        WHEN OLD.id = 'rollback'
        BEGIN SELECT RAISE(ABORT, 'simulated test write failure'); END
      ''');
      await expectLater(
        TripRepository(
          database.connection,
          clock: () => DateTime.fromMillisecondsSinceEpoch(6000, isUtc: true),
        ).deleteEnded('rollback'),
        throwsA(isA<TripStorageException>()),
      );
      expect(
        (await _rowsFor(database.connection, 'trip', 'rollback')).single,
        before,
      );
    });

    test('关闭并重开文件库后删除状态仍保留', () async {
      final directory = await Directory.systemTemp.createTemp('yixing_c07_');
      final path = '${directory.path}${Platform.pathSeparator}c07.db';
      try {
        var database = await AppDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        await _insertTrip(database.connection, 'persisted', 'ENDED');
        await TripRepository(
          database.connection,
          clock: () => DateTime.utc(2030),
        ).deleteEnded('persisted');
        await database.close();

        database = await AppDatabase.open(
          factory: databaseFactoryFfi,
          path: path,
        );
        expect(
          (await _rowsFor(
            database.connection,
            'trip',
            'persisted',
          )).single['deleted_at'],
          DateTime.utc(2030).millisecondsSinceEpoch,
        );
        expect(await TripRepository(database.connection).listEnded(), isEmpty);
        await database.close();
      } finally {
        await directory.delete(recursive: true);
      }
    });
  });

  testWidgets('我的到本机记录可查看、取消删除并在成功后刷新列表和统计', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertTrip(
      database.connection,
      'ended-flow',
      'ENDED',
      title: '山海旅程',
    );
    await _insertPlace(database.connection, 'event-flow', 'ended-flow');
    await tester.pumpWidget(_app(database));
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本机记录'));
    await tester.pumpAndSettle();
    expect(find.text('未删除旅程'), findsOneWidget);
    expect(find.text('未删除地点记录'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(3));
    await tester.tap(find.text('查看旅程'));
    await tester.pumpAndSettle();
    // E04 已移除 50 条限制，保留真实旅程和事件总数的原验收语义
    expect(find.text('共 1 段可查看旅程 · 1 个地点事件'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('山海旅程'),
      450,
      scrollable: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('山海旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除旅程'));
    await tester.pumpAndSettle();
    expect(find.textContaining('“山海旅程”'), findsOneWidget);
    expect(find.textContaining('没有恢复入口'), findsOneWidget);
    expect(find.textContaining('不会清理磁盘空间'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(
      (await _rowsFor(
        database.connection,
        'trip',
        'ended-flow',
      )).single['deleted_at'],
      isNull,
    );
    expect(find.text('旅程摘要'), findsOneWidget);

    await database.connection.execute('''
      CREATE TRIGGER reject_flow_delete BEFORE UPDATE OF deleted_at ON trip
      WHEN OLD.id = 'ended-flow'
      BEGIN SELECT RAISE(ABORT, 'simulated test write failure'); END
    ''');
    await tester.tap(find.text('删除旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除旅程'));
    await tester.pumpAndSettle();
    expect(find.text('本机记录保存失败，请稍后重试'), findsOneWidget);
    expect(find.text('旅程摘要'), findsOneWidget);
    expect(
      (await _rowsFor(
        database.connection,
        'trip',
        'ended-flow',
      )).single['deleted_at'],
      isNull,
    );
    await database.connection.execute('DROP TRIGGER reject_flow_delete');

    await tester.tap(find.text('删除旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除旅程'));
    await tester.pumpAndSettle();
    expect(find.text('山海旅程'), findsNothing);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本机记录'));
    await tester.pumpAndSettle();
    expect(find.text('本机记录'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('读取失败显示错误，重试后恢复统计', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final repository = _FailOnceLocalRecordRepository(database.connection);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: LocalRecordPage(repository: repository),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('本机记录暂时没有读取成功'), findsOneWidget);
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('未删除旅程'), findsOneWidget);
    expect(find.text('还没有本机记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('数据与隐私页说明当前本机保存和未开放功能', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await tester.pumpWidget(_app(database));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据与隐私'));
    await tester.pumpAndSettle();

    expect(find.textContaining('旅程、地点、备忘录、评价和明确开启后的轨迹保存在本机'), findsOneWidget);
    expect(find.textContaining('没有 APP 登录、云同步或云备份'), findsOneWidget);
    expect(find.textContaining('更换设备不会自动带走这些记录'), findsOneWidget);
    expect(find.textContaining('清除应用数据'), findsOneWidget);
    expect(find.textContaining('本地备份导出尚未开放'), findsOneWidget);
    expect(find.textContaining('普通用户恢复入口尚未开放'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('地图与持续记录'), 200);
    expect(find.textContaining('单独查看地图不会保存轨迹'), findsOneWidget);
    expect(find.textContaining('没有上传照片或视频'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧链接打开已删除旅程时提示并能回到列表', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertTrip(
      database.connection,
      'stale-trip',
      'ENDED',
      deletedAt: 5000,
    );
    final tripRepository = TripRepository(database.connection);
    final router = GoRouter(
      initialLocation: '/journeys/stale-trip',
      routes: [
        GoRoute(
          path: '/journeys/:id',
          builder: (_, state) => JourneyDetailPage(
            repository: tripRepository,
            tripId: state.pathParameters['id']!,
          ),
        ),
        GoRoute(
          // U1 后首页和真实旅程列表分离，失效深链回到图 05 路径
          path: '/journey-list',
          builder: (_, _) => const Scaffold(body: Text('旅程列表')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    await tester.tap(find.text('返回旅程列表'));
    await tester.pumpAndSettle();
    expect(find.text('旅程列表'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/journey-list');
    expect(tester.takeException(), isNull);
  });

  testWidgets('直接打开已结束旅程删除后回到旅程列表', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, 'direct-trip', 'ENDED');
    final router = await _mountApp(tester, database);
    router.go('/journeys/direct-trip');
    await tester.pumpAndSettle();
    expect(router.canPop(), isFalse);

    await _confirmJourneyDelete(tester);

    expect(tester.takeException(), isNull);
    expect(router.routeInformationProvider.value.uri.path, '/journey-list');
    expect(find.text('过往旅程'), findsOneWidget);
    expect(find.text('旅程摘要'), findsNothing);
    expect(
      (await _rowsFor(
        database.connection,
        'trip',
        'direct-trip',
      )).single['deleted_at'],
      isNotNull,
    );
  });

  testWidgets('删除等待期间时间线入口禁用且提交后回到列表', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertTrip(database.connection, 'waiting-trip', 'ENDED');
    final delayedDatabase = _WaitingDatabase(database.connection);
    final repository = TripRepository(delayedDatabase);
    await _mountApp(tester, database, repository: repository);
    await tester.ensureVisible(find.text('waiting-trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('waiting-trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除旅程'));
    await tester.pumpAndSettle();
    expect(delayedDatabase.started, isTrue);
    expect(find.text('旅程已删除'), findsNothing);
    expect(
      (await _rowsFor(
        database.connection,
        'trip',
        'waiting-trip',
      )).single['deleted_at'],
      isNull,
    );

    final timelineButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '查看地点时间线'),
    );
    expect(timelineButton.onPressed, isNull);
    await tester.tap(find.text('查看地点时间线'));
    await tester.pumpAndSettle();
    expect(find.text('旅程摘要'), findsOneWidget);
    expect(find.text('地点时间线'), findsNothing);

    delayedDatabase.release.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('旅程摘要'), findsNothing);
    expect(find.text('还没有已结束的旅程'), findsOneWidget);
    expect(
      (await _rowsFor(
        database.connection,
        'trip',
        'waiting-trip',
      )).single['deleted_at'],
      isNotNull,
    );
  });

  testWidgets('已删除父旅程的新增和编辑旧链接显示删除提示', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await _insertTrip(
      database.connection,
      'removed-parent',
      'ENDED',
      deletedAt: 5000,
    );
    final router = await _mountApp(tester, database);

    for (final route in [
      '/journeys/removed-parent/events/new',
      '/journeys/removed-parent/events/10000000-0000-4000-8000-000000000051/edit',
    ]) {
      router.go(route);
      await tester.pumpAndSettle();
      expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
      expect(find.text('返回旅程列表'), findsOneWidget);
      await tester.tap(find.text('返回旅程列表'));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, '/journeys');
      expect(tester.takeException(), isNull);
    }
  });
}

Future<AppDatabase> _openMemoryDatabase() =>
    AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);

Future<AppDatabase> _openWidgetDatabase() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);

YixingApp _app(AppDatabase database, {TripRepository? repository}) => YixingApp(
  hasSeenOnboarding: true,
  repository: repository ?? TripRepository(database.connection),
  eventRepository: PlaceEventRepository(database.connection),
  localRecordRepository: LocalRecordRepository(database.connection),
);

Future<GoRouter> _mountApp(
  WidgetTester tester,
  AppDatabase database, {
  TripRepository? repository,
}) async {
  await tester.pumpWidget(_app(database, repository: repository));
  await tester.pumpAndSettle();
  return GoRouter.of(tester.element(find.byType(JourneysPage)));
}

Future<void> _confirmJourneyDelete(WidgetTester tester) async {
  await tester.tap(find.text('删除旅程'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, '删除旅程'));
  await tester.pumpAndSettle();
}

Map<String, Object?> _tripRow(
  String id,
  String status, {
  String? title,
  int startedAt = 1000,
  int? endedAt = 3000,
  int updatedAt = 4000,
  int version = 0,
  String? ownerId,
  String syncState = 'LOCAL',
  int? deletedAt,
}) => {
  'id': id,
  'owner_id': ownerId,
  'title': title ?? id,
  'status': status,
  'time_zone': 'Asia/Shanghai',
  'started_at': startedAt,
  'ended_at': status == 'ENDED' ? endedAt : null,
  'version': version,
  'updated_at': updatedAt,
  'deleted_at': deletedAt,
  'sync_state': syncState,
};

Future<void> _insertTrip(
  Database database,
  String id,
  String status, {
  String? title,
  int? deletedAt,
}) => database.insert(
  'trip',
  _tripRow(id, status, title: title, deletedAt: deletedAt),
);

Future<void> _insertPlace(
  Database database,
  String eventId,
  String tripId, {
  int? deletedAt,
}) => database.insert('place_event', {
  'id': eventId,
  'trip_id': tripId,
  'place_name': eventId,
  'category': 'OTHER',
  'source': 'MANUAL',
  'confirmation': 'CONFIRMED',
  'arrived_at': 2000,
  'updated_at': 2500,
  'deleted_at': deletedAt,
});

Future<List<Map<String, Object?>>> _rowsFor(
  Database database,
  String table,
  String id,
) => database.query(table, where: 'id = ?', whereArgs: [id]);

// 仅延迟事务开始，放行后仍执行正式 SQLite 删除逻辑
class _WaitingDatabase implements Database {
  _WaitingDatabase(this.database);

  @override
  final Database database;
  final release = Completer<void>();
  bool started = false;

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) async {
    started = true;
    await release.future;
    return database.transaction(action, exclusive: exclusive);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => database.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );

  // 首页新增只读聚合，延迟写测试仍代理真实 SQLite 读取
  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => database.rawQuery(sql, arguments);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailOnceLocalRecordRepository extends LocalRecordRepository {
  _FailOnceLocalRecordRepository(super.database);

  bool _failed = false;

  @override
  Future<LocalRecordSummary> readSummary() {
    if (!_failed) {
      _failed = true;
      throw const LocalRecordStorageException();
    }
    return super.readSummary();
  }
}
