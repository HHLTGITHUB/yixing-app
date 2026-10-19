import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yixing_app/features/map/data/map_gateway.dart';
import 'package:yixing_app/features/map/presentation/map_page.dart';

class TestMapGateway implements MapGateway {
  final controller = StreamController<Map<String, dynamic>>.broadcast();
  final sessions = <int>[];
  int permissionRequests = 0;
  int stops = 0;
  int recenters = 0;
  Map<String, dynamic> current = {
    'keyAvailable': true,
    'consent': 'unknown',
    'permission': 'denied',
    'permissionRequested': false,
    'canRequest': true,
    'serviceEnabled': true,
  };
  String requestedPermission = 'precise';

  @override
  Stream<Map<String, dynamic>> get events => controller.stream;

  @override
  Future<Map<String, dynamic>> state() async => Map.of(current);

  @override
  Future<Map<String, dynamic>> consent(bool agreed) async {
    current['consent'] = agreed ? 'agreed' : 'declined';
    return Map.of(current);
  }

  @override
  Future<Map<String, dynamic>> requestPermission() async {
    permissionRequests++;
    current['permissionRequested'] = true;
    current['permission'] = requestedPermission;
    return Map.of(current);
  }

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
  Future<bool> recenter() async {
    recenters++;
    return true;
  }

  @override
  Future<void> openSettings() async {}

  @override
  Future<void> openLocationSettings() async {}

  @override
  Future<void> openPrivacy() async {}

  @override
  void dispose() {
    controller.close();
  }
}

class TestMapSurface extends StatefulWidget {
  const TestMapSurface({required this.onCreated, super.key});

  final VoidCallback onCreated;

  @override
  State<TestMapSurface> createState() => _TestMapSurfaceState();
}

class _TestMapSurfaceState extends State<TestMapSurface> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onCreated();
    });
  }

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(color: Colors.blueGrey);
}

Widget testPage(TestMapGateway gateway) => MaterialApp(
  home: MapPage(
    gateway: gateway,
    mapBuilder: (_, generation, onCreated) =>
        TestMapSurface(key: ValueKey(generation), onCreated: onCreated),
  ),
);

void main() {
  testWidgets('同意前不启动，拒绝、重新选择与撤回均保留独立状态', (tester) async {
    final gateway = TestMapGateway();
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(gateway.sessions, isEmpty);
    expect(gateway.permissionRequests, 0);

    await tester.tap(find.text('暂不使用'));
    await tester.pumpAndSettle();
    expect(find.textContaining('你已拒绝使用地图服务'), findsOneWidget);
    expect(gateway.sessions, isEmpty);

    await tester.tap(find.text('重新选择并同意'));
    await tester.pumpAndSettle();
    expect(gateway.permissionRequests, 1);
    expect(gateway.sessions, hasLength(1));
    await tester.tap(find.text('撤回高德服务同意'));
    await tester.pumpAndSettle();
    expect(gateway.current['consent'], 'declined');
    expect(gateway.stops, greaterThan(0));
  });

  testWidgets('仅大致位置诚实显示精度，缓存保留原始定位时间', (tester) async {
    final gateway = TestMapGateway()..requestedPermission = 'approximate';
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并打开地图'));
    await tester.pumpAndSettle();
    expect(find.textContaining('尚无有效位置'), findsOneWidget);
    expect(find.textContaining('系统仅授权大致位置'), findsOneWidget);
    final oldTime = DateTime(2024, 3, 2, 10, 20).millisecondsSinceEpoch;
    gateway.controller.add({
      'type': 'location',
      'session': gateway.sessions.last,
      'latitude': 31.2,
      'longitude': 121.5,
      'accuracy': 1200.0,
      'recordedAt': oldTime,
      'coordinateSystem': 'GCJ02',
      'source': 4,
      'cached': true,
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('缓存结果'), findsOneWidget);
    expect(find.textContaining('1200 米'), findsOneWidget);
    expect(find.textContaining('2024-03-02 10:20'), findsOneWidget);
  });

  testWidgets('拒绝权限可浏览底图，撤销权限和关闭系统定位停止定位', (tester) async {
    final gateway = TestMapGateway()..requestedPermission = 'denied';
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.text('同意并打开地图'));
    await tester.pumpAndSettle();
    expect(find.textContaining('仍可浏览底图'), findsOneWidget);
    expect(gateway.sessions, isEmpty);
    gateway.current['permission'] = 'precise';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(gateway.sessions, hasLength(1));
    gateway.current['permission'] = 'denied';
    gateway.current['serviceEnabled'] = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('系统定位服务已关闭'), findsOneWidget);
    expect(find.textContaining('仍可浏览底图'), findsOneWidget);
    expect(gateway.stops, greaterThan(0));
  });

  testWidgets('失败和重试可恢复，旧会话回调不能覆盖当前位置', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    final oldSession = gateway.sessions.last;
    gateway.controller.add({
      'type': 'locationError',
      'session': oldSession,
      'code': '12',
      'message': '定位超时',
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('定位失败（12）'), findsOneWidget);
    await tester.tap(find.text('重试定位'));
    await tester.pumpAndSettle();
    expect(gateway.sessions.last, isNot(oldSession));
    gateway.controller.add({
      'type': 'location',
      'session': oldSession,
      'latitude': 31.2,
      'longitude': 121.5,
      'accuracy': 10.0,
      'recordedAt': 123456,
      'coordinateSystem': 'GCJ02',
      'source': 1,
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('尚无有效位置'), findsOneWidget);
  });

  testWidgets('定位超时结束等待并保留重试入口，地图失败单独提示', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    gateway.controller.add({
      'type': 'mapError',
      'generation': 0,
      'code': 'tile_unavailable',
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('地图初始化失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('定位超时，请重试'), findsOneWidget);
    expect(find.text('重试定位'), findsOneWidget);
    expect(gateway.stops, greaterThan(0));
  });

  testWidgets('已有位置后重试无回调仍会超时并停止本轮定位', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    gateway.controller.add({
      'type': 'location',
      'session': gateway.sessions.last,
      'latitude': 31.2,
      'longitude': 121.5,
      'accuracy': 10.0,
      'recordedAt': DateTime(2024, 3, 2, 10, 20).millisecondsSinceEpoch,
      'coordinateSystem': 'GCJ02',
      'source': 1,
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试定位'));
    await tester.pumpAndSettle();
    final stopsAfterRetry = gateway.stops;
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('定位超时，请重试'), findsOneWidget);
    expect(find.textContaining('上次位置'), findsOneWidget);
    expect(gateway.stops, greaterThan(stopsAfterRetry));
  });

  testWidgets('已有位置后恢复前台无回调仍会超时', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    gateway.controller.add({
      'type': 'location',
      'session': gateway.sessions.last,
      'latitude': 31.2,
      'longitude': 121.5,
      'accuracy': 10.0,
      'recordedAt': DateTime(2024, 3, 2, 10, 20).millisecondsSinceEpoch,
      'coordinateSystem': 'GCJ02',
      'source': 1,
    });
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    final stopsAfterResume = gateway.stops;
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('定位超时，请重试'), findsOneWidget);
    expect(find.textContaining('上次位置'), findsOneWidget);
    expect(gateway.stops, greaterThan(stopsAfterResume));
  });

  testWidgets('地图后台加载完成后返回保持就绪', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(find.text('地图组件加载中'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gateway.controller.add({'type': 'mapReady', 'generation': 0});
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('地图组件加载中'), findsNothing);
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsNothing);
  });

  testWidgets('地图未加载完成时后台暂停计时，返回后恢复超时保护', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsOneWidget);
  });

  testWidgets('旧地图实例回调不能覆盖重试后的加载状态', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    gateway.current['networkAvailable'] = false;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试地图'));
    await tester.pumpAndSettle();
    gateway.controller.add({'type': 'mapReady', 'generation': 0});
    gateway.controller.add({
      'type': 'mapError',
      'generation': 0,
      'code': 'old_view',
    });
    await tester.pumpAndSettle();
    expect(find.text('地图组件加载中'), findsOneWidget);
    expect(find.textContaining('旧地图'), findsNothing);
    gateway.controller.add({'type': 'mapReady', 'generation': 1});
    await tester.pumpAndSettle();
    expect(find.text('地图组件加载中'), findsNothing);
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('地图加载超时'), findsNothing);
  });

  testWidgets('小屏离线和关闭系统定位时状态区可滚动', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permissionRequested'] = true;
    gateway.current['serviceEnabled'] = false;
    gateway.current['networkAvailable'] = false;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(find.textContaining('系统定位服务已关闭'), findsOneWidget);
    expect(find.textContaining('网络不可用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('离开停止，重新进入恢复，缺少 Key 与非 Android 明确降级', (tester) async {
    final gateway = TestMapGateway()..current['consent'] = 'agreed';
    gateway.current['permission'] = 'precise';
    gateway.current['permissionRequested'] = true;
    addTearDown(gateway.dispose);
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(gateway.sessions, hasLength(1));
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(gateway.stops, greaterThan(0));
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(gateway.sessions, hasLength(2));

    gateway.current['keyAvailable'] = false;
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpWidget(testPage(gateway));
    await tester.pumpAndSettle();
    expect(find.textContaining('高德配置不可用'), findsOneWidget);
    expect(gateway.sessions, hasLength(2));
    await tester.tap(find.text('撤回高德服务同意'));
    await tester.pumpAndSettle();
    expect(gateway.current['consent'], 'declined');

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(const MaterialApp(home: MapPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('仅支持 Android'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });
}
