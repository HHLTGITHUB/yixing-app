import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

const _channel = MethodChannel('com.yixing.app/tracking');
final _now = DateTime.utc(2026, 9, 26, 12);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('概览统计全量有效事件，最近查询有界、稳定倒序且不读取长文本', () async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    await _seedTrip(db, 'b', status: 'ENDED');
    await _seedEvents(db, 'a', 12);
    await _seedEvents(db, 'b', 3);
    await db.connection.update(
      'place_event',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: [_id('a', 11)],
    );
    final repository = PlaceEventRepository(db.connection);
    final result = await repository.overview('a');
    expect(result.total, 11);
    expect(result.recent, hasLength(5));
    expect(result.recent.map((event) => event.id), [
      _id('a', 10),
      _id('a', 9),
      _id('a', 8),
      _id('a', 7),
      _id('a', 6),
    ]);
    expect(
      result.recent.every(
        (event) =>
            event.tripId == 'a' && event.memo == null && event.review == null,
      ),
      isTrue,
    );
    expect((await repository.getById('a', _id('a', 10))).memo, hasLength(5000));
    await db.connection.update(
      'place_event',
      {'arrived_at': _now.millisecondsSinceEpoch},
      where: 'id IN (?, ?)',
      whereArgs: [_id('a', 0), _id('a', 1)],
    );
    expect(
      (await repository.overview(
        'a',
        limit: 2,
      )).recent.map((event) => event.id),
      [_id('a', 1), _id('a', 0)],
    );
  });

  test('概览区分真实空数据、无效归属、软删除和无效上限', () async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a', status: 'ENDED');
    final repository = PlaceEventRepository(db.connection);
    expect((await repository.overview('a')).total, 0);
    for (final limit in [0, 21]) {
      await expectLater(
        repository.overview('a', limit: limit),
        throwsA(isA<PlaceEventValidationException>()),
      );
    }
    await expectLater(
      repository.overview('missing'),
      throwsA(isA<PlaceEventTripNotFoundException>()),
    );
    await db.connection.update(
      'trip',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['a'],
    );
    await expectLater(
      repository.overview('a'),
      throwsA(isA<PlaceEventTripNotFoundException>()),
    );
  });

  for (final scene in [
    'manual',
    'starting',
    'recording',
    'paused',
    'interrupted',
    'status-error',
    'ended',
  ]) {
    testWidgets('真实旅程和本机会话区分 $scene 状态，进入页不启动服务', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final db = await _database();
      addTearDown(db.close);
      final status = scene == 'paused'
          ? 'PAUSED'
          : scene == 'ended'
          ? 'ENDED'
          : 'ACTIVE';
      await _seedTrip(db, 'a', status: status);
      if (scene != 'manual') {
        await _session(
          db,
          scene == 'starting'
              ? 'STARTING'
              : status == 'ACTIVE'
              ? 'RECORDING'
              : status,
        );
      }
      var starts = 0;
      _bridge((call) async {
        if (call.method == 'runningTripId') {
          if (scene == 'status-error') {
            throw PlatformException(code: 'status_unavailable');
          }
          return ['recording', 'starting'].contains(scene) ? 'a' : null;
        }
        if (call.method == 'start') starts++;
        return null;
      });
      await tester.pumpWidget(_detail(db, tracking: true));
      await tester.pumpAndSettle();
      final expected = switch (scene) {
        'manual' => '位置未开始记录',
        'starting' => '正在启动或等待首个位置',
        'recording' => '正在记录',
        'paused' => '旅程已暂停',
        'interrupted' => '记录中断，请在前台确认继续',
        'status-error' => '采集状态无法确认，请稍后重试',
        _ => '旅程已结束',
      };
      expect(find.text(expected), findsOneWidget);
      expect(starts, 0);
      if ([
        'paused',
        'ended',
        'status-error',
        'starting',
        'recording',
      ].contains(scene)) {
        expect(find.text('确认继续记录'), findsNothing);
        expect(find.text('开始记录轨迹'), findsNothing);
      }
      if (scene == 'interrupted') expect(find.text('确认继续记录'), findsOneWidget);
      if (scene == 'ended') {
        expect(find.text('删除旅程'), findsOneWidget);
        expect(find.text('暂停旅程'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('采集摘要失败可重试，仍允许暂停和手动补记', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    final tracking = _FailingSummary(db.connection, db.path);
    await tester.pumpWidget(_detail(db, trackingRepository: tracking));
    await tester.pumpAndSettle();
    expect(find.text('轨迹摘要读取失败，请稍后重试'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '手动补记'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('重试读取采集状态'));
    await tester.pumpAndSettle();
    expect(find.text('位置未开始记录'), findsOneWidget);
    await tester.tap(find.text('暂停旅程'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  for (final fails in [false, true]) {
    testWidgets('明确开启及恢复请求 ${fails ? '失败' : '成功'}，确认和提交期间保护重复操作', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final db = await _database();
      addTearDown(db.close);
      await _seedTrip(db, 'a');
      await _session(db, 'RECORDING');
      final release = Completer<void>();
      var starts = 0;
      _bridge((call) async {
        if (call.method == 'start') {
          starts++;
          await release.future;
          if (fails) throw PlatformException(code: 'test_start_failed');
        }
        return null;
      });
      await tester.pumpWidget(_detail(db, tracking: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认继续记录'));
      await tester.pumpAndSettle();
      expect(starts, 0);
      expect(find.text('开始记录轨迹？'), findsOneWidget);
      await tester.tap(find.text('开始记录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(starts, 1);
      expect(find.text('正在启动或等待首个位置'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '暂停旅程'))
            .onPressed,
        isNull,
      );
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(JourneyDetailPage), findsOneWidget);
      release.complete();
      await tester.pumpAndSettle();
      if (fails) {
        expect(find.textContaining('轨迹未开始：'), findsOneWidget);
        expect(find.text('确认继续记录'), findsOneWidget);
      } else {
        expect(find.text('正在启动或等待首个位置'), findsOneWidget);
        // 启动宽限使用真实墙上时钟，pump 的虚拟时间不能代替它
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(seconds: 31)),
        );
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text('确认继续记录'), findsOneWidget);
      }
      expect(starts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  for (final end in [false, true]) {
    testWidgets('${end ? '结束' : '暂停'}事务提交而原生停止失败时保持数据库事实', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final db = await _database();
      addTearDown(db.close);
      await _seedTrip(db, 'a');
      await _session(db, 'RECORDING');
      final release = Completer<void>();
      _bridge((call) async {
        if (call.method == 'runningTripId') return 'a';
        if (call.method == 'stop') {
          await release.future;
          throw PlatformException(code: 'stop_failed');
        }
        return null;
      });
      await tester.pumpWidget(_detail(db, tracking: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text(end ? '结束旅程' : '暂停旅程'));
      if (end) {
        await tester.pumpAndSettle();
        await tester.tap(find.text('确认结束'));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(end ? '已结束' : '已暂停'), findsOneWidget);
      expect(
        (await TripRepository(db.connection).getById('a')).status,
        end ? TripStatus.ended : TripStatus.paused,
      );
      release.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('轨迹服务处理失败：stop_failed'), findsOneWidget);
      expect(find.text(end ? '已结束' : '已暂停'), findsOneWidget);
      expect(find.text('正在记录'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('非 Android 平台只读摘要，继续旅程不会启动采集', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a', status: 'PAUSED');
    await _session(db, 'PAUSED');
    var calls = 0;
    _bridge((call) async {
      calls++;
      return null;
    });
    await tester.pumpWidget(_detail(db, tracking: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续旅程'));
    await tester.pumpAndSettle();
    expect(find.text('当前平台可查看摘要和手动记录'), findsOneWidget);
    expect(find.text('开始记录轨迹'), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('查询失败和未知数量不能显示假零，重试后显示真实空事件', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    final events = _ControlledOverview(db.connection)..fail = true;
    await tester.pumpWidget(_detail(db, events: events));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('重试读取地点记录'));
    await tester.pumpAndSettle();
    events.fail = false;
    await tester.tap(find.text('重试读取地点记录'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    expect(find.text('还没有地点记录'), findsOneWidget);
    expect(events.reads, 2);
  });

  testWidgets('摘要轮询和无变化详情返回保持位置，事件不随轮询重查', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    await _seedEvents(db, 'a', 12);
    final events = _ControlledOverview(db.connection);
    final router = _router(db, events: events, tracking: true);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(ValueKey('record-event-${_id('a', 9)}')),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .widget<ListView>(find.byType(ListView))
        .controller!;
    final before = controller.offset;
    expect(before, greaterThan(0));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(controller.offset, before);
    expect(events.reads, 1);
    await tester.tap(find.byKey(ValueKey('record-event-${_id('a', 9)}')));
    await tester.pumpAndSettle();
    expect(find.text('测试数据 · 子页 a / ${_id('a', 9)}'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(events.reads, 2);
    expect(controller.offset, before);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('补记编辑删除真实 SQLite 返回后同步最近记录和全量计数', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    final events = PlaceEventRepository(db.connection);
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(db.connection),
        eventRepository: events,
        localRecordRepository: LocalRecordRepository(db.connection),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('进入旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手动补记'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('place-name-field')),
      '测试数据 · 新地点',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    expect((await events.overview('a')).total, 1);
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('修正'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('修正'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('place-name-field')),
      '测试数据 · 修正后',
    );
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-place-event')));
    await tester.pumpAndSettle();
    final event = (await events.overview('a')).recent.single;
    await tester.ensureVisible(
      find.byKey(ValueKey('record-event-${event.id}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('record-event-${event.id}')));
    await tester.pumpAndSettle();
    expect(find.text('测试数据 · 修正后'), findsOneWidget);
    await tester.tap(find.byTooltip('删除地点记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(find.text('测试数据 · 修正后'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('0'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  for (final size in [const Size(390, 844), const Size(360, 844)]) {
    testWidgets('${size.width.toInt()} 宽长中文和安全区，最后卡片可完整滚动到固定栏之上', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 34);
      addTearDown(tester.view.reset);
      final db = await _database();
      addTearDown(db.close);
      await _seedTrip(db, 'a', long: true);
      await _seedEvents(db, 'a', 9, long: true);
      await tester.pumpWidget(_detail(db, scale: size.width == 360 ? 1.3 : 1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final last = find.byKey(ValueKey('record-event-${_id('a', 4)}'));
      await tester.ensureVisible(find.text('查看地点时间线'));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(last).dy,
        lessThan(
          tester.getTopLeft(find.widgetWithText(FilledButton, '手动补记')).dy,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('旅程 ID 切换和组件销毁后迟到结果不串页、不泄漏异常', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a', status: 'ENDED');
    await _seedTrip(db, 'b', status: 'ENDED');
    await _seedEvents(db, 'b', 1);
    final events = _ControlledOverview(db.connection)..delayedTrip = 'a';
    await tester.pumpWidget(_detail(db, events: events));
    await tester.pump();
    await tester.pumpWidget(_detail(db, events: events, tripId: 'b'));
    await tester.pumpAndSettle();
    events.release.complete((total: 99, recent: <PlaceEvent>[]));
    await tester.pumpAndSettle();
    expect(find.text('测试数据 · b'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });

  testWidgets('采集请求失败在页面销毁后完成，不更新已销毁组件', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    final release = Completer<void>();
    _bridge((call) async {
      if (call.method == 'start') {
        await release.future;
        throw PlatformException(code: 'late_failure');
      }
      return null;
    });
    await tester.pumpWidget(_detail(db, tracking: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始记录轨迹'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始记录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
    release.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧详情深链失效旅程明确提示并回真实旅程列表', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    final router = _router(db, tripId: 'missing');
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    await tester.tap(find.text('返回旅程列表'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/journey-list');
  });

  testWidgets('创建旅程后进入显式 ID，采集实现存在也不自动启动', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final db = await _database();
    addTearDown(db.close);
    var starts = 0;
    _bridge((call) async {
      if (call.method == 'start') starts++;
      return null;
    });
    final trips = TripRepository(db.connection);
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: trips,
        eventRepository: PlaceEventRepository(db.connection),
        localRecordRepository: LocalRecordRepository(db.connection),
        trackingRepository: TrackingRepository(db.connection, db.path),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始旅程'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '测试数据 · 创建入口');
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<JourneyDetailPage>(find.byType(JourneyDetailPage)).tripId,
      (await trips.getCurrent())!.id,
    );
    expect(find.text('位置未开始记录'), findsOneWidget);
    expect(starts, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('未确认自动事件保留真实来源，不能通过修正入口编辑', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    await _seedEvents(db, 'a', 1);
    await db.connection.update('place_event', {
      'source': 'AUTO',
      'confirmation': 'SUGGESTED',
    });
    await tester.pumpWidget(_detail(db));
    await tester.pumpAndSettle();
    expect(find.text('修正'), findsNothing);
    await tester.ensureVisible(
      find.byKey(ValueKey('record-event-${_id('a', 0)}')),
    );
    await tester.pumpAndSettle();
    expect(find.text('自动记录'), findsOneWidget);
    expect(find.text('待确认'), findsOneWidget);
    expect(find.text('离开时间未填写'), findsOneWidget);
  });

  testWidgets('地点概览加载显示未知，销毁后的失败结果不泄漏', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a');
    final events = _ControlledOverview(db.connection)..delayedTrip = 'a';
    await tester.pumpWidget(_detail(db, events: events));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.descendant(
        of: find.byKey(const Key('event-statistic')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    events.release.completeError(StateError('测试数据 · 迟到的读取失败'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('子页返回时已删除旅程撤下操作栏并安全返回列表', (tester) async {
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a', status: 'ENDED');
    await _seedEvents(db, 'a', 1);
    final router = _router(db);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(ValueKey('record-event-${_id('a', 0)}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('record-event-${_id('a', 0)}')));
    await tester.pumpAndSettle();
    await db.connection.update(
      'trip',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['a'],
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('这段旅程已不存在或已删除'), findsOneWidget);
    expect(find.text('手动补记'), findsNothing);
    await tester.tap(find.text('返回旅程列表'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/journey-list');
  });

  testWidgets('继续旅程已提交但原生启动失败时显示进行中与中断', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final db = await _database();
    addTearDown(db.close);
    await _seedTrip(db, 'a', status: 'PAUSED');
    await _session(db, 'PAUSED');
    _bridge((call) async {
      if (call.method == 'start') {
        throw PlatformException(code: 'resume_failed');
      }
      return null;
    });
    await tester.pumpWidget(_detail(db, tracking: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续旅程'));
    await tester.pumpAndSettle();
    expect(find.text('进行中'), findsOneWidget);
    expect(find.text('记录中断，请在前台确认继续'), findsOneWidget);
    expect(find.textContaining('旅程已继续，轨迹服务处理失败：resume_failed'), findsOneWidget);
    expect(find.text('确认继续记录'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<AppDatabase> _database() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);
Future<void> _seedTrip(
  AppDatabase db,
  String id, {
  String status = 'ACTIVE',
  bool long = false,
}) async {
  await db.connection.insert('trip', {
    'id': id,
    'title': long ? '测试数据 · 沿着河岸走到远处的街巷再看看山与湖的超长中文旅程名称' : '测试数据 · $id',
    'status': status,
    'time_zone': 'Asia/Shanghai',
    'started_at': _now.subtract(const Duration(days: 4)).millisecondsSinceEpoch,
    'ended_at': status == 'ENDED' ? _now.millisecondsSinceEpoch : null,
    'updated_at': _now.millisecondsSinceEpoch,
  });
}

String _id(String trip, int i) =>
    '${trip}0000000-0000-4000-8000-${i.toString().padLeft(12, '0')}';
Future<void> _seedEvents(
  AppDatabase db,
  String trip,
  int count, {
  bool long = false,
}) async {
  final batch = db.connection.batch();
  for (var i = 0; i < count; i++) {
    batch.insert('place_event', {
      'id': _id(trip, i),
      'trip_id': trip,
      'place_name': long
          ? '测试数据 · 山间湖边步行道尽头的旧街巷附近超长中文地点名称第$i站'
          : '测试数据 · 地点 $i',
      'category': 'OTHER',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': _now
          .subtract(Duration(hours: count - i + 24))
          .millisecondsSinceEpoch,
      'updated_at': _now.millisecondsSinceEpoch,
      'memo': List.filled(5000, '字').join(),
    });
  }
  await batch.commit(noResult: true);
}

Future<void> _session(AppDatabase db, String state) async {
  await db.connection.insert('tracking_session', {
    'trip_id': 'a',
    'enabled': 1,
    'state': state,
    'updated_at': _now.millisecondsSinceEpoch,
  });
}

void _bridge(Future<Object?> Function(MethodCall) handler) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, handler);
Widget _detail(
  AppDatabase db, {
  String tripId = 'a',
  PlaceEventRepository? events,
  bool tracking = false,
  TrackingRepository? trackingRepository,
  double scale = 1,
}) => MaterialApp(
  theme: AppTheme.light,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: JourneyDetailPage(
    repository: TripRepository(db.connection),
    eventRepository: events ?? PlaceEventRepository(db.connection),
    trackingRepository:
        trackingRepository ??
        (tracking ? TrackingRepository(db.connection, db.path) : null),
    tripId: tripId,
  ),
);
GoRouter _router(
  AppDatabase db, {
  String tripId = 'a',
  PlaceEventRepository? events,
  bool tracking = false,
}) {
  final trips = TripRepository(db.connection);
  final eventRepository = events ?? PlaceEventRepository(db.connection);
  final trackingRepository = tracking
      ? TrackingRepository(db.connection, db.path)
      : null;
  return GoRouter(
    initialLocation: '/journeys/$tripId',
    routes: [
      GoRoute(
        path: '/journeys/:id',
        builder: (_, state) => JourneyDetailPage(
          repository: trips,
          eventRepository: eventRepository,
          tripId: state.pathParameters['id']!,
          trackingRepository: trackingRepository,
        ),
      ),
      GoRoute(
        path: '/journeys/:id/events/:eventId',
        builder: (_, state) => Scaffold(
          body: Text(
            '测试数据 · 子页 ${state.pathParameters['id']} / ${state.pathParameters['eventId']}',
          ),
        ),
      ),
      GoRoute(
        path: '/journey-list',
        builder: (_, _) => const Scaffold(body: Text('测试数据 · 列表')),
      ),
    ],
  );
}

class _ControlledOverview extends PlaceEventRepository {
  _ControlledOverview(super.database);
  bool fail = false;
  int reads = 0;
  String? delayedTrip;
  final release = Completer<({int total, List<PlaceEvent> recent})>();
  @override
  Future<({int total, List<PlaceEvent> recent})> overview(
    String tripId, {
    int limit = 5,
  }) async {
    reads++;
    if (fail) throw const PlaceEventStorageException();
    if (delayedTrip == tripId) return release.future;
    return super.overview(tripId, limit: limit);
  }
}

class _FailingSummary extends TrackingRepository {
  _FailingSummary(super.database, super.path);
  bool _failed = false;
  @override
  Future<TrackingSummary> summary(String tripId) {
    if (!_failed) {
      _failed = true;
      throw StateError('测试摘要故障');
    }
    return super.summary(tripId);
  }
}
