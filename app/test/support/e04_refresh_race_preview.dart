// E04 修复专项：实际 Flutter 页面与独立测试库，不读取用户数据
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
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/cover_selection_page.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'package:yixing_app/features/media/data/thumbnail_cache.dart';

import 'e02_fixture.dart';

const captureDirectory = String.fromEnvironment('E04_REFRESH_CAPTURE_DIR');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final font = FontLoader('Roboto')
    ..addFont(
      File(
        'C:/Windows/Fonts/msyh.ttc',
      ).readAsBytes().then(ByteData.sublistView),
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
  final boundary = GlobalKey();
  E02Fixture? fixture;
  _PreviewCache? cache;
  double width = 390, height = 844, scale = 1;
  final captures = <Map<String, Object?>>[], checks = <Map<String, Object?>>[];
  final errors = <String>[];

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
    try {
      if (captureDirectory.isEmpty) throw StateError('必须指定独立截图目录');
      await Directory(captureDirectory).create(recursive: true);
      final f = await E02Fixture.open();
      final photo = await f.add('e04-fix-cover');
      final repository = TripRepository(f.database.connection);
      await repository.history.setCover('trip-a', photo.id);
      cache = _PreviewCache(f.root);
      setState(() => fixture = f);
      await _frame();
      for (final setting in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        setState(() {
          width = setting.$1;
          height = setting.$2;
          scale = setting.$3;
        });
        for (final missing in [true, false]) {
          router.go('/journeys');
          await f.source.copy(photo.localPath);
          await _frame();
          await f.cache.get(photo);
          if (!missing) await File(photo.localPath).delete();
          cache!.prepare();
          router.go('/journey-list');
          await _frame();
          if (!cache!.entered!.isCompleted) throw StateError('未进入旧文件状态的解码交付门');
          _showCover('history');
          await _frame();
          await _capture(
            'race-loading-$missing',
            missing: false,
            pixels: false,
          );
          if (missing) {
            await File(photo.localPath).delete();
          } else {
            await f.source.copy(photo.localPath);
          }
          await (_all((w) => w is RefreshIndicator).single.widget
                  as RefreshIndicator)
              .onRefresh();
          await _frame();
          cache!.gate!.complete();
          await _frame();
          _showCover('history');
          await _frame();
          await _capture(
            'race-refreshed-$missing',
            missing: missing,
            pixels: true,
          );
        }
        for (final page in ['history', 'journal', 'home']) {
          await f.source.copy(photo.localPath);
          router.go(switch (page) {
            'history' => '/journey-list',
            'journal' => '/journeys/trip-a/journal',
            _ => '/journeys',
          });
          await _frame();
          _showCover(page);
          await _frame();
          await _capture('$page-normal', missing: false, pixels: true);
          for (final missing in [true, false]) {
            _button(page == 'home' ? '全部' : '更换封面').onPressed!();
            await _frame();
            if (missing) {
              await File(photo.localPath).delete();
            } else {
              await f.source.copy(photo.localPath);
            }
            _back();
            await _frame();
            _showCover(page);
            await _frame();
            final saved = (await repository.history.summaries([
              'trip-a',
            ]))['trip-a']!.coverId;
            if (saved != photo.id) throw StateError('封面关联被意外改写');
            await _capture(
              '$page-return-${missing ? 'missing' : 'restored'}',
              missing: missing,
              pixels: true,
            );
          }
        }
        router.go('/journey-list');
        await _frame();
        _showCover('history');
        await _frame();
        final cached = await f.cache.get(photo);
        _button('更换封面').onPressed!();
        await _frame();
        await File(photo.localPath).delete();
        await File(cached.path).delete();
        _back();
        await _frame();
        _showCover('history');
        await _frame();
        await _capture(
          'history-return-no-cache',
          missing: false,
          pixels: false,
          problem: '照片文件缺失',
        );
        await f.source.copy(photo.localPath);
        _button('重试', within: cover).onPressed!();
        await _frame();
        await _capture('history-retry-restored', missing: false, pixels: true);
        await File(photo.localPath).delete();
        await (_all((w) => w is RefreshIndicator).single.widget
                as RefreshIndicator)
            .onRefresh();
        await _frame();
        await _capture('history-refresh-missing', missing: true, pixels: true);
        router.go('/journeys');
        await _frame();
      }
      await _save();
      setState(() => fixture = null);
      await _frame();
      await f.dispose();
      exit(errors.isEmpty ? 0 : 1);
    } catch (error, stack) {
      errors.add('$error');
      debugPrint('E04_FIX_VISUAL_ERROR $error\n$stack');
      await _save();
      exit(1);
    }
  }

  Future<void> _save() => File('$captureDirectory/evidence.json').writeAsString(
    jsonEncode({
      'platform': 'Windows flutter-tester 实际 Flutter 引擎，正式 YixingApp 路由',
      'dpr': 1,
      'font': '本机 Microsoft YaHei，以 Roboto 注册，不复制或分发字体',
      'data': 'E02 独立夹具：2 段测试旅程、3 个测试地点、1 张自制照片，文件操作仅限新建隔离目录',
      'captures': captures,
      'checks': checks,
      'flutterErrors': errors,
    }),
  );

  /// 只操作当前路由的正式组件，避免后台保留路由影响截图和断言
  List<Element> _all(bool Function(Widget) test, {Element? within}) {
    final found = <Element>[];
    void visit(Element element) {
      if (test(element.widget) && (ModalRoute.of(element)?.isCurrent ?? true)) {
        found.add(element);
      }
      element.visitChildren(visit);
    }

    if (within != null) {
      visit(within);
    } else {
      boundary.currentContext!.visitChildElements(visit);
    }
    return found;
  }

  GoRouter get router =>
      (_all((w) => w is MaterialApp).single.widget as MaterialApp).routerConfig!
          as GoRouter;
  Element get cover =>
      _all((w) => w is JourneyCover && w.item?.trip.id == 'trip-a').single;
  bool _hasText(String text, {Element? within}) =>
      _all((w) => w is Text && w.data == text, within: within).isNotEmpty;
  TextButton _button(String text, {Element? within}) =>
      _all(
            (w) => w is TextButton,
            within: within,
          ).firstWhere((element) => _hasText(text, within: element)).widget
          as TextButton;
  void _back() {
    final editor = _all((w) => w is CoverSelectionPage);
    if (editor.isNotEmpty) {
      Navigator.of(editor.single).pop();
    } else {
      router.pop();
    }
  }

  void _showCover(String page) {
    final scroll = _all(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    final position = (scroll.first as StatefulElement).state as ScrollableState;
    final offset = page == 'home' ? 420.0 : (page == 'history' ? 240.0 : 0.0);
    position.position.jumpTo(
      offset.clamp(0, position.position.maxScrollExtent),
    );
  }

  Future<void> _frame() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    for (var i = 0; i < 50; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (_all((w) => w is CircularProgressIndicator).isEmpty && i >= 3) return;
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _capture(
    String scene, {
    required bool missing,
    required bool pixels,
    String? problem,
  }) async {
    final current = cover;
    final actualMissing = _hasText('原图缺失', within: current);
    final actualPixels = _all(
      (w) => w is RawImage && w.image != null,
      within: current,
    ).isNotEmpty;
    final valid =
        actualMissing == missing &&
        actualPixels == pixels &&
        (problem == null || _hasText(problem, within: current));
    checks.add({
      'scene': scene,
      'viewport': [width, height],
      'scale': scale,
      'matches': valid,
      'missing': actualMissing,
      'pixels': actualPixels,
    });
    if (!valid) throw StateError('封面状态与预期不符：${checks.last}');
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final name = '$scene-${width.toInt()}-${height.toInt()}-$scale.png';
    await File(
      '$captureDirectory/$name',
    ).writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': name,
      'size': [width, height],
      'textScale': scale,
      'route': router.routerDelegate.currentConfiguration.uri.toString(),
      'coverId': (current.widget as JourneyCover).item?.coverId,
    });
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
                        'E04 修复隔离测试 · Windows 实际 Flutter 页面',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.black,
                          fontFamily: 'Roboto',
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: fixture == null
                      ? const ColoredBox(color: Colors.white)
                      : YixingApp(
                          hasSeenOnboarding: true,
                          repository: TripRepository(
                            fixture!.database.connection,
                          ),
                          eventRepository: PlaceEventRepository(
                            fixture!.database.connection,
                          ),
                          localRecordRepository: LocalRecordRepository(
                            fixture!.database.connection,
                          ),
                          mediaRepository: fixture!.media,
                          thumbnailCache: cache,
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

/// 只延迟真实像素的交付，不替换生产文件状态或页面
class _PreviewCache extends ThumbnailCache {
  _PreviewCache(Directory root)
    : super(
        directoryProvider: () async => Directory('${root.path}/thumbnails'),
      );
  Completer<void>? gate, entered;
  bool hold = false;
  void prepare() {
    if (gate != null && !gate!.isCompleted) throw StateError('旧测试门尚未释放');
    gate = Completer<void>();
    entered = Completer<void>();
    hold = true;
  }

  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    final image = await super.decodeFile(path, edge);
    if (hold) {
      hold = false;
      entered!.complete();
      await gate!.future;
    }
    return image;
  }
}
