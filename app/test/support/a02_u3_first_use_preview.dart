// 首次引导修复的正式路由截图入口，只使用隔离内存库
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // flutter-tester 使用本机中文字体，不复制字体文件或修改正式主题
  final font = FontLoader('Roboto');
  font.addFont(
    File('C:/Windows/Fonts/msyh.ttc').readAsBytes().then(ByteData.sublistView),
  );
  await font.load();
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  runApp(const _Preview());
}

class _Preview extends StatefulWidget {
  const _Preview();

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _captureKey = GlobalKey();
  AppDatabase? _database;
  int _revision = 0;
  double _width = 390;
  double _height = 844;
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      for (final narrow in [false, true]) {
        await _load(narrow);
        final suffix = narrow ? '360-1.3' : '390-1.0';
        await _capture('first-use-$suffix');
        await _scrollToBottom();
        await _capture('first-use-bottom-$suffix');
        _press('continue-authorization');
        await _frame();
        await _capture('continued-home-$suffix');

        await _load(narrow);
        _press('defer-authorization');
        await _frame();
        await _capture('skipped-home-$suffix');
        _router.go('/me');
        await _frame();
        await _capture('profile-after-skip-$suffix');
        unawaited(_router.push<void>('/authorization'));
        await _frame();
        await _capture('reopened-authorization-$suffix');
        await WidgetsBinding.instance.handlePopRoute();
        await _frame();
        await _capture('returned-profile-$suffix');
      }
      debugPrint('A02_U3_FIRST_USE_CAPTURE_COMPLETE');
      exit(0);
    } catch (error, stack) {
      debugPrint('A02_U3_FIRST_USE_CAPTURE_FAILED $error\n$stack');
      exit(1);
    }
  }

  // 查询正式 MaterialApp 的路由配置，不另建预览路由
  GoRouter get _router =>
      (_find((widget) => widget is MaterialApp).widget as MaterialApp)
              .routerConfig!
          as GoRouter;

  Element _find(bool Function(Widget) matches) {
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (matches(element.widget)) found = element;
      element.visitChildren(visit);
    }

    _captureKey.currentContext!.visitChildElements(visit);
    if (found == null) throw StateError('未找到预览目标');
    return found!;
  }

  // 按正式按钮执行操作，截图依赖真实导航和渲染结果
  void _press(String key) {
    final button =
        _find(
              (widget) =>
                  widget is ButtonStyleButton && widget.key == ValueKey(key),
            ).widget
            as ButtonStyleButton;
    button.onPressed!();
  }

  Future<void> _scrollToBottom() async {
    final element = _find((widget) => widget is Scrollable) as StatefulElement;
    final state = element.state as ScrollableState;
    state.position.jumpTo(state.position.maxScrollExtent);
    await _frame();
  }

  Future<void> _load(bool narrow) async {
    final old = _database;
    setState(() => _database = null);
    await _frame();
    await old?.close();
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    setState(() {
      _database = database;
      _revision++;
      _width = narrow ? 360 : 390;
      _height = narrow ? 800 : 844;
      _scale = narrow ? 1.3 : 1;
    });
    await _frame();
  }

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 450));
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _capture(String name) async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final bitmap = await boundary.toImage(pixelRatio: 1);
    final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    final file = File(
      'D:/yixing-app/docs/qa/A02-U3/screenshots/fix-20261003/$name.png',
    );
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    debugPrint(
      'A02_U3_FIRST_USE_CAPTURE ${jsonEncode({
        'file': file.path,
        'size': [bitmap.width, bitmap.height],
        'scale': _scale,
        'path': _router.routeInformationProvider.value.uri.toString(),
        'database': ':memory:',
        'platform': 'Windows flutter-tester',
        'permissions': 'unknown, 未注入授权成功',
      })}',
    );
    bitmap.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: OverflowBox(
        minWidth: _width,
        maxWidth: _width,
        minHeight: _height,
        maxHeight: _height,
        child: RepaintBoundary(
          key: _captureKey,
          child: MediaQuery(
            data: MediaQueryData(
              size: Size(_width, _height),
              devicePixelRatio: 1,
              padding: const EdgeInsets.only(top: 24, bottom: 34),
              textScaler: TextScaler.linear(_scale),
            ),
            child: Column(
              children: [
                const ColoredBox(
                  color: Color(0xFFE0F2F1),
                  child: SizedBox(
                    height: 24,
                    child: Center(
                      child: Text(
                        '隔离测试数据 · 正式应用路由 · 未启动原生服务',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 11,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _database == null
                      ? const ColoredBox(color: Colors.white)
                      : YixingApp(
                          key: ValueKey(_revision),
                          repository: TripRepository(_database!.connection),
                          eventRepository: PlaceEventRepository(
                            _database!.connection,
                          ),
                          localRecordRepository: LocalRecordRepository(
                            _database!.connection,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
