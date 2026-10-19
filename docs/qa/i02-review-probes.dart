import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

// 独立审查回归探针，断言应有行为；当前实现预期失败，修复后应通过
// 仅使用测试内存库和模拟 MethodChannel，不访问手机或真实轨迹
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  const channel = MethodChannel('com.yixing.app/tracking');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => messenger.setMockMethodCallHandler(channel, (_) async => null));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<(AppDatabase, TripRepository, Trip)> openFixture(
    WidgetTester tester,
  ) async {
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final trips = TripRepository(database.connection);
    final trip = await trips.create('I02 审查测试旅程');
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyDetailPage(
          repository: trips,
          tripId: trip.id,
          trackingRepository: TrackingRepository(
            database.connection,
            database.path,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (database, trips, trip);
  }

  // 隔离按钮异步错误，避免一个未捕获异常遮住数据库与页面证据
  void invokePause(WidgetTester tester, List<Object> errors) {
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '暂停旅程'),
    );
    runZonedGuarded(button.onPressed!, (error, stack) => errors.add(error));
  }

  testWidgets('轨迹摘要启用后定时刷新不能抛出 FlutterError', (tester) async {
    await openFixture(tester);
    try {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('启动命令成功后不得把摘要刷新错误显示成轨迹未开始', (tester) async {
    var starts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') starts++;
      return null;
    });
    await openFixture(tester);
    final errors = <Object>[];
    try {
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '开始记录轨迹'),
      );
      runZonedGuarded(button.onPressed!, (error, stack) => errors.add(error));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始记录'));
      await tester.pumpAndSettle();
      expect(starts, 1);
      debugPrint(
        '审查证据：start 命令成功，误报未开始=${find.textContaining('轨迹未开始').evaluate().isNotEmpty}，异常=${errors.map((e) => e.runtimeType).toList()}',
      );
      expect(find.textContaining('轨迹未开始'), findsNothing);
      expect(errors, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
  testWidgets('摘要桥接失败不能阻止纯手动旅程暂停', (tester) async {
    final (_, trips, trip) = await openFixture(tester);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId')
        throw PlatformException(code: 'review_status_failure');
      return null;
    });
    final errors = <Object>[];
    try {
      invokePause(tester, errors);
      await tester.pumpAndSettle();
      final actual = (await trips.getById(trip.id)).status;
      debugPrint(
        '审查证据：summary 失败后的状态=$actual，异常=${errors.map((e) => e.runtimeType).toList()}',
      );
      expect(actual, TripStatus.paused);
      expect(errors, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('停止桥接失败后页面仍须同步已提交的暂停状态', (tester) async {
    final (_, trips, trip) = await openFixture(tester);
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'stop')
        throw PlatformException(code: 'review_stop_failure');
      return null;
    });
    final errors = <Object>[];
    try {
      invokePause(tester, errors);
      await tester.pumpAndSettle();
      expect((await trips.getById(trip.id)).status, TripStatus.paused);
      debugPrint(
        '审查证据：数据库=PAUSED，页面仍进行中=${find.text('进行中').evaluate().isNotEmpty}，异常=${errors.map((e) => e.runtimeType).toList()}',
      );
      expect(find.text('继续旅程'), findsOneWidget);
      expect(errors, isEmpty);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('不支持采集的 iOS 不应展示可用的开始记录按钮', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await openFixture(tester);
      expect(find.text('开始记录轨迹'), findsNothing);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
