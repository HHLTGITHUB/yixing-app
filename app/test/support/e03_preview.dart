// Windows 实际 Flutter 页面截图，视频元数据与封面来自本轮 Android 原生证据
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
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_platform.dart';
import 'package:yixing_app/features/media/domain/video_media.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'e02_fixture.dart';

const captureDirectory = String.fromEnvironment(
  'E03_CAPTURE_DIR',
  defaultValue: 'D:/yixing-app/docs/qa/E03/windows',
);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // 只加载本机字体，不复制或分发字体文件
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
  final key = GlobalKey();
  E02Fixture? fixture;
  late ImageImportService images;
  late VideoImportService videos;
  late VideoCoverCache covers;
  final captures = <Map<String, Object?>>[];
  final errors = <String>[];
  double width = 390, height = 844, scale = 1;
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
      await Directory(captureDirectory).create(recursive: true);
      final f = await E02Fixture.open();
      await f.database.connection.update(
        'trip',
        {'title': 'E03 隔离测试 · 自制短视频'},
        where: 'id = ?',
        whereArgs: ['trip-a'],
      );
      await f.add('photo-a');
      await f.add('photo-b');
      final platform = NativeVideoPlatform();
      covers = VideoCoverCache(
        platform: platform,
        directoryProvider: () async => Directory('${f.root.path}/covers'),
      );
      final native =
          jsonDecode(
                await File(
                  '../docs/qa/E03/android/native-evidence-v2.json',
                ).readAsString(),
              )
              as List;
      for (var i = 0; i < 3; i++) {
        final row = native[i] as Map<String, dynamic>;
        final file = await File(
          '../docs/qa/E03/fixtures/${row['file']}',
        ).copy('${f.root.path}/video-$i.mp4');
        final id = 'windows-video-$i';
        await f.media.commitVideo(
          operationId: id,
          tripId: 'trip-a',
          eventId: 'event-0',
          localPath: file.path,
          byteSize: await file.length(),
          metadata: VideoMetadata.fromMap(row),
        );
        final directory = await covers.directoryProvider();
        await directory.create(recursive: true);
        final originalName = base64Url
            .encode(utf8.encode(row['savedId'] as String))
            .replaceAll('=', '');
        final name = base64Url.encode(utf8.encode(id)).replaceAll('=', '');
        final path = '${directory.path}/$name-${await file.length()}-v1.png';
        await File(
          '../docs/qa/E03/android/covers/$originalName-${row['bytes']}-v1.png',
        ).copy(path);
        await File('$path.source').writeAsString(
          jsonEncode({'path': file.path, 'bytes': await file.length()}),
        );
      }
      images = f.importer();
      videos = VideoImportService(
        repository: f.media,
        picker: SystemVideoPickerAdapter(),
        store: LocalVideoStore(
          directoryProvider: () async => Directory('${f.root.path}/videos'),
          journalPath: '${f.root.path}/video-import',
        ),
        platform: platform,
      );
      setState(() => fixture = f);
      await _frame();
      for (final narrow in [false, true]) {
        setState(() {
          width = narrow ? 360 : 390;
          height = narrow ? 800 : 844;
          scale = narrow ? 1.3 : 1;
        });
        final suffix = narrow ? '360-1.3' : '390-1.0';
        router.go('/journeys/trip-a/events/event-0');
        await _frame();
        await _capture('detail-$suffix');
        _scroll(290);
        await _frame();
        await _capture('detail-videos-$suffix');
        unawaited(
          router.push('/journeys/trip-a/events/event-0/videos/windows-video-0'),
        );
        await _frame();
        await _capture('playback-platform-unavailable-$suffix');
        router.pop();
        await _frame();
        await _capture('detail-return-$suffix');
        _scroll(320);
        await _frame();
        final button =
            _find((w) => w.key == const Key('add-video')).widget
                as OutlinedButton;
        button.onPressed!();
        await _frame();
        await _capture('import-platform-unavailable-$suffix');
        router.go('/journeys/trip-a/journal');
        await _frame();
        final date = _all((w) => w is ChoiceChip).first.widget as ChoiceChip;
        date.onSelected!(true);
        await _frame();
        await _capture('timeline-$suffix');
        _scroll(150);
        await _frame();
        await _capture('timeline-video-$suffix');
        router.go('/journeys/trip-a');
        await _frame();
        _scroll(350);
        await _frame();
        await _capture('record-media-counts-$suffix');
      }
      router.go('/journeys/trip-a/events/event-0');
      await _frame();
      setState(() {
        width = 844;
        height = 390;
        scale = 1;
      });
      await _frame();
      _scroll(300);
      await _frame();
      await _capture('detail-rotation-return-844-390');
      await File('$captureDirectory/evidence.json').writeAsString(
        jsonEncode({
          'platform': 'Windows Flutter tester 真实引擎',
          'dpr': 1,
          'font': '本机 Microsoft YaHei',
          'captures': captures,
          'flutterErrors': errors,
          'videoBackend': 'Windows 无真实播放后端，展示明确降级；封面来自同素材 Android 原生派生缓存',
        }),
      );
      setState(() => fixture = null);
      await _frame();
      await f.dispose();
      exit(errors.isEmpty ? 0 : 1);
    } catch (error, stack) {
      debugPrint('E03_VISUAL_ERROR $error\n$stack');
      exit(1);
    }
  }

  List<Element> _all(bool Function(Widget) test) {
    final result = <Element>[];
    void visit(Element element) {
      if (test(element.widget)) result.add(element);
      element.visitChildren(visit);
    }

    key.currentContext!.visitChildElements(visit);
    return result;
  }

  Element _find(bool Function(Widget) test) => _all(test).first;
  GoRouter get router =>
      (_find((w) => w is MaterialApp).widget as MaterialApp).routerConfig!
          as GoRouter;
  void _scroll(double offset) {
    final scroll =
        _find((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
            as StatefulElement;
    final position = (scroll.state as ScrollableState).position;
    position.jumpTo(offset.clamp(0, position.maxScrollExtent));
  }

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    for (var i = 0; i < 80; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (_all((w) => w is CircularProgressIndicator).isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _capture(String name) async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    await File(
      '$captureDirectory/$name.png',
    ).writeAsBytes(data.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': '$name.png',
      'route': name.startsWith('playback-')
          ? '/journeys/trip-a/events/event-0/videos/windows-video-0'
          : router.routeInformationProvider.value.uri.toString(),
      'size': [width, height],
      'textScale': scale,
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
          key: key,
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
                        'E03 隔离测试 · Windows Flutter 实际页面',
                        style: TextStyle(
                          fontSize: 11,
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
                          imageImportService: images,
                          videoImportService: videos,
                          videoCoverCache: covers,
                          thumbnailCache: fixture!.cache,
                          hasSeenOnboarding: true,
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
