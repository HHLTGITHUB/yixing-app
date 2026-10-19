// E05 删除专项：实际 Flutter 页面与独立测试库，不读取用户数据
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
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import '../../../../app/test/support/e02_fixture.dart';
import 'package:path/path.dart' as paths;
import 'package:yixing_app/features/media/data/local_media_cleanup.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';

const captureDirectory = String.fromEnvironment('E05_CAPTURE_DIR');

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
  LocalMediaCleanup? cleanup;
  ThumbnailCache? cache;
  bool failRemoval = false;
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
      for (final setting in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        final f = await E02Fixture.open();
        const id = '00000000-0000-4000-8000-000000000005';
        final photo = await f.add(id);
        final managed = File(
          paths.join(f.root.path, 'media', 'images', '$id.png'),
        );
        await managed.parent.create(recursive: true);
        await f.source.copy(managed.path);
        await f.database.connection.update(
          'media',
          {'local_path': managed.path},
          where: 'id = ?',
          whereArgs: [id],
        );
        const otherId = '00000000-0000-4000-8000-000000000006';
        await f.add(otherId, tripId: 'trip-b', eventId: 'event-2');
        final other = File(
          paths.join(f.root.path, 'media', 'images', '$otherId.png'),
        );
        await f.source.copy(other.path);
        await f.database.connection.update(
          'media',
          {'local_path': other.path},
          where: 'id = ?',
          whereArgs: [otherId],
        );
        await TripRepository(
          f.database.connection,
        ).history.setCover('trip-a', photo.id);
        cleanup = LocalMediaCleanup(
          database: f.database.connection,
          databasePath: f.database.path,
          pickerGate: MediaPickerGate(),
          supportDirectory: () async => f.root,
          cacheDirectory: () async =>
              Directory(paths.join(f.root.path, 'cache')),
          deleteFile: (file) async {
            if (failRemoval) throw const FileSystemException('E05 隔离注入 IO 失败');
            await file.delete();
          },
        );
        cache = ThumbnailCache(
          directoryProvider: () async => Directory(
            paths.join(f.root.path, 'cache', 'yixing-media-thumbnails'),
          ),
        );
        setState(() {
          fixture = f;
          width = setting.$1;
          height = setting.$2;
          scale = setting.$3;
        });
        await _frame();
        router.go('/journeys/trip-b');
        await _frame();
        _press('删除旅程');
        await _frame();
        await _capture('trip-confirm', '系统相册原件不受影响');
        _press('删除旅程');
        await _frame();
        if (await other.exists()) throw StateError('正常删除后文件未清理');
        await _capture('trip-deleted', '旅程');
        router.go('/journeys/trip-a/journal');
        await _frame();
        final date =
            _all((w) => w is ChoiceChip)
                    .firstWhere(
                      (e) => _all(
                        (w) => w is Text && w.data == '2026-05-01',
                        within: e,
                      ).isNotEmpty,
                    )
                    .widget
                as ChoiceChip;
        date.onSelected!(true);
        await _frame();
        final event =
            _all((w) => w is InkWell)
                    .firstWhere(
                      (e) => _all(
                        (w) => w is Text && w.data == '测试数据 · 湖畔第0站',
                        within: e,
                      ).isNotEmpty,
                    )
                    .widget
                as InkWell;
        event.onTap!();
        await _frame();
        final remove =
            _all((w) => w is IconButton && w.tooltip == '删除地点记录').single.widget
                as IconButton;
        remove.onPressed!();
        await _frame();
        await _capture('event-confirm', '系统相册原件不受影响');
        failRemoval = true;
        _press('确认删除');
        await _frame();
        await _capture('event-deleted-pending', '记录已删除');
        await _capture('journal-cover-invalid', '封面已失效');
        if (_all((w) => w is ChoiceChip).length != 1)
          throw StateError('删除后旅记日期没有重新读取');
        router.go('/records');
        await _frame();
        _press('重试文件清理');
        await _frame();
        if (!await managed.exists()) throw StateError('故障注入未保持原件');
        await _capture('cleanup-failed', '部分本地文件待重试');
        failRemoval = false;
        _press('重试文件清理');
        await _frame();
        if (await managed.exists()) throw StateError('重试未释放原件');
        await _capture('cleanup-success', '本地文件清理完成');
        router.go('/journey-list');
        await _frame();
        final scroll =
            _all(
                  (w) =>
                      w is Scrollable && w.axisDirection == AxisDirection.down,
                ).first
                as StatefulElement;
        final position = (scroll.state as ScrollableState).position;
        position.jumpTo(240.0.clamp(0, position.maxScrollExtent));
        await _frame();
        await _capture('cover-invalid', '封面已失效');
        final row = (await f.database.connection.query('trip_cover')).single;
        if (row['media_id'] != id) throw StateError('稳定封面关联被改写');
        router.go('/journeys/trip-a');
        await _frame();
        _press('删除旅程');
        await _frame();
        _press('删除旅程');
        await _frame();
        router.go('/records');
        await _frame();
        await _capture('empty-records', '还没有本机记录');
        setState(() => fixture = null);
        await _frame();
        await f.dispose();
      }
      await _save();
      exit(errors.isEmpty ? 0 : 1);
    } catch (error, stack) {
      errors.add('$error');
      debugPrint('E05_VISUAL_ERROR $error\n$stack');
      await _save();
      exit(1);
    }
  }

  Future<void> _save() => File('$captureDirectory/evidence.json').writeAsString(
    jsonEncode({
      'platform': 'Windows flutter-tester 实际 Flutter 引擎与生产 YixingApp 页面',
      'dpr': 1,
      'font': 'Microsoft YaHei 本机字体注册为 Roboto，不复制字体',
      'data': 'E05 独立临时 SQLite、自制素材；失败场景仅注入删除 IO 错误',
      'captures': captures,
      'checks': checks,
      'flutterErrors': errors,
    }),
  );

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
  void _press(String text) {
    final element = _all((w) => w is ButtonStyleButton).firstWhere(
      (e) => _all((w) => w is Text && w.data == text, within: e).isNotEmpty,
    );
    (element.widget as ButtonStyleButton).onPressed!();
  }

  Future<void> _frame() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    for (var i = 0; i < 30; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (_all((w) => w is CircularProgressIndicator).isEmpty && i >= 3) return;
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _capture(String scene, String expected) async {
    final present = _all(
      (w) => w is Text && (w.data?.contains(expected) ?? false),
    ).isNotEmpty;
    checks.add({
      'scene': scene,
      'expected': expected,
      'matches': present,
      'viewport': [width, height],
      'scale': scale,
    });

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
    if (!present) {
      debugPrint(
        _all(
          (w) => w is Text,
        ).map((e) => (e.widget as Text).data).toList().toString(),
      );
      throw StateError('页面缺少预期反馈 $scene: $expected');
    }
    captures.add({
      'file': name,
      'size': [width, height],
      'textScale': scale,
      'route': router.routerDelegate.currentConfiguration.uri.toString(),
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
                        'E05 删除隔离测试 · Windows 实际 Flutter 页面',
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
                            cleanup: cleanup,
                          ),
                          eventRepository: PlaceEventRepository(
                            fixture!.database.connection,
                            cleanup: cleanup,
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
