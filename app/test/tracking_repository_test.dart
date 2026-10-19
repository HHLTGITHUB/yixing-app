import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  const channel = MethodChannel('com.yixing.app/tracking');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('手动及暂停旅程读取摘要时无需查询原生状态', () async {
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final trip = await TripRepository(database.connection).create('手动旅程');
    final tracking = TrackingRepository(database.connection, database.path);
    var nativeQueries = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      nativeQueries++;
      throw PlatformException(code: 'status_unavailable');
    });

    final manual = await tracking.summary(trip.id);
    expect(manual.count, 0);
    expect(manual.statusError, isNull);
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'PAUSED',
      'updated_at': 1,
    });
    final paused = await tracking.summary(trip.id);
    expect(paused.enabled, isTrue);
    expect(paused.state, 'PAUSED');
    expect(paused.statusError, isNull);
    expect(nativeQueries, 0);
  });

  testWidgets('原生状态暂不可读时页面保留摘要且允许重试', (tester) async {
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final trips = TripRepository(database.connection);
    final trip = await trips.create('状态重试旅程');
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'RECORDING',
      'updated_at': 1,
    });
    var fails = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'runningTripId') {
        if (fails) throw PlatformException(code: 'status_unavailable');
        return trip.id;
      }
      return null;
    });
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
    expect(find.text('采集状态无法确认，请稍后重试'), findsOneWidget);
    expect(find.text('状态查询失败：status_unavailable'), findsOneWidget);
    expect(find.text('已保存点数'), findsOneWidget);
    expect(find.text('确认继续记录'), findsNothing);
    fails = false;
    await tester.tap(find.text('重试读取采集状态'));
    await tester.pumpAndSettle();
    expect(find.text('正在记录'), findsOneWidget);
    expect(find.text('状态查询失败：status_unavailable'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    debugDefaultTargetPlatformOverride = null;
  });

  test('运行会话原生状态查询失败时保留已保存摘要并暴露错误', () async {
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final trip = await TripRepository(database.connection).create('采集旅程');
    await database.connection.insert('tracking_session', {
      'trip_id': trip.id,
      'enabled': 1,
      'state': 'RECORDING',
      'updated_at': 1,
    });
    await database.connection.insert('track_point', {
      'id': 'saved-point',
      'trip_id': trip.id,
      'recorded_at': 1000,
      'latitude': 30.0,
      'longitude': 120.0,
      'accuracy_meters': 5.0,
      'coordinate_system': 'GCJ02',
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'runningTripId');
      throw PlatformException(code: 'status_unavailable', message: '状态读取失败');
    });

    final summary = await TrackingRepository(
      database.connection,
      database.path,
    ).summary(trip.id);
    expect(summary.count, 1);
    expect(summary.firstAt, 1000);
    expect(summary.lastAt, 1000);
    expect(summary.enabled, isTrue);
    expect(summary.running, isFalse);
    expect(summary.statusError, '状态读取失败');
  });
}
