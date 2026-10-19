import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/journeys/presentation/cover_selection_page.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_selection.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'e04_history_repository_test.dart' show addHistoryTrip, addHistoryEvent;
import 'e02_page_test.dart' show settle;
import 'support/e02_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  for (final race in ['search', 'refresh', 'more', 'city', 'time']) {
    testWidgets('迟到$race响应不覆盖新搜索条件', (tester) async {
      final db = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      final selection = TripSelection();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        selection.dispose();
        await db.close();
      });
      for (var i = 0; i < 72; i++) {
        await addHistoryTrip(db, 'trip-${i.toString().padLeft(3, '0')}');
      }
      final reads = HistoryControlledDatabase(db.connection);
      await db.connection.update(
        'trip',
        {'city_name': '杭州'},
        where: 'id = ?',
        whereArgs: ['trip-001'],
      );
      await db.connection.update(
        'trip',
        {'city_name': '上海'},
        where: 'id = ?',
        whereArgs: ['trip-071'],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyListPage(
            repository: TripRepository(reads),
            selection: selection,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final hold = Completer<void>();
      reads.nextGate = hold;
      if (race == 'city') {
        cityDropdown(tester).onChanged!((city: '杭州', unmarked: false));
        await tester.pump();
        expect(reads.gated, isTrue);
        cityDropdown(tester).onChanged!((city: '上海', unmarked: false));
        await tester.pump();
      } else if (race == 'time') {
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '今年'))
            .onSelected!(true);
        await tester.pump();
        expect(reads.gated, isTrue);
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '全部'))
            .onSelected!(true);
        await tester.pump();
      } else if (race == 'more') {
        await scrollTo(tester, find.text('加载更多旅程'));
        await tester.tap(find.text('加载更多旅程'));
        await tester.pump();
        expect(reads.gated, isTrue);
        historyPosition(tester).jumpTo(0);
        await tester.pump();
      } else if (race == 'refresh') {
        selection.refresh();
        await tester.pump();
      } else {
        await tester.enterText(
          find.byKey(const Key('history-search')),
          'trip-001',
        );
        await tester.pump();
      }
      await tester.enterText(
        find.byKey(const Key('history-search')),
        'trip-071',
      );
      await tester.pumpAndSettle();
      expect(find.text('测试数据 trip-071'), findsOneWidget);
      expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.text('测试数据 trip-001'), findsNothing);
      expect(find.text('测试数据 trip-071'), findsOneWidget);
      expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('搜索原50条之外地点、空白与无结果、清空条件', (tester) async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final selection = TripSelection();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      selection.dispose();
      await db.close();
    });
    for (var i = 0; i < 65; i++) {
      await addHistoryTrip(db, 'trip-$i', stamp: i);
    }
    await addHistoryEvent(db, 'oldest-place', 'trip-0', name: '测试数据 特殊码头');
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyListPage(
          repository: TripRepository(db.connection),
          selection: selection,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('共 65 段可查看旅程'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('history-search')), ' 特殊码头 ');
    await tester.pumpAndSettle();
    expect(find.text('测试数据 trip-0'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('history-search')), '不存在的测试词');
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的旅程'), findsOneWidget);
    await tester.tap(find.text('清空全部条件'));
    await tester.pumpAndSettle();
    expect(find.textContaining('共 65 段可查看旅程'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('history-search')), '   ');
    await tester.pumpAndSettle();
    expect(find.textContaining('共 65 段可查看旅程'), findsOneWidget);
  });

  testWidgets('加载更多失败重试与刷新保留已加载范围和位置', (tester) async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final selection = TripSelection();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      selection.dispose();
      await db.close();
    });
    for (var i = 0; i < 68; i++) {
      await addHistoryTrip(db, 'trip-${i.toString().padLeft(3, '0')}');
    }
    final reads = HistoryControlledDatabase(db.connection);
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyListPage(
          repository: TripRepository(reads),
          selection: selection,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('加载更多旅程'));
    reads.failNext = true;
    await tester.tap(find.text('加载更多旅程'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('重试加载更多'));
    await tester.tap(find.text('重试加载更多'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('测试数据 trip-045'));
    final before = historyPosition(tester).pixels;
    final readsBeforeRefresh = reads.pageReads;
    selection.refresh();
    await tester.pumpAndSettle();
    expect(historyPosition(tester).pixels, closeTo(before, 1));
    expect(find.text('测试数据 trip-045'), findsOneWidget);
    expect(reads.pageReads - readsBeforeRefresh, 2);
  });

  testWidgets('读取失败区别空历史，重试后显示真实零值', (tester) async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final selection = TripSelection();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      selection.dispose();
      await db.close();
    });
    final reads = HistoryControlledDatabase(db.connection)..failNext = true;
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyListPage(
          repository: TripRepository(reads),
          selection: selection,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.textContaining('共 0 段'), findsNothing);
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('还没有旅程，请返回首页开始旅程'), findsOneWidget);
    expect(find.textContaining('共 0 段'), findsOneWidget);
  });

  testWidgets('手动标注城市、未知筛选、组合条件返回与清除后安全变空', (tester) async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch - 3600000;
    await addHistoryTrip(db, 'city-a', stamp: stamp);
    await addHistoryTrip(db, 'city-b', stamp: stamp);
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(db.connection),
        eventRepository: PlaceEventRepository(db.connection),
        localRecordRepository: LocalRecordRepository(db.connection),
      ),
    );
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(NavigationBar))).go('/journey-list');
    await tester.pumpAndSettle();
    cityDropdown(tester).onChanged!((city: null, unmarked: true));
    await tester.pumpAndSettle();
    expect(find.textContaining('共 2 段可查看旅程'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('edit-city-city-a')));
    await tester.tap(find.byKey(const ValueKey('edit-city-city-a')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('trip-city-field')), '  杭州  ');
    await tester.tap(find.text('保存城市'));
    await tester.pumpAndSettle();
    historyPosition(tester).jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
    cityDropdown(tester).onChanged!((city: '杭州', unmarked: false));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('history-search')), 'city-a');
    await tester.pumpAndSettle();
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '今年'))
        .onSelected!(true);
    await tester.pumpAndSettle();
    await scrollTo(
      tester,
      find.byKey(const ValueKey('journey-city-a-timeline')),
    );
    await tester.tap(find.byKey(const ValueKey('journey-city-a-timeline')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('修改城市'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除标注'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的旅程'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('history-search')))
          .controller!
          .text,
      'city-a',
    );
    expect(cityDropdown(tester).value, (city: '杭州', unmarked: false));
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '今年')).selected,
      isTrue,
    );
    expect(find.text('杭州（已无有效旅程）'), findsWidgets);
    await tester.tap(find.text('清空全部条件'));
    await tester.pumpAndSettle();
    expect(find.textContaining('共 2 段可查看旅程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('仅剩缓存且原图缺失的候选不能覆盖已有封面', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final first = (await tester.runAsync(() => f.add('valid-cover')))!;
    final missing = (await tester.runAsync(() => f.add('missing-cover')))!;
    await tester.runAsync(() => f.cache.get(missing));
    await tester.runAsync(() => File(missing.localPath).delete());
    await TripRepository(
      f.database.connection,
    ).history.setCover('trip-a', first.id);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: CoverSelectionPage(
          tripId: 'trip-a',
          repository: TripRepository(f.database.connection).history,
          cache: f.cache,
          selectedId: first.id,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('choose-cover-missing-cover')));
    await settle(tester);
    expect(find.text('原照片已缺失，请选择其他已保存照片'), findsOneWidget);
    expect(
      (await f.database.connection.query('trip_cover')).single['media_id'],
      first.id,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('封面选择、更换清除跨首页/历史/旅记一致，失效不改写身份', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final f = (await tester.runAsync(E02Fixture.open))!;
    final first = (await tester.runAsync(() => f.add('cover-a')))!;
    await tester.runAsync(() => f.add('cover-b'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(f.database.connection),
        eventRepository: PlaceEventRepository(f.database.connection),
        localRecordRepository: LocalRecordRepository(f.database.connection),
        mediaRepository: f.media,
        thumbnailCache: f.cache,
      ),
    );
    await settle(tester);
    final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
    router.go('/journey-list');
    await settle(tester);
    await scrollTo(tester, find.text('选择封面').first);
    await tester.tap(find.text('选择封面').first);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('choose-cover-cover-a')));
    await settle(tester);
    expect(
      tester
          .widget<JourneyCover>(find.byType(JourneyCover).first)
          .item
          ?.coverId,
      'cover-a',
    );
    router.go('/journeys');
    await settle(tester);
    final homeCovers = tester.widgetList<JourneyCover>(
      find.byType(JourneyCover),
    );
    expect(homeCovers.any((cover) => cover.item?.coverId == 'cover-a'), isTrue);
    router.go('/journeys/trip-a/journal');
    await settle(tester);
    expect(
      tester
          .widget<JourneyCover>(find.byType(JourneyCover).first)
          .item
          ?.coverId,
      'cover-a',
    );
    await tester.tap(find.text('更换封面'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('choose-cover-cover-b')));
    await settle(tester);
    expect(
      tester
          .widget<JourneyCover>(find.byType(JourneyCover).first)
          .item
          ?.coverId,
      'cover-b',
    );
    await f.database.connection.update(
      'media',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['cover-b'],
    );
    router.go('/journey-list');
    await settle(tester);
    expect(find.text('封面已失效'), findsOneWidget);
    expect(
      (await f.database.connection.query('trip_cover')).single['media_id'],
      'cover-b',
    );
    await scrollTo(tester, find.text('更换封面'));
    await tester.tap(find.text('更换封面'));
    await settle(tester);
    await tester.tap(find.text('清除封面'));
    await settle(tester);
    expect(await f.database.connection.query('trip_cover'), isEmpty);
    expect(await tester.runAsync(() => File(first.localPath).exists()), isTrue);
    expect(tester.takeException(), isNull);
  });
}

Finder historyScroll() => find.descendant(
  of: find.byType(JourneyListPage),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  ),
);
DropdownButton<({String? city, bool unmarked})> cityDropdown(
  WidgetTester tester,
) => tester.widget(find.byKey(const Key('history-city-filter')));
ScrollPosition historyPosition(WidgetTester tester) =>
    tester.state<ScrollableState>(historyScroll()).position;
Future<void> scrollTo(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    450,
    scrollable: historyScroll(),
    maxScrolls: 160,
  );
  await tester.pumpAndSettle();
}

/// 每个门禁只拦截下一次历史读取，查询结果先从真实 SQLite 取得再延迟交付
class HistoryControlledDatabase implements Database {
  HistoryControlledDatabase(this.database);
  @override
  final Database database;
  Completer<void>? nextGate;
  bool gated = false, failNext = false;
  int pageReads = 0;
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
  }) async {
    final gate = nextGate;
    nextGate = null;
    if (gate != null) gated = true;
    if (failNext) {
      failNext = false;
      throw StateError('测试数据：读取失败');
    }
    if (table == 'trip t') pageReads++;
    final rows = await database.query(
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
    await gate?.future;
    return rows;
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => database.rawQuery(sql, arguments);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
