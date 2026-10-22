// E07 修复页面取证：正式路由、真实隔离 SQLite，仅使用自制测试数据
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';

import '../../../../app/test/e07_integration_test.dart' show E07Fixture;

const outputDirectory = String.fromEnvironment('E07_CAPTURE_DIR');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  await (FontLoader('Roboto')..addFont(
        File(
          'C:/Windows/Fonts/msyh.ttc',
        ).readAsBytes().then(ByteData.sublistView),
      ))
      .load();
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  runApp(const _Preview());
}

class _Preview extends StatefulWidget {
  const _Preview();
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final boundary = GlobalKey();
  final captures = <Map<String, Object?>>[];
  final errors = <String>[];
  E07Fixture? fixture;
  LocalBackupService? backup;
  bool cleanupAvailable = false;
  double width = 390, height = 844, scale = 1;
  String scenario = '';

  @override
  void initState() {
    super.initState();
    FlutterError.onError = (details) {
      errors.add(details.exceptionAsString());
      FlutterError.presentError(details);
    };
    unawaited(_run());
  }

  Future<void> _run() async {
    var result = 0;
    try {
      if (outputDirectory.isEmpty) throw StateError('须指定本轮输出目录');
      await Directory(outputDirectory).create(recursive: true);
      for (final viewport in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        for (final capabilities in [
          (false, false),
          (false, true),
          (true, true),
        ]) {
          final (backupAvailable, hasCleanup) = capabilities;
          final f = await E07Fixture.open();
          setState(() {
            width = viewport.$1;
            height = viewport.$2;
            scale = viewport.$3;
            cleanupAvailable = hasCleanup;
            scenario = backupAvailable
                ? 'backup-cleanup'
                : hasCleanup
                ? 'cleanup-only'
                : 'unavailable';
            fixture = f;
            backup = backupAvailable
                ? LocalBackupService(
                    database: f.database.connection,
                    pickerGate: f.gate,
                    workspaceDirectory: () async =>
                        Directory(p.join(f.root.path, 'backup-work')),
                  )
                : null;
          });
          await _settle();
          router.go('/authorization');
          await _settle();
          await _reveal('本机保存与隐私');
          await _capture('authorization', '普通用户恢复入口尚未开放');
          router.go('/privacy');
          await _settle();
          await _reveal('本地备份');
          await _capture(
            'privacy-backup',
            backupAvailable ? '备份文件未加密' : '本地备份导出尚未开放',
          );
          await _reveal('删除与文件清理');
          await _capture(
            'privacy-cleanup',
            hasCleanup ? '系统相册原件不受影响' : '请以对应删除确认框的清理说明为准',
          );
          setState(() => fixture = null);
          await _settle();
          await f.dispose();
        }
      }
      if (errors.isNotEmpty) result = 1;
    } catch (error, stack) {
      errors.add('$error\n$stack');
      result = 1;
    }
    await File(p.join(outputDirectory, 'evidence.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'platform': 'Windows flutter-tester，Android 目标样式；非真机截图',
        'data': '隔离空数据库；按场景真实注入备份及清理能力，不读用户数据',
        'font': 'Microsoft YaHei 本机字体注册为 Roboto',
        'captures': captures,
        'flutterErrors': errors,
      }),
    );
    exit(result);
  }

  // 遍历当前正式路由的组件，仅用来定位文字和滚动位置
  List<Element> _all(bool Function(Widget) test) {
    final elements = <Element>[];
    void visit(Element element) {
      if (test(element.widget) && (ModalRoute.of(element)?.isCurrent ?? true)) {
        elements.add(element);
      }
      element.visitChildren(visit);
    }

    boundary.currentContext!.visitChildElements(visit);
    return elements;
  }

  GoRouter get router =>
      (_all((w) => w is MaterialApp).single.widget as MaterialApp).routerConfig!
          as GoRouter;

  bool _contains(Widget widget, String text) =>
      widget is Text && (widget.data?.contains(text) ?? false);

  // 滚动正式页面直到指定段落可见，不改变页面状态或业务数据
  Future<void> _reveal(String text) async {
    for (var i = 0; i < 24; i++) {
      final found = _all((w) => w is Text && w.data == text);
      if (found.isNotEmpty) {
        await Scrollable.ensureVisible(found.last, alignment: 0.05);
        await _settle();
        return;
      }
      final scroll =
          _all(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              ).first
              as StatefulElement;
      final position = (scroll.state as ScrollableState).position;
      position.jumpTo(
        (position.pixels + 280).clamp(0, position.maxScrollExtent),
      );
      await _settle();
    }
    throw StateError('未找到段落：$text');
  }

  Future<void> _capture(String scene, String expected) async {
    final matches = _all((w) => _contains(w, expected)).isNotEmpty;
    if (!matches) throw StateError('文字检查失败：$scene / $expected');
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final name =
        '$scenario-$scene-${width.toInt()}x${height.toInt()}-s${scale.toStringAsFixed(1)}.png';
    await File(
      p.join(outputDirectory, name),
    ).writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': name,
      'route': router.state.uri.toString(),
      'backupAvailable': backup != null,
      'cleanupAvailable': cleanupAvailable,
      'viewport': [width, height],
      'scale': scale,
      'expected': expected,
      'matches': matches,
    });
  }

  Future<void> _settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: OverflowBox(
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              devicePixelRatio: 1,
              padding: const EdgeInsets.only(top: 24, bottom: 34),
              textScaler: TextScaler.linear(scale),
            ),
            child: Column(
              children: [
                const ColoredBox(
                  color: Color(0xFFE0F2F1),
                  child: SizedBox(
                    height: 24,
                    child: Center(
                      child: Text(
                        'E07 隔离测试 · Windows 正式路由页面',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 10,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: fixture == null
                      ? const ColoredBox(color: Colors.white)
                      : YixingApp(
                          key: ValueKey(fixture),
                          hasSeenOnboarding: true,
                          repository: TripRepository(
                            fixture!.database.connection,
                            cleanup: cleanupAvailable ? fixture!.cleanup : null,
                          ),
                          eventRepository: PlaceEventRepository(
                            fixture!.database.connection,
                            cleanup: cleanupAvailable ? fixture!.cleanup : null,
                          ),
                          localRecordRepository: fixture!.records,
                          mediaRepository: fixture!.media,
                          imageImportService: cleanupAvailable
                              ? fixture!.images
                              : null,
                          videoImportService: backup != null
                              ? fixture!.videos
                              : null,
                          thumbnailCache: fixture!.cache,
                          videoCoverCache: fixture!.videoCache,
                          backupService: backup,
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
