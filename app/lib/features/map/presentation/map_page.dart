import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/map_gateway.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key, this.gateway, this.mapBuilder});

  // 测试适配器不会创建原生 SDK，生产环境使用真正的 AndroidView
  final MapGateway? gateway;
  final Widget Function(BuildContext, int, VoidCallback)? mapBuilder;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> with WidgetsBindingObserver {
  late final MapGateway _gateway;
  late final StreamSubscription<Map<String, dynamic>> _events;
  Map<String, dynamic>? _state;
  // 最近一次有效位置，保留 SDK 原始定位时间
  Map<String, dynamic>? _position;
  // 每轮定位单独判断是否收到结果，旧位置只用于回看
  int _positionSession = -1;
  bool _locationHasResult = false;
  bool _locationRunning = false;
  Timer? _locationTimeout;
  Timer? _mapTimeout;
  String? _locationError;
  String? _mapError;
  // 当前地图实例的加载结果
  bool _mapReady = false;
  bool _working = false;
  bool _refreshQueued = false;
  // 页面和 APP 都在前台时才接收定位事件
  bool _visible = true;
  // 定位采集轮次，旧回调不能写入新轮次
  int _session = 0;
  // 地图实例编号，重建后忽略旧视图事件
  int _mapGeneration = 0;
  bool _mapViewCreated = false;

  bool get _supported =>
      widget.gateway != null ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _gateway = widget.gateway ?? NativeMapGateway();
    _events = _gateway.events.listen(_onEvent);
    if (_supported) _refresh(autoRequest: true);
  }

  Future<void> _refresh({bool autoRequest = false}) async {
    if (!_visible) return;
    if (_working) {
      _refreshQueued = true;
      return;
    }
    setState(() => _working = true);
    final refreshSession = _session;
    try {
      var next = await _gateway.state();
      if (!mounted || !_visible || refreshSession != _session) return;
      if (next['consent'] == 'agreed' && next['keyAvailable'] == true) {
        // 只有首次授权自动弹系统框；后续拒绝由用户手动重试
        if (autoRequest &&
            next['permission'] == 'denied' &&
            next['permissionRequested'] != true) {
          next = await _gateway.requestPermission();
        }
        if (!mounted || !_visible || refreshSession != _session) return;
        if (next['permission'] != 'denied' && next['serviceEnabled'] == true) {
          if (!_locationRunning) {
            // 新会话等待自己的回调，不能拿上次位置跳过超时
            _locationHasResult = false;
            _locationError = null;
            await _gateway.start(_session);
            if (!mounted || !_visible || refreshSession != _session) return;
            _locationRunning = true;
            _armLocationTimeout();
          }
        } else {
          _locationTimeout?.cancel();
          _locationRunning = false;
          _locationHasResult = false;
          _position = null;
          _positionSession = -1;
          await _gateway.stop();
          _locationError = null;
        }
      }
      if (!mounted || !_visible || refreshSession != _session) return;
      setState(() => _state = next);
    } catch (error) {
      _locationRunning = false;
      if (mounted) {
        setState(() => _locationError = '地图服务暂不可用：${_errorCode(error)}');
      }
    } finally {
      if (mounted) setState(() => _working = false);
      if (_refreshQueued && _visible && mounted) {
        _refreshQueued = false;
        scheduleMicrotask(_refresh);
      }
    }
  }

  String _errorCode(Object error) {
    if (error is PlatformException) return error.code;
    return error.runtimeType.toString();
  }

  void _armLocationTimeout() {
    _locationTimeout?.cancel();
    if (_locationHasResult) return;
    final activeSession = _session;
    _locationTimeout = Timer(const Duration(seconds: 20), () {
      if (mounted &&
          _visible &&
          activeSession == _session &&
          _locationRunning &&
          !_locationHasResult) {
        _locationRunning = false;
        _session++;
        setState(() => _locationError = '定位超时，请重试');
        unawaited(_gateway.stop().catchError((Object _) {}));
      }
    });
  }

  // 地图计时只覆盖当前视图在前台的加载过程
  void _armMapTimeout() {
    _mapTimeout?.cancel();
    final activeGeneration = _mapGeneration;
    _mapTimeout = Timer(const Duration(seconds: 20), () {
      if (mounted &&
          _visible &&
          activeGeneration == _mapGeneration &&
          !_mapReady) {
        setState(() => _mapError = '地图加载超时，请检查网络后重试');
      }
    });
  }

  void _onMapCreated(int generation) {
    if (generation != _mapGeneration) return;
    _mapViewCreated = true;
    // 原生视图创建后才开始等待本实例的地图回调
    if (_visible && !_mapReady && _mapError == null) _armMapTimeout();
  }

  void _onEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    // 地图加载可能在后台完成，按视图编号接收，不受定位的前台过滤影响
    if (event['type'] == 'mapReady' || event['type'] == 'mapError') {
      if (event['generation'] != _mapGeneration) return;
      _mapTimeout?.cancel();
      setState(() {
        _mapReady = event['type'] == 'mapReady';
        _mapError = _mapReady ? null : '地图初始化失败：${event['code']}';
      });
      return;
    }
    if (!_visible) return;
    switch (event['type']) {
      case 'location':
        if (event['session'] != _session) return;
        final latitude = event['latitude'];
        final longitude = event['longitude'];
        final time = event['recordedAt'];
        if (latitude is! num ||
            longitude is! num ||
            time is! int ||
            !latitude.isFinite ||
            !longitude.isFinite ||
            time <= 0) {
          return;
        }
        _locationTimeout?.cancel();
        _locationHasResult = true;
        setState(() {
          _position = event;
          _positionSession = _session;
          _locationError = null;
        });
      case 'locationError':
        if (event['session'] != _session) return;
        _locationTimeout?.cancel();
        _locationHasResult = true;
        setState(
          () => _locationError = '定位失败（${event['code']}）：${event['message']}',
        );
    }
  }

  Future<void> _choose(bool agreed) async {
    _locationTimeout?.cancel();
    _session++;
    try {
      if (!agreed) await _gateway.stop();
      final next = await _gateway.consent(agreed);
      if (!mounted) return;
      setState(() {
        _state = next;
        _position = null;
        _positionSession = -1;
        _locationHasResult = false;
        _locationRunning = false;
        _locationError = null;
        _mapTimeout?.cancel();
        _mapReady = false;
        _mapViewCreated = false;
        _mapGeneration++;
      });
      if (agreed) await _refresh(autoRequest: true);
    } catch (error) {
      if (mounted) {
        setState(() => _locationError = '服务设置失败：${_errorCode(error)}');
      }
    }
  }

  Future<void> _requestPermission() async {
    try {
      final next = await _gateway.requestPermission();
      if (!mounted) return;
      setState(() => _state = next);
      await _refresh();
    } catch (error) {
      if (mounted) {
        setState(() => _locationError = '权限请求失败：${_errorCode(error)}');
      }
    }
  }

  Future<void> _retry() async {
    _session++;
    _locationTimeout?.cancel();
    try {
      await _gateway.stop();
      if (!mounted) return;
      _locationRunning = false;
      _locationHasResult = false;
      setState(() => _locationError = null);
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _locationError = '重试失败：${_errorCode(error)}');
    }
  }

  void _retryMap() {
    _mapTimeout?.cancel();
    setState(() {
      _mapError = null;
      _mapReady = false;
      _mapViewCreated = false;
      _mapGeneration++;
    });
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_supported) return;
    if (state == AppLifecycleState.resumed) {
      _visible = true;
      // 地图仍未就绪时只恢复当前视图的加载计时
      if (_mapViewCreated && !_mapReady && _mapError == null) {
        _armMapTimeout();
      }
      _refresh();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _visible = false;
      _session++;
      _locationRunning = false;
      _locationHasResult = false;
      _locationTimeout?.cancel();
      _mapTimeout?.cancel();
      unawaited(_gateway.stop().catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _visible = false;
    _session++;
    _locationTimeout?.cancel();
    _mapTimeout?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _events.cancel();
    if (_supported) {
      // 销毁页面不能等待平台调用，原生回调同时由会话号拦截
      unawaited(_gateway.stop().catchError((Object _) {}));
    }
    if (widget.gateway == null) _gateway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_supported) {
      return Scaffold(
        appBar: AppBar(title: const Text('地图')),
        body: const Center(child: Text('地图目前仅支持 Android，iOS 接入将在后续完成')),
      );
    }
    final state = _state;
    final consent = state?['consent'];
    final keyAvailable = state?['keyAvailable'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('地图')),
      body: state == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_locationError ?? '正在读取地图服务设置'),
                  if (_locationError != null)
                    TextButton(onPressed: _refresh, child: const Text('重试')),
                ],
              ),
            )
          : !keyAvailable
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('高德配置不可用，请在本机配置 Android Key 后重新构建'),
                  if (consent == 'agreed')
                    TextButton(
                      onPressed: () => _choose(false),
                      child: const Text('撤回高德服务同意'),
                    ),
                ],
              ),
            )
          : consent != 'agreed'
          ? _consentBody(consent == 'declined')
          : _mapBody(state),
    );
  }

  Widget _consentBody(bool declined) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text('使用高德地图服务', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 20),
      const Text(
        '高德提供地图和定位服务，地图需要联网。取得系统前台定位权限后，仅在本页显示当前位置；离开本页即停止定位。当前不会保存轨迹或把位置写入旅程。',
      ),
      const SizedBox(height: 12),
      const Text(
        '高德 SDK 会处理经纬度、IP 地址、GNSS、网络和 Wi-Fi 状态及参数、基站和传感器信息、OAID、设备与应用信息，具体范围以高德开放平台隐私政策为准。',
      ),
      TextButton(
        onPressed: _gateway.openPrivacy,
        child: const Text('查看高德开放平台隐私政策'),
      ),
      const SizedBox(height: 12),
      if (declined) const Text('你已拒绝使用地图服务，手动旅程和地点仍可正常使用'),
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _working ? null : () => _choose(true),
        child: Text(declined ? '重新选择并同意' : '同意并打开地图'),
      ),
      if (!declined)
        TextButton(
          onPressed: _working ? null : () => _choose(false),
          child: const Text('暂不使用'),
        ),
    ],
  );

  Widget _mapBody(Map<String, dynamic> state) {
    final permission = state['permission'];
    final serviceEnabled = state['serviceEnabled'] == true;
    final position = _position;
    final recordedAt = position?['recordedAt'];
    final isCached = position?['cached'] == true;
    final isCurrent = _positionSession == _session && _locationError == null;
    // AndroidView 回调必须绑定创建时的编号，避免旧视图冒充新视图
    final viewGeneration = _mapGeneration;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child:
                    widget.mapBuilder?.call(
                      context,
                      viewGeneration,
                      () => _onMapCreated(viewGeneration),
                    ) ??
                    AndroidView(
                      key: ValueKey(viewGeneration),
                      viewType: 'com.yixing.app/map-view',
                      creationParams: {'generation': viewGeneration},
                      creationParamsCodec: const StandardMessageCodec(),
                      onPlatformViewCreated: (_) =>
                          _onMapCreated(viewGeneration),
                    ),
              ),
              if (_mapError != null)
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(child: Text(_mapError!)),
                          TextButton(
                            onPressed: _retryMap,
                            child: const Text('重试地图'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!_mapReady && _mapError == null)
                const Positioned(
                  top: 12,
                  left: 12,
                  child: Chip(label: Text('地图组件加载中')),
                ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.45,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (position == null)
                    const Text('尚无有效位置；地图当前为默认全国视角')
                  else ...[
                    Text(
                      '${isCurrent ? '当前位置' : '上次位置'} ${permission == 'precise' ? '精确授权' : '仅大致授权'}${isCached ? ' · 缓存结果' : ''}',
                    ),
                    Text(
                      '精度约 ${(position['accuracy'] as num?)?.toStringAsFixed(0) ?? '未知'} 米 · ${position['coordinateSystem']}',
                    ),
                    Text(
                      '定位时间 ${recordedAt is int ? DateTime.fromMillisecondsSinceEpoch(recordedAt).toLocal().toString().substring(0, 19) : '未知'}',
                    ),
                  ],
                  if (permission == 'denied') const Text('未获得前台定位权限，仍可浏览底图'),
                  if (permission == 'approximate')
                    const Text('系统仅授权大致位置，可在应用设置中调整精度'),
                  if (!serviceEnabled) const Text('系统定位服务已关闭'),
                  if (state['networkAvailable'] == false)
                    const Text('网络不可用，底图可能无法加载；联网后可重试地图'),
                  if (_locationError != null) Text(_locationError!),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (permission == 'denied')
                        OutlinedButton(
                          onPressed: state['canRequest'] == true
                              ? _requestPermission
                              : _gateway.openSettings,
                          child: Text(
                            state['canRequest'] == true ? '申请定位权限' : '打开应用设置',
                          ),
                        ),
                      if (permission == 'approximate')
                        OutlinedButton(
                          onPressed: _gateway.openSettings,
                          child: const Text('调整定位精度'),
                        ),
                      if (!serviceEnabled)
                        OutlinedButton(
                          onPressed: _gateway.openLocationSettings,
                          child: const Text('打开系统定位设置'),
                        ),
                      if (state['networkAvailable'] == false)
                        OutlinedButton(
                          onPressed: _retryMap,
                          child: const Text('重试地图'),
                        ),
                      if (permission != 'denied' && serviceEnabled)
                        OutlinedButton(
                          onPressed: _retry,
                          child: const Text('重试定位'),
                        ),
                      OutlinedButton(
                        onPressed: position == null
                            ? null
                            : () => _gateway.recenter(),
                        child: const Text('回到当前位置'),
                      ),
                      TextButton(
                        onPressed: () => _choose(false),
                        child: const Text('撤回高德服务同意'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
