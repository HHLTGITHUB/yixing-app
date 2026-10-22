// 主 Agent 独立复审探针，仅使用合成坐标和模拟网关
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yixing_app/features/map/data/map_gateway.dart';
import 'package:yixing_app/features/map/presentation/map_page.dart';

class ReviewGateway implements MapGateway {
  // 同步流覆盖启动方法尚未返回时已收到结果的边界
  final controller = StreamController<Map<String, dynamic>>.broadcast(
    sync: true,
  );
  final sessions = <int>[];
  int stops = 0;
  int reads = 0;
  int permissionRequests = 0;
  bool emitOnStart = false;
  Completer<Map<String, dynamic>>? pendingRead;
  final current = <String, dynamic>{
    'consent': 'agreed',
    'keyAvailable': true,
    'permission': 'precise',
    'permissionRequested': true,
    'canRequest': false,
    'serviceEnabled': true,
    'networkAvailable': true,
  };

  @override
  Stream<Map<String, dynamic>> get events => controller.stream;
  @override
  Future<Map<String, dynamic>> state() async {
    reads++;
    final pending = pendingRead;
    pendingRead = null;
    return pending == null ? Map.of(current) : pending.future;
  }

  @override
  Future<Map<String, dynamic>> start(int session) async {
    sessions.add(session);
    if (emitOnStart) position(session);
    return Map.of(current);
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<Map<String, dynamic>> consent(bool agreed) async {
    current['consent'] = agreed ? 'agreed' : 'declined';
    return Map.of(current);
  }

  @override
  Future<Map<String, dynamic>> requestPermission() async {
    permissionRequests++;
    return Map.of(current);
  }

  @override
  Future<bool> recenter() async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
  @override
  Future<void> openPrivacy() async {}
  @override
  void dispose() => controller.close();

  // 固定历史时间验证缓存时间不被恢复时刻改写
  void position(int session) => controller.add({
    'type': 'location',
    'session': session,
    'latitude': 30.0,
    'longitude': 120.0,
    'accuracy': 20.0,
    'recordedAt': DateTime(2024, 1, 2, 3, 4).millisecondsSinceEpoch,
    'coordinateSystem': 'GCJ02',
    'cached': true,
  });
}

class ReviewSurface extends StatefulWidget {
  const ReviewSurface({required this.created, super.key});
  final VoidCallback created;
  @override
  State<ReviewSurface> createState() => _ReviewSurfaceState();
}

class _ReviewSurfaceState extends State<ReviewSurface> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.created();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

// 保持生产计时和页面逻辑，仅替换外部平台能力
Future<void> openPage(WidgetTester tester, ReviewGateway gateway) async {
  addTearDown(gateway.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MapPage(
        gateway: gateway,
        mapBuilder: (_, generation, created) =>
            ReviewSurface(key: ValueKey(generation), created: created),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('启动返回前有效结果不会误超时，下一轮无结果仍须超时', (tester) async {
    final gateway = ReviewGateway()..emitOnStart = true;
    await openPage(tester, gateway);
    gateway.controller.add({'type': 'mapReady', 'generation': 0});
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('定位超时，请重试'), findsNothing);
    expect(find.textContaining('当前位置 精确授权'), findsOneWidget);
    expect(gateway.stops, 0);
    gateway.emitOnStart = false;
    await tester.tap(find.text('重试定位'));
    await tester.pumpAndSettle();
    final waitingSession = gateway.sessions.last;
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('定位超时，请重试'), findsOneWidget);
    expect(gateway.stops, 2);
    gateway.position(waitingSession);
    await tester.pump();
    expect(find.text('定位超时，请重试'), findsOneWidget);
    expect(find.textContaining('上次位置'), findsOneWidget);
    expect(find.textContaining('2024-01-02 03:04'), findsOneWidget);
  });

  testWidgets('状态查询跨后台返回丢弃旧授权，串行读取最新拒绝状态', (tester) async {
    final gateway = ReviewGateway();
    final pending = Completer<Map<String, dynamic>>();
    gateway.pendingRead = pending;
    final oldState = Map<String, dynamic>.of(gateway.current);
    await openPage(tester, gateway);
    expect(gateway.sessions, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gateway.current['permission'] = 'denied';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    pending.complete(oldState);
    await tester.pumpAndSettle();
    expect(gateway.reads, 2);
    expect(gateway.sessions, isEmpty);
    expect(gateway.permissionRequests, 0);
    expect(find.text('打开应用设置'), findsOneWidget);
    expect(find.textContaining('未获得前台定位权限'), findsOneWidget);
  });

  testWidgets('完整后台序列接收当前地图就绪，恢复定位仍有独立超时', (tester) async {
    final gateway = ReviewGateway();
    await openPage(tester, gateway);
    final originalSession = gateway.sessions.single;
    gateway.position(originalSession);
    await tester.pump();
    for (final lifecycle in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(lifecycle);
    }
    await tester.pump(const Duration(seconds: 60));
    gateway.controller.add({'type': 'mapReady', 'generation': 0});
    gateway.position(originalSession);
    for (final lifecycle in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(lifecycle);
    }
    await tester.pumpAndSettle();
    expect(gateway.sessions, hasLength(2));
    expect(gateway.sessions.last, isNot(originalSession));
    await tester.pump(const Duration(seconds: 21));
    expect(find.text('地图组件加载中'), findsNothing);
    expect(find.textContaining('地图加载超时'), findsNothing);
    expect(find.text('定位超时，请重试'), findsOneWidget);
    expect(find.textContaining('上次位置'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(gateway.controller.hasListener, isFalse);
    gateway.position(originalSession);
    await tester.pump(const Duration(seconds: 30));
    expect(tester.takeException(), isNull);
  });
}
