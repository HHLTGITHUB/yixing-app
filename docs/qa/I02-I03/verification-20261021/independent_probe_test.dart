// 本批独立边界探针：合成位置、内存 SQLite 和模拟通道，不代表 Android 实测
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/map/data/map_gateway.dart';
import 'package:yixing_app/features/map/presentation/map_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

class ProbeGateway implements MapGateway {
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  final sessions = <int>[];
  int stops = 0, permissionCalls = 0, settingsCalls = 0;
  final current = <String, dynamic>{
    'keyAvailable': true,
    'consent': 'agreed',
    'permission': 'precise',
    'permissionRequested': true,
    'canRequest': false,
    'serviceEnabled': true,
    'networkAvailable': true,
  };

  @override
  Stream<Map<String, dynamic>> get events => controller.stream;
  @override
  Future<Map<String, dynamic>> state() async => Map.of(current);
  @override
  Future<Map<String, dynamic>> start(int session) async {
    sessions.add(session);
    return Map.of(current);
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<Map<String, dynamic>> consent(bool agreed) async {
    current['consent'] = agreed ? 'agreed' : 'declined';
    return Map.of(current);
  }

  @override
  Future<Map<String, dynamic>> requestPermission() async {
    permissionCalls++;
    return Map.of(current);
  }

  @override
  Future<void> openSettings() async {
    settingsCalls++;
  }

  @override
  Future<void> openLocationSettings() async {}
  @override
  Future<void> openPrivacy() async {}
  @override
  Future<bool> recenter() async => true;
  @override
  void dispose() {
    controller.close();
  }

  // 明确使用固定的合成坐标和旧时间，验证回调身份与时间保真
  void position(int session) => controller.add({
    'type': 'location',
    'session': session,
    'latitude': 30.0,
    'longitude': 120.0,
    'accuracy': 5.0,
    'recordedAt': DateTime(2024, 3, 2, 10, 20).millisecondsSinceEpoch,
    'coordinateSystem': 'GCJ02',
    'source': 1,
    'cached': true,
  });
  void error(int session) => controller.add({
    'type': 'locationError',
    'session': session,
    'code': 'probe_error',
    'message': '合成失败',
  });
  void mapEvent(String type, int generation) => controller.add({
    'type': type,
    'generation': generation,
    'code': 'probe_map_error',
  });
}

class ProbeSurface extends StatefulWidget {
  const ProbeSurface({required this.onCreated, super.key});
  final VoidCallback onCreated;
  @override
  State<ProbeSurface> createState() => _ProbeSurfaceState();
}

class _ProbeSurfaceState extends State<ProbeSurface> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCreated();
    });
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.grey);
}

// 只替换地图表面和通道，所有计时、会话、生命周期均走生产 MapPage
Future<ProbeGateway> openProbe(WidgetTester tester) async {
  final gateway = ProbeGateway();
  addTearDown(gateway.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MapPage(
        gateway: gateway,
        mapBuilder: (_, generation, onCreated) =>
            ProbeSurface(key: ValueKey(generation), onCreated: onCreated),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return gateway;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  testWidgets('P2-1：新轮超时后旧成功和旧失败均无效，下一次明确重试可恢复', (tester) async {
    final gateway = await openProbe(tester);
    gateway.mapEvent('mapReady', 0);
    gateway.position(gateway.sessions.single);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试定位'));
    await tester.pumpAndSettle();
    final timedOutSession = gateway.sessions.last;
    final stopped = gateway.stops;
    await tester.pump(const Duration(seconds: 19));
    expect(find.text('定位超时，请重试'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('定位超时，请重试'), findsOneWidget);
    expect(gateway.stops, stopped + 1);
    gateway.position(timedOutSession);
    gateway.error(timedOutSession);
    await tester.pump();
    expect(find.text('定位超时，请重试'), findsOneWidget);
    expect(find.textContaining('上次位置'), findsOneWidget);
    expect(find.textContaining('2024-03-02 10:20'), findsOneWidget);
    await tester.tap(find.text('重试定位'));
    await tester.pumpAndSettle();
    gateway.position(gateway.sessions.last);
    await tester.pump();
    // 异步流先交付事件，再用零时长帧呈现 setState，不增加固定等待
    await tester.pump();
    expect(find.textContaining('当前位置 精确授权'), findsOneWidget);
    expect(find.text('定位超时，请重试'), findsNothing);
  });

  testWidgets('P2-1：本轮失败回调结束等待，后续成功仍可更新', (tester) async {
    final gateway = await openProbe(tester);
    gateway.mapEvent('mapReady', 0);
    gateway.error(gateway.sessions.single);
    await tester.pump();
    final stopped = gateway.stops;
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('定位失败（probe_error）'), findsOneWidget);
    expect(find.text('定位超时，请重试'), findsNothing);
    expect(gateway.stops, stopped);
    gateway.position(gateway.sessions.single);
    await tester.pump();
    expect(find.textContaining('定位失败（probe_error）'), findsNothing);
    expect(find.textContaining('当前位置 精确授权'), findsOneWidget);
  });

  testWidgets('P2-2：后台当前地图失败可见，重建后的旧就绪不能解除新实例超时', (tester) async {
    final gateway = await openProbe(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gateway.mapEvent('mapError', 0);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('地图初始化失败：probe_map_error'), findsOneWidget);
    final starts = gateway.sessions.length;
    await tester.tap(find.text('重试地图'));
    await tester.pumpAndSettle();
    expect(gateway.sessions.length, starts);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gateway.mapEvent('mapReady', 0);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('地图组件加载中'), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsOneWidget);
    gateway.mapEvent('mapReady', 1);
    await tester.pump();
    expect(find.textContaining('地图加载超时'), findsNothing);
  });

  testWidgets('P2-2：后台超过期限不计时，当前就绪与旧失败在后台交错后保持就绪', (tester) async {
    final gateway = await openProbe(tester);
    gateway.mapEvent('mapError', 0);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试地图'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 40));
    gateway.mapEvent('mapReady', 1);
    gateway.mapEvent('mapError', 0);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsNothing);
    expect(find.text('地图组件加载中'), findsNothing);
    expect(find.textContaining('地图初始化失败'), findsNothing);
  });

  testWidgets('设置返回重新读取大致授权和权限撤销，不重复自动申请', (tester) async {
    final gateway = await openProbe(tester);
    gateway.position(gateway.sessions.single);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    gateway.current['permission'] = 'approximate';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    gateway.position(gateway.sessions.last);
    await tester.pump();
    expect(find.textContaining('仅大致授权'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    gateway.current['permission'] = 'denied';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('尚无有效位置'), findsOneWidget);
    expect(find.text('打开应用设置'), findsOneWidget);
    expect(gateway.sessions, hasLength(2));
    expect(gateway.permissionCalls, 0);
    await tester.tap(find.text('打开应用设置'));
    await tester.pump();
    expect(gateway.settingsCalls, 1);
  });

  testWidgets('撤回与销毁后迟到事件不重建地图或定位', (tester) async {
    final gateway = await openProbe(tester);
    final oldSession = gateway.sessions.single;
    await tester.tap(find.text('撤回高德服务同意'));
    await tester.pumpAndSettle();
    gateway.position(oldSession);
    gateway.mapEvent('mapReady', 0);
    await tester.pump();
    expect(find.textContaining('你已拒绝使用地图服务'), findsOneWidget);
    expect(find.byType(ProbeSurface), findsNothing);
    expect(gateway.sessions, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(gateway.controller.hasListener, isFalse);
    gateway.position(oldSession);
    gateway.error(oldSession);
    await tester.pump(const Duration(seconds: 30));
    expect(tester.takeException(), isNull);
  });

  for (final status in ['EMPTY', 'ACTIVE', 'PAUSED', 'ENDED']) {
    testWidgets('正式 /map 路由不写任何业务表或调用采集通道：$status', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final database = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final trips = TripRepository(database.connection);
      final trip = status == 'EMPTY'
          ? null
          : await trips.create('测试数据：独立地图 $status');
      final at = trip?.startedAt.millisecondsSinceEpoch ?? 1709374800000;
      if (trip != null) {
        await database.connection.update(
          'trip',
          {'status': status, if (status == 'ENDED') 'ended_at': at + 1000},
          where: 'id = ?',
          whereArgs: [trip.id],
        );
        await database.connection.insert('tracking_segment', {
          'id': 'probe-segment',
          'trip_id': trip.id,
          'started_at': at,
        });
        await database.connection.insert('tracking_session', {
          'trip_id': trip.id,
          'enabled': 1,
          'state': 'RECORDING',
          'current_segment_id': 'probe-segment',
          'updated_at': at,
        });
        await database.connection.insert('track_point', {
          'id': 'probe-point',
          'trip_id': trip.id,
          'segment_id': 'probe-segment',
          'recorded_at': at,
          'latitude': 30.0,
          'longitude': 120.0,
          'accuracy_meters': 5.0,
          'coordinate_system': 'GCJ02',
        });
      }
      final tables = await database.connection.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
      );
      Future<List<Object>> snapshot() async => [
        for (final table in tables)
          await database.connection.rawQuery(
            'SELECT * FROM "${table['name']}" ORDER BY rowid',
          ),
      ];
      final before = await snapshot();
      const mapChannel = MethodChannel('com.yixing.app/map');
      const trackingChannel = MethodChannel('com.yixing.app/tracking');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final gateway = ProbeGateway();
      final trackingCalls = <String>[];
      final mapCalls = <String>[];
      addTearDown(gateway.dispose);
      messenger.setMockMethodCallHandler(mapChannel, (call) async {
        mapCalls.add(call.method);
        if (call.method == 'start')
          gateway.sessions.add((call.arguments as Map)['session'] as int);
        if (call.method == 'consent')
          return gateway.consent((call.arguments as Map)['agreed'] == true);
        if (['state', 'start', 'requestPermission'].contains(call.method))
          return gateway.state();
        return null;
      });
      messenger.setMockMethodCallHandler(trackingChannel, (call) async {
        trackingCalls.add(call.method);
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') return 1;
        if (call.method == 'resize') {
          final args = call.arguments as Map;
          return {'width': args['width'], 'height': args['height']};
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(mapChannel, null);
        messenger.setMockMethodCallHandler(trackingChannel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });
      await tester.pumpWidget(
        YixingApp(
          hasSeenOnboarding: true,
          repository: trips,
          eventRepository: PlaceEventRepository(database.connection),
          localRecordRepository: LocalRecordRepository(database.connection),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byTooltip('打开地图'));
      context.push('/map');
      await tester.pumpAndSettle();
      expect(find.byType(MapPage), findsOneWidget);
      // 正式桥接接收合成位置，验证显示回调也不会产生业务写入
      Future<void> emit(Map<String, dynamic> event) async {
        final done = Completer<void>();
        messenger.handlePlatformMessage(
          mapChannel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('event', event),
          ),
          (_) => done.complete(),
        );
        await done.future;
        await tester.pumpAndSettle();
      }

      await emit({'type': 'mapReady', 'generation': 0});
      await emit({
        'type': 'location',
        'session': gateway.sessions.last,
        'latitude': 30.0,
        'longitude': 120.0,
        'accuracy': 5.0,
        'recordedAt': at,
        'coordinateSystem': 'GCJ02',
        'source': 1,
      });
      expect(find.textContaining('当前位置 精确授权'), findsOneWidget);
      await tester.tap(find.text('重试定位'));
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final routeContext = tester.element(find.byType(MapPage));
      routeContext.pop();
      await tester.pumpAndSettle();
      expect(mapCalls, containsAll(['state', 'start', 'stop']));
      expect(trackingCalls, isEmpty);
      expect(await snapshot(), before);
      expect(tester.takeException(), isNull);
      print('独立证据：$status 正式 /map 进入/返回，全部 ${tables.length} 张业务表逐行不变，采集通道调用=0');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      // Widget 测试在 tearDown 前校验全局变量，须在用例内恢复
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
