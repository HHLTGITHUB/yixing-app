import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journeys_page.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/place_timeline_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_tab_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('本地自然周左右边界、超过50条和删除事件排除', () async {
    final db = await _database();
    addTearDown(db.close);
    final now = DateTime(2026, 9, 27, 23, 59);
    final monday = DateTime(2026, 9, 21);
    final next = DateTime(2026, 9, 28);
    await _trip(
      db,
      'before',
      at: monday.subtract(const Duration(milliseconds: 1)),
    );
    await _trip(db, 'start', at: monday);
    await _trip(db, 'end', at: next.subtract(const Duration(milliseconds: 1)));
    await _trip(db, 'next', at: next);
    for (var i = 0; i < 55; i++) {
      await _trip(db, 'bulk$i', at: monday.add(const Duration(hours: 2)));
    }
    await _trip(db, 'deleted', at: monday, deleted: true);
    await _event(db, 'kept', 'start');
    await _event(db, 'deleted-event', 'start', deleted: true);
    await _event(db, 'deleted-parent', 'deleted');
    final repo = TripRepository(db.connection, clock: () => now);
    expect((await repo.listEnded()).length, 50);
    expect(await repo.homeStatistics(), (weeklyTrips: 57, events: 1));
    final nextRepo = TripRepository(db.connection, clock: () => next);
    expect((await nextRepo.homeStatistics()).weeklyTrips, 1);
  });

  testWidgets('三入口与旧路径可达，空旅程不冒充路线', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    final router = await _mount(tester, db);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.text('位置未获取'), findsOneWidget);
    expect(find.textContaining('天气暂未接入'), findsOneWidget);
    expect(find.text('0'), findsNWidgets(2));
    await _tab(tester, '旅程', 1);
    expect(find.text('还没有旅程，请返回首页开始旅程'), findsOneWidget);
    await _tab(tester, '我的', 2);
    expect(find.text('本机记录'), findsOneWidget);
    router.go('/records');
    await tester.pumpAndSettle();
    expect(find.text('记录概览'), findsOneWidget);
    router.go('/map');
    await tester.pumpAndSettle();
    expect(find.text('地图'), findsOneWidget);
    router.go('/journeys');
    await tester.pumpAndSettle();
    expect(find.text('开始旅程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旅程入口直达图05，旅记与轨迹共用卡片 tripId', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(db, 'card-trip');
    await _trip(db, 'other-trip');
    final router = await _mount(tester, db);

    await _tab(tester, '旅程', 1);
    expect(find.text('过往旅程'), findsOneWidget);
    expect(find.text('card-trip'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('journey-card-trip-timeline')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('journey-card-trip-timeline')));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'card-trip',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('过往旅程'),
      -450,
      scrollable: _listScroll(),
    );
    expect(find.text('过往旅程'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('journey-card-trip-tracks')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('journey-card-trip-tracks')));
    await tester.pumpAndSettle();
    final trackPage = tester.widget<TripTabPage>(find.byType(TripTabPage));
    expect(trackPage.tripId, 'card-trip');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    expect(find.text('切换旅程'), findsNothing);
    expect(find.text('card-trip'), findsOneWidget);
    expect(find.text('轨迹回看尚未接入'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('过往旅程'),
      -450,
      scrollable: _listScroll(),
    );
    expect(find.text('过往旅程'), findsOneWidget);

    router.go('/journeys/other-trip/tracks');
    await tester.pumpAndSettle();
    expect(find.text('other-trip'), findsOneWidget);
    expect(find.text('card-trip'), findsNothing);
    router.go('/journey-list');
    await tester.pumpAndSettle();

    await db.connection.update(
      'trip',
      {'deleted_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: ['card-trip'],
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('journey-card-trip-timeline')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('journey-card-trip-timeline')));
    await tester.pumpAndSettle();
    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    await tester.tap(find.text('返回旅程列表'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('过往旅程'),
      -450,
      scrollable: _listScroll(),
    );
    expect(find.text('过往旅程'), findsOneWidget);

    router.go('/journeys/missing/tracks');
    await tester.pumpAndSettle();
    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    await tester.tap(find.text('返回旅程列表'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('过往旅程'),
      -450,
      scrollable: _listScroll(),
    );
    expect(find.text('过往旅程'), findsOneWidget);
  });

  testWidgets('显式旅程跨Tab保留，删除回退，失效旧链接不串旅程', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(db, 'history', at: DateTime.utc(2026, 9, 20));
    await _trip(db, 'active', status: 'ACTIVE');
    await _event(db, 'history-event', 'history');
    await _event(db, 'active-event', 'active');
    final router = await _mount(tester, db);
    await _tab(tester, '时间轴', 1);
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'active',
    );
    await tester.tap(find.text('切换旅程'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    await tester.tap(find.text('history'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'history',
    );
    expect(find.text('history-event'), findsOneWidget);
    await _tab(tester, '轨迹', 2);
    expect(find.text('history'), findsOneWidget);
    expect(find.text('轨迹回看尚未接入'), findsOneWidget);
    await TripRepository(db.connection).deleteEnded('history');
    await _tab(tester, '时间轴', 1);
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'active',
    );
    expect(find.text('history-event'), findsNothing);
    await _tab(tester, '轨迹', 2);
    expect(find.text('active'), findsOneWidget);
    router.go('/journeys/missing/events');
    await tester.pumpAndSettle();
    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    router.go('/timeline');
    await tester.pumpAndSettle();
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'active',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('显式选择最近50条之外旅程仍有效，删除最后一段安全变空', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    for (var i = 0; i < 52; i++) {
      await _trip(
        db,
        'trip$i',
        at: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
      );
    }
    final router = await _mount(tester, db);
    router.go('/journeys/trip0/events');
    await tester.pumpAndSettle();
    router.go('/tracks');
    await tester.pumpAndSettle();
    expect(find.text('trip0'), findsOneWidget);
    await db.connection.update('trip', {'deleted_at': 1});
    await _tab(tester, '时间轴', 1);
    expect(find.text('还没有可查看的旅程'), findsOneWidget);
    expect(find.byType(PlaceTimelinePage), findsNothing);
  });

  testWidgets('旧数据冲突不自动选旅程，明确选择后仍保留警示', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await db.connection.execute('DROP TRIGGER trip_single_open_insert');
    await db.connection.execute('DROP INDEX idx_trip_single_open');
    await _trip(db, '冲突一', status: 'ACTIVE');
    await _trip(db, '冲突二', status: 'PAUSED');
    await _mount(tester, db);
    expect(find.text('检测到多段未结束旅程，请逐一确认并结束多余旅程'), findsOneWidget);
    expect(find.text('开始旅程'), findsNothing);
    await _tab(tester, '时间轴', 1);
    expect(find.byType(PlaceTimelinePage), findsNothing);
    expect(find.text('请先选择要查看的旅程'), findsOneWidget);
    await tester.tap(find.text('切换旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('冲突二'));
    await tester.pumpAndSettle();
    await _tab(tester, '轨迹', 2);
    expect(find.text('冲突二'), findsOneWidget);
    expect(find.textContaining('检测到多段未结束旅程'), findsOneWidget);
  });

  testWidgets('加载、聚合失败与重试不冒充零数据', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    final gate = _ControlledDatabase(db.connection)..hold = Completer<void>();
    await tester.pumpWidget(_app(db, repository: TripRepository(gate)));
    await tester.pump();
    expect(find.text('正在读取本机旅程…'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    gate.fail = true;
    gate.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    gate.fail = false;
    gate.hold = null;
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('开始旅程'), findsOneWidget);
  });

  testWidgets('图05列表读取失败可重试，ACTIVE与PAUSED显示真实状态', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(db, 'active-list', status: 'ACTIVE');
    final gate = _ControlledDatabase(db.connection);
    await tester.pumpWidget(_app(db, repository: TripRepository(gate)));
    await tester.pumpAndSettle();
    gate.failQueries = true;
    await _tab(tester, '旅程', 1);
    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.textContaining('共 0 段'), findsNothing);
    gate.failQueries = false;
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    expect(find.text('active-list'), findsOneWidget);
    expect(find.textContaining('进行中'), findsOneWidget);

    await db.connection.update(
      'trip',
      {'status': 'PAUSED'},
      where: 'id = ?',
      whereArgs: ['active-list'],
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('已暂停'), findsOneWidget);
  });

  testWidgets('图05详情返回慢速重读与失败重试保留滚动位置', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _manyEndedTrips(db);
    final gate = _ControlledDatabase(db.connection);
    await tester.pumpWidget(_app(db, repository: TripRepository(gate)));
    await tester.pumpAndSettle();
    await _tab(tester, '旅程', 1);
    final listScroll = _listScroll();
    await tester.scrollUntilVisible(
      find.text('review-10'),
      350,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(listScroll).position.pixels;
    expect(before, greaterThan(1000));

    await tester.tap(find.text('review-10'));
    await tester.pumpAndSettle();
    gate.holdQueries = Completer<void>();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    gate.holdQueries!.complete();
    gate.holdQueries = null;
    await tester.pumpAndSettle();
    final after = tester.state<ScrollableState>(listScroll).position.pixels;
    debugPrint('A02-U1 详情返回：$before -> $after');
    expect(after, closeTo(before, 1));

    await tester.tap(find.text('review-10'));
    await tester.pumpAndSettle();
    gate.failQueries = true;
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    gate.failQueries = false;
    await tester.tap(find.text('重新读取'));
    await tester.pumpAndSettle();
    final retried = tester.state<ScrollableState>(listScroll).position.pixels;
    debugPrint('A02-U1 详情失败重试：$before -> $retried');
    expect(retried, closeTo(before, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('图05列表与选择旅程列表不串用滚动位置', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _manyEndedTrips(db);
    await _mount(tester, db);
    await _tab(tester, '旅程', 1);
    final listScroll = _listScroll();
    await tester.scrollUntilVisible(
      find.text('review-10'),
      350,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(listScroll).position.pixels;
    expect(before, greaterThan(1000));

    final router = GoRouter.of(tester.element(find.byType(JourneyListPage)));
    router.push('/journey-list?select=1');
    await tester.pumpAndSettle();
    expect(find.text('选择旅程'), findsOneWidget);
    expect(tester.state<ScrollableState>(listScroll).position.pixels, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester.widget<JourneyListPage>(find.byType(JourneyListPage)).selectOnly,
      isFalse,
    );
    expect(
      tester.state<ScrollableState>(listScroll).position.pixels,
      closeTo(before, 1),
    );
  });

  testWidgets('图05删除返回刷新，列表变短后位置保持在有效范围', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _manyEndedTrips(db);
    await _mount(tester, db);
    await _tab(tester, '旅程', 1);
    final listScroll = _listScroll();
    await tester.scrollUntilVisible(
      find.text('review-20'),
      350,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(listScroll).position.pixels;
    await tester.tap(find.text('review-20'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('删除旅程'));
    await tester.tap(find.text('删除旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除旅程'));
    await tester.pumpAndSettle();
    expect(find.text('review-20'), findsNothing);
    expect((await TripRepository(db.connection).listEnded()).length, 24);

    await tester.scrollUntilVisible(
      find.text('review-21'),
      350,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('review-21'));
    await tester.pumpAndSettle();
    // 测试库外部删除余下多数记录，验证短列表恢复时不会越界
    await db.connection.update('trip', {
      'deleted_at': DateTime.now().millisecondsSinceEpoch,
    }, where: "id NOT IN ('review-0', 'review-1', 'review-2')");
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(listScroll).position;
    debugPrint(
      'A02-U1 删除与缩短：返回前=$before，返回后=${position.pixels}，最大=${position.maxScrollExtent}',
    );
    expect(find.text('review-21'), findsNothing);
    expect(position.pixels, inInclusiveRange(0, position.maxScrollExtent));
    await tester.drag(listScroll, const Offset(0, 600));
    await tester.pumpAndSettle();
    // 封面卡片更高且列表按需构建，滚回统计所在的页头再核对原总数
    await tester.scrollUntilVisible(
      find.textContaining('共 3 段可查看旅程'),
      -450,
      scrollable: listScroll,
    );
    expect(find.textContaining('共 3 段可查看旅程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ACTIVE与PAUSED返回刷新，创建入口重复点击不叠加', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _mount(tester, db);
    final start = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始旅程'),
    );
    start.onPressed!();
    start.onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('这次，想去哪儿'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '测试数据-新增');
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('当前旅程'), findsOneWidget);
    expect(find.text('开始旅程'), findsNothing);
    await tester.tap(find.text('进入旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂停旅程'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('旅程已暂停'), findsOneWidget);
    expect(find.text('查看暂停旅程'), findsOneWidget);
    expect(find.textContaining('正在记录位置'), findsNothing);
    expect((await TripRepository(db.connection).listOpen()).length, 1);
  });

  testWidgets('自动回退不冒充明确选择，出现当前旅程后两个Tab同步优先', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(db, 'default-history');
    await _mount(tester, db);
    await _tab(tester, '时间轴', 1);
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'default-history',
    );
    await _trip(db, 'new-current', status: 'ACTIVE');
    await _tab(tester, '轨迹', 2);
    expect(find.text('new-current'), findsOneWidget);
    await _tab(tester, '时间轴', 1);
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'new-current',
    );
  });

  testWidgets('时间轴内编辑删除返回刷新，结束回首页同步且选择保留', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(db, 'tab-trip', status: 'ACTIVE');
    await _event(db, 'tab-event', 'tab-trip');
    await _mount(tester, db);
    await _tab(tester, '时间轴', 1);
    await tester.tap(find.text('tab-event'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑地点记录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '更新后地点');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('更新后地点'), findsOneWidget);
    expect(find.text('tab-event'), findsNothing);
    await tester.tap(find.text('更新后地点'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除地点记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有地点记录'), findsOneWidget);
    await _tab(tester, '轨迹', 2);
    await tester.tap(find.text('查看旅程详情'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('结束旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认结束'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('已结束'), findsOneWidget);
    await _tab(tester, '时间轴', 1);
    expect(
      tester.widget<PlaceTimelinePage>(find.byType(PlaceTimelinePage)).tripId,
      'tab-trip',
    );
    await _tab(tester, '首页', 0);
    expect(find.text('开始旅程'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('tab-trip'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('时间轴旧日期编辑返回保留日期，不被导航刷新重置', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _trip(
      db,
      'multi-date',
      status: 'ACTIVE',
      at: DateTime.utc(2026, 9, 19),
    );
    await _event(db, 'recent-event', 'multi-date');
    await _event(db, 'older-event', 'multi-date');
    await db.connection.update(
      'place_event',
      {'arrived_at': DateTime.utc(2026, 9, 20, 9).millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: ['older-event'],
    );
    await _mount(tester, db);
    await _tab(tester, '时间轴', 1);
    await tester.tap(find.widgetWithText(ChoiceChip, '2026-09-20'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('older-event'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑地点记录'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('place-name-field')), '旧日期已更新');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('旧日期已更新'), findsOneWidget);
    expect(find.text('recent-event'), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2026-09-20'))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 360.0]) {
    testWidgets('长中文标题与安全区 $width宽 / 1.3文字缩放', (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = await _database();
      addTearDown(db.close);
      await _trip(db, '长中文标题测试数据'.padRight(120, '很'), status: 'PAUSED');
      await _trip(db, '长历史标题'.padRight(120, '长'));
      await _mount(tester, db);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _tab(tester, '轨迹', 2);
      expect(tester.takeException(), isNull);
      await _tab(tester, '我的', 2);
      expect(tester.takeException(), isNull);
    });
  }
}

Future<AppDatabase> _database() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);

Future<void> _trip(
  AppDatabase db,
  String id, {
  String status = 'ENDED',
  DateTime? at,
  bool deleted = false,
}) async {
  final start = (at ?? DateTime.utc(2026, 9, 21, 8)).millisecondsSinceEpoch;
  await db.connection.insert('trip', {
    'id': id,
    'title': id,
    'status': status,
    'time_zone': 'Asia/Shanghai',
    'started_at': start,
    'ended_at': status == 'ENDED' ? start + 3600000 : null,
    'updated_at': start,
    'deleted_at': deleted ? start : null,
  });
}

Future<void> _manyEndedTrips(AppDatabase db) async {
  for (var i = 0; i < 25; i++) {
    await _trip(
      db,
      'review-$i',
      at: DateTime.utc(2026, 9, 25).subtract(Duration(days: i)),
    );
  }
}

Finder _listScroll() => find.descendant(
  of: find.byType(JourneyListPage),
  // E04 搜索框自带横向滚动，原位置断言继续只针对纵向旅程列表
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  ),
);

Future<void> _event(
  AppDatabase db,
  String id,
  String tripId, {
  bool deleted = false,
}) async {
  await db.connection.insert('place_event', {
    'id': id,
    'trip_id': tripId,
    'place_name': id,
    'category': 'SIGHT',
    'source': 'MANUAL',
    'confirmation': 'CONFIRMED',
    'arrived_at': DateTime.utc(2026, 9, 21, 9).millisecondsSinceEpoch,
    'updated_at': DateTime.utc(2026, 9, 21, 9).millisecondsSinceEpoch,
    'deleted_at': deleted ? 1 : null,
  });
}

YixingApp _app(AppDatabase db, {TripRepository? repository}) => YixingApp(
  hasSeenOnboarding: true,
  repository:
      repository ??
      TripRepository(db.connection, clock: () => DateTime(2026, 9, 26, 12)),
  eventRepository: PlaceEventRepository(db.connection),
  localRecordRepository: LocalRecordRepository(db.connection),
);

Future<GoRouter> _mount(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(_app(db));
  await tester.pumpAndSettle();
  return GoRouter.of(tester.element(find.byType(JourneysPage)));
}

Future<void> _tab(WidgetTester tester, String label, int index) async {
  if (label == '时间轴' || label == '轨迹') {
    final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
    router.go(label == '时间轴' ? '/timeline' : '/tracks');
  } else {
    await tester.tap(find.widgetWithText(NavigationDestination, label));
  }
  await tester.pumpAndSettle();
  final selectedIndex = label == '轨迹' ? 1 : index;
  expect(
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
    selectedIndex,
  );
}

/// 故障只注入测试数据库代理，正常查询仍走真实 SQLite
class _ControlledDatabase implements Database {
  _ControlledDatabase(this.database);
  @override
  final Database database;
  Completer<void>? hold;
  Completer<void>? holdQueries;
  bool fail = false;
  bool failQueries = false;

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (hold != null) await hold!.future;
    if (fail) throw StateError('测试数据-故障注入');
    return database.rawQuery(sql, arguments);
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
  }) async {
    if (holdQueries != null) await holdQueries!.future;
    if (failQueries) throw StateError('测试数据-查询故障');
    return database.query(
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
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
