import 'dart:async';

import 'package:flutter/services.dart';

/// 地图页只依赖这层接口，Widget 测试用内存实现验证状态转换
abstract class MapGateway {
  Stream<Map<String, dynamic>> get events;
  Future<Map<String, dynamic>> state();
  Future<Map<String, dynamic>> consent(bool agreed);
  Future<Map<String, dynamic>> requestPermission();
  Future<Map<String, dynamic>> start(int session);
  Future<void> stop();
  Future<bool> recenter();
  Future<void> openSettings();
  Future<void> openLocationSettings();
  Future<void> openPrivacy();
  void dispose();
}

class NativeMapGateway implements MapGateway {
  NativeMapGateway() {
    // 桥接只收消息；高德 SDK 由页面同意后的原生入口创建
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'event' && !_events.isClosed) {
        _events.add(Map<String, dynamic>.from(call.arguments as Map));
      }
    });
  }

  static const _channel = MethodChannel('com.yixing.app/map');
  final _events = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get events => _events.stream;

  // 这些原生动作都返回权限状态，空结果统一处理
  Future<Map<String, dynamic>> _read(String method, [Object? arguments]) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      method,
      arguments,
    );
    return result ?? <String, dynamic>{};
  }

  @override
  // 页面进入或回前台时读取服务状态
  Future<Map<String, dynamic>> state() => _read('state');

  @override
  // 同意或撤回后读取本机保存的状态
  Future<Map<String, dynamic>> consent(bool agreed) =>
      _read('consent', {'agreed': agreed});

  @override
  // 权限弹窗结束后读取实际授权精度
  Future<Map<String, dynamic>> requestPermission() =>
      _read('requestPermission');

  @override
  // 原生定位启动后读取系统开关与权限
  Future<Map<String, dynamic>> start(int session) =>
      _read('start', {'session': session});

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');

  @override
  Future<bool> recenter() async =>
      await _channel.invokeMethod<bool>('recenter') ?? false;

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');

  @override
  Future<void> openLocationSettings() =>
      _channel.invokeMethod<void>('openLocationSettings');

  @override
  Future<void> openPrivacy() => _channel.invokeMethod<void>('openPrivacy');

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    _events.close();
  }
}
