import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('创建、返回刷新、暂停继续、结束确认和历史摘要形成闭环', (tester) async {
    // 真正的 SQLite 内存库用于页面交互，不生成模拟旅程服务
    final database = await _openWidgetDatabase();
    addTearDown(database.close);
    final repository = TripRepository(database.connection);
    await tester.pumpWidget(YixingApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('还没有已结束的旅程'), findsOneWidget);
    await tester.tap(find.text('创建一段旅程'));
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
    expect(find.text('创建一段旅程'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '测试旅程'), findsOneWidget);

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
    await tester.pumpWidget(
      YixingApp(repository: TripRepository(database.connection)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('创建一段旅程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建旅程'));
    await tester.pumpAndSettle();

    expect(find.text('请输入旅程名称'), findsWidgets);
    expect(find.text('这次，想去哪儿'), findsOneWidget);
    expect(await database.connection.query('trip'), isEmpty);
  });

  testWidgets('写入失败保留名称并显示错误', (tester) async {
    final database = await _openWidgetDatabase();
    await tester.pumpWidget(
      YixingApp(repository: TripRepository(database.connection)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建一段旅程'));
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

    await tester.pumpWidget(YixingApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.text('重新读取'), findsOneWidget);
    expect(find.text('还没有已结束的旅程'), findsNothing);
  });
}

Future<AppDatabase> _openWidgetDatabase() => AppDatabase.open(
  factory: databaseFactoryFfiNoIsolate,
  path: inMemoryDatabasePath,
);
