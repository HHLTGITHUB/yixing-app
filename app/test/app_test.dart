import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('创建、返回刷新、暂停继续、结束确认和历史摘要形成闭环', (tester) async {
    // 真正的 SQLite 内存库用于页面交互，不生成模拟旅程服务
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    await tester.pumpWidget(_testApp(database, repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('还没有已结束的旅程'), findsOneWidget);
    await tester.tap(find.text('开始旅程'));
    await tester.pumpAndSettle();
    expect(find.text('当前仅保存旅程信息，尚未记录位置'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '  测试旅程  ');
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();
    expect(find.text('当前旅程'), findsOneWidget);
    expect(find.text('测试旅程'), findsOneWidget);
    expect(find.text('进行中'), findsOneWidget);

    await tester.tap(find.text('暂停旅程'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停'), findsOneWidget);
    expect(find.text('继续旅程'), findsOneWidget);

    await tester.tap(find.text('继续旅程'));
    await tester.pumpAndSettle();
    expect(find.text('进行中'), findsOneWidget);

    await tester.tap(find.text('结束旅程'));
    await tester.pumpAndSettle();
    expect(find.text('结束这段旅程？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await repository.getCurrent())?.status, TripStatus.active);

    await tester.tap(find.text('结束旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认结束'));
    await tester.pumpAndSettle();
    expect(find.text('旅程摘要'), findsOneWidget);
    expect(find.text('结束时间'), findsOneWidget);
    expect(await repository.getCurrent(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('开始旅程'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '测试旅程'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(ListTile, '测试旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '测试旅程'));
    await tester.pumpAndSettle();
    expect(find.text('旅程摘要'), findsOneWidget);
    expect(find.text('已结束'), findsOneWidget);
    expect(find.text('暂停旅程'), findsNothing);
    expect(find.text('继续旅程'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空名称提示校验错误且不离开创建页', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await tester.pumpWidget(_testApp(database));
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();

    expect(find.text('请输入旅程名称'), findsWidgets);
    expect(find.text('这次，想去哪儿'), findsOneWidget);
    expect(await database.connection.query('trip'), isEmpty);
  });

  testWidgets('表情名称计数与输入框一致并可成功创建', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    await tester.pumpWidget(_testApp(database));
    await tester.pumpAndSettle();

    await tester.tap(find.text('开始旅程'));
    await tester.pumpAndSettle();
    final title = List.filled(61, '🧳').join();
    await tester.enterText(find.byType(TextField), title);
    await tester.pump();
    expect(find.text('61/120'), findsOneWidget);
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();

    expect(find.text('当前旅程'), findsOneWidget);
    expect(find.text(title), findsOneWidget);
  });

  testWidgets('写入失败保留名称并显示错误', (tester) async {
    final database = await _openWidgetDatabase();
    await tester.pumpWidget(_testApp(database));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始旅程'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '不能丢失的输入');

    await database.close();
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();

    expect(find.text('本机记录保存失败，请稍后重试'), findsWidgets);
    expect(find.text('不能丢失的输入'), findsOneWidget);
    expect(find.text('当前旅程'), findsNothing);
  });

  testWidgets('首页读取失败显示重试入口', (tester) async {
    final database = await _openWidgetDatabase();
    final repository = TripRepository(database.connection);
    await database.close();

    await tester.pumpWidget(_testApp(database, repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.text('重新读取'), findsOneWidget);
    expect(find.text('还没有已结束的旅程'), findsNothing);
  });

  testWidgets('旧库多段未结束旅程会全部展示并可分别进入处理', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    // 测试数据模拟迁移后保留下来的历史冲突
    await database.connection.execute('DROP TRIGGER trip_single_open_insert');
    await database.connection.execute('DROP INDEX idx_trip_single_open');
    // 复用测试数据结构写入两段历史冲突旅程
    await database.connection.insert('trip', _testTrip('旧暂停旅程', 'PAUSED'));
    await database.connection.insert('trip', _testTrip('旧进行旅程', 'ACTIVE'));

    await tester.pumpWidget(_testApp(database));
    await tester.pumpAndSettle();

    expect(find.text('检测到多段未结束旅程，请逐一确认并结束多余旅程'), findsOneWidget);
    expect(find.text('旧暂停旅程'), findsOneWidget);
    expect(find.text('旧进行旅程'), findsOneWidget);
    expect(find.text('开始旅程'), findsNothing);
    await tester.tap(find.text('旧暂停旅程'));
    await tester.pumpAndSettle();
    expect(find.text('继续旅程'), findsOneWidget);
  });

  testWidgets('旧版已结束旅程缺少结束时间时明确显示未知', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    // 测试数据保留旧版已经结束但没有可靠结束时间的语义
    await database.connection.insert('trip', _testTrip('旧版摘要', 'ENDED'));

    await tester.pumpWidget(_testApp(database));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('旧版摘要'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('旧版摘要'));
    await tester.pumpAndSettle();

    expect(find.text('结束时间'), findsOneWidget);
    expect(find.text('未知'), findsOneWidget);
  });

  testWidgets('设备时间回拨时页面提示错误并保持原状态', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    var now = DateTime.utc(2026, 9, 21, 10);
    final repository = TripRepository(database.connection, clock: () => now);
    await repository.create('回拨提示测试');
    await tester.pumpWidget(_testApp(database, repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('进入旅程'));
    await tester.pumpAndSettle();
    now = DateTime.utc(2026, 9, 21, 9);
    await tester.tap(find.text('暂停旅程'));
    await tester.pumpAndSettle();

    expect(find.text('设备时间早于旅程已有记录，请校正系统时间后重试'), findsOneWidget);
    expect(find.text('进行中'), findsOneWidget);
    expect((await repository.getCurrent())?.status, TripStatus.active);
  });

  testWidgets('首页地图入口返回后原旅程状态保持不变', (tester) async {
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    await repository.create('地图入口测试旅程');
    await tester.pumpWidget(_testApp(database, repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('打开地图'));
    await tester.pumpAndSettle();
    expect(find.text('地图'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('地图入口测试旅程'), findsOneWidget);
    expect((await repository.getCurrent())?.status, TripStatus.active);
  });
}

Future<AppDatabase> _openWidgetDatabase() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);

YixingApp _testApp(AppDatabase database, {TripRepository? repository}) =>
    YixingApp(
      hasSeenOnboarding: true,
      repository: repository ?? TripRepository(database.connection),
      eventRepository: PlaceEventRepository(database.connection),
      localRecordRepository: LocalRecordRepository(database.connection),
    );

Map<String, Object?> _testTrip(String title, String status) => {
  'id': title,
  'title': title,
  'status': status,
  'time_zone': 'Asia/Shanghai',
  'started_at': 1000,
  'updated_at': 1000,
};
