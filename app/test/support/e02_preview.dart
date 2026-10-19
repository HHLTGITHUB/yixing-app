// E02 隔离截图入口，运行正式应用路由并读取真实导入后重新打开的 SQLite 文件库
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

const _captureDirectory = String.fromEnvironment(
  'E02_CAPTURE_DIR',
  defaultValue: 'D:/yixing-app/docs/qa/E02/screenshots',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // 无窗口引擎只读取本机中文字体，不复制到工程或分发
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
  final _events = <String, String>{};
  final _assets = <Map<String, Object?>>[];
  final _captures = <Map<String, Object?>>[];
  final _flutterErrors = <String>[];
  late Directory _temporary;
  late String _tripId;
  AppDatabase? _database;
  MediaRepository? _mediaRepository;
  ImageImportService? _importService;
  ThumbnailCache? _cache;
  int _revision = 0;
  double _width = 390;
  double _height = 844;
  double _scale = 1;
  String _scene = 'empty';

  @override
  void initState() {
    super.initState();
    FlutterError.onError = (details) {
      _flutterErrors.add(details.exceptionAsString());
      FlutterError.presentError(details);
    };
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await Directory(_captureDirectory).create(recursive: true);
      _temporary = await Directory.systemTemp.createTemp('yixing-e02-visual-');
      await _seed();
      for (final narrow in [false, true]) {
        final suffix = narrow ? '360-1.3' : '390-1.0';
        await _load('photos', narrow);
        await _capture('photos-$suffix');
        await _scrollPhotos();
        await _capture('photos-grid-$suffix');
        final thumbnails = _findAll((widget) => widget is PhotoThumbnail);
        (thumbnails[1].widget as PhotoThumbnail).onTap!();
        await _frame();
        await _capture('preview-initial-$suffix');
        _pressKey(const Key('photo-next'));
        await _frame();
        await _capture('preview-next-$suffix');
        final viewer =
            _find((widget) => widget is InteractiveViewer).widget
                as InteractiveViewer;
        viewer.transformationController!.value = Matrix4.diagonal3Values(
          2,
          2,
          1,
        );
        await _frame();
        await _capture('preview-zoom-$suffix');
        _router.pop();
        await _frame();
        _pressKey(const Key('event-photo-order'));
        await _frame();
        final up = _findAll(
          (w) => w is IconButton && w.tooltip == '上移' && w.onPressed != null,
        ).first;
        (up.widget as IconButton).onPressed!();
        await _frame();
        await _capture('sort-draft-$suffix');
        _pressKey(const Key('photo-order-save'));
        await _frame();
        await _capture('sort-saved-$suffix');
        ScaffoldMessenger.of(
          _find((w) => w.key == const Key('place-event-detail-scroll')),
        ).clearSnackBars();
        await _frame();
        await _revealAdd();
        await _capture('photos-last-row-$suffix');
        await _scrollToBottom();
        await _capture('detail-bottom-$suffix');

        _router.go('/journeys/$_tripId/journal');
        await _frame();
        final journalContext = _find(
          (w) => w.key == const Key('journal-event-list'),
        );
        ScaffoldMessenger.of(journalContext).clearSnackBars();
        await _frame();
        _position.jumpTo(440);
        await _frame();
        await _capture('journal-photos-$suffix');
        _position.jumpTo(0);
        await _frame();
        await _capture('journal-no-photos-$suffix');
        final dates = _findAll((w) => w is ChoiceChip);
        (dates.first.widget as ChoiceChip).onSelected!(true);
        await _frame();
        await _capture('journal-earlier-date-$suffix');
        await _scrollToBottom();
        final more = _find(
          (w) =>
              w is OutlinedButton &&
              w.child is Text &&
              (w.child as Text).data == '继续加载',
        );
        (more.widget as OutlinedButton).onPressed!();
        await _frame();
        await _scrollToBottom();
        await _capture('journal-last-page-$suffix');

        await _load('read-error', narrow);
        await _scrollPhotos();
        await _capture('read-error-$suffix');
        _router.go('/journeys/$_tripId/journal');
        await _frame();
        await _capture('journal-read-error-$suffix');

        await _load('files-error', narrow);
        await _scrollPhotos();
        await _capture('files-error-$suffix');

        await _load('empty', narrow);
        await _scrollPhotos();
        await _capture('empty-photos-$suffix');
      }
      if (_flutterErrors.isNotEmpty) {
        throw StateError('截图过程存在 Flutter 异常：$_flutterErrors');
      }
      await File('$_captureDirectory/../logs/visual-render.json').writeAsString(
        const JsonEncoder.withIndent('  ').convert({
          'status': '待主 agent 独立复审',
          'engine':
              'Windows Flutter flutter-tester（flutter run，非 widget golden）',
          'font': 'C:/Windows/Fonts/msyh.ttc，本机加载为 Roboto，不分发',
          'devicePixelRatio': 1,
          'safeArea': {'top': 24, 'bottom': 34},
          'testData': 'Canvas 自绘 PNG 与隔离旅程，无真实用户素材或设计稿照片',
          'database': '${_temporary.path}/preview.sqlite',
          'persistence': '媒体通过正式导入复制和提交后，数据库关闭再打开供页面读取',
          'queryError': 'read-error 场景覆写 listImages/imageSummaries 注入读取故障',
          'selector': '注入单次 XFile 或选择器异常，没有调用 Android 系统选择器',
          'sources': _assets,
          'screenshots': _captures,
          'flutterErrors': _flutterErrors,
        }),
      );
      debugPrint('E02_CAPTURE_COMPLETE ${_captures.length}');
      await _unmount();
      exit(0);
    } catch (error, stack) {
      debugPrint('E02_CAPTURE_FAILED $error\n$stack');
      await _unmount();
      exit(1);
    }
  }

  // 创建独立旅程及图片，再关闭数据库，截图时重新读取已落盘结果
  Future<void> _seed() async {
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${_temporary.path}/preview.sqlite',
    );
    final tripRepository = TripRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 5, 1, 0),
    );
    _tripId = (await tripRepository.create('隔离测试 · 湖畔慢慢走')).id;
    final eventRepository = PlaceEventRepository(
      database.connection,
      clock: () => DateTime.utc(2026, 5, 2, 8),
    );
    var eventNumber = 0;
    for (final scene in [
      'empty',
      'photos',
      'read-error',
      'files-error',
      'import-error',
    ]) {
      final id = eventRepository.newEventId();
      _events[scene] = id;
      await eventRepository.create(
        _tripId,
        id,
        PlaceEventInput(
          placeName: scene == 'empty' ? '安静的午后 · 测试数据' : '湖畔漫步与午后小憩 · 测试数据',
          category: PlaceCategory.sight,
          arrivedAt: DateTime.utc(2026, 5, 2, 6, 20 + eventNumber++),
          departedAt: DateTime.utc(2026, 5, 2, 7, 5),
          memo: '沿着湖边走了一会儿，在树荫下停下来。风很轻，水面也很安静。',
          review: '步道舒适，适合慢慢走。下次想早点来，看看清晨的湖面。',
        ),
      );
    }
    // 前一天 61 个隔离事件用于实际分页末尾，不构造地图/视频/里程
    for (var i = 0; i < 61; i++) {
      await database.connection.insert('place_event', {
        'id': 'e02-long-${i.toString().padLeft(3, '0')}',
        'trip_id': _tripId,
        'place_name': '测试数据 · 沿湖第 ${i + 1} 站',
        'category': 'SIGHT',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': DateTime.utc(2026, 5, 1, 6, i).millisecondsSinceEpoch,
        'memo': i == 60 ? '测试数据：这是分页末尾的一站，返回后保持日期和位置' : '测试数据：湖边短暂休息',
        'updated_at': DateTime.utc(2026, 5, 2, 8).millisecondsSinceEpoch,
      });
    }
    final media = MediaRepository(database.connection);
    final sources = <File>[];
    for (var index = 0; index < 4; index++) {
      final source = File('${_temporary.path}/source-$index.png');
      await _drawTestImage(source, index);
      sources.add(source);
      _assets.add({
        'path': source.path,
        'size': [1600, 1200],
        'bytes': await source.length(),
        'source': '本入口 Canvas 自绘测试图 $index，无第三方图片',
      });
    }
    for (final scene in [
      'photos',
      'read-error',
      'files-error',
      'import-error',
    ]) {
      for (final source in sources) {
        final service = ImageImportService(
          repository: media,
          picker: _PreviewPicker(file: XFile(source.path)),
          store: _store,
        );
        final imported = await service.importImage(_tripId, _events[scene]!);
        if (imported == null) throw StateError('测试图片未导入');
      }
      if (scene == 'photos') {
        for (var i = 0; i < 14; i++) {
          await ImageImportService(
            repository: media,
            picker: _PreviewPicker(file: XFile(sources[i % 4].path)),
            store: _store,
          ).importImage(_tripId, _events[scene]!);
        }
      }
    }
    for (final scene in ['import-error']) {
      await database.connection.update(
        'place_event',
        {'deleted_at': 1},
        where: 'id = ?',
        whereArgs: [_events[scene]!],
      );
    }
    final damaged = await media.listImages(_tripId, _events['files-error']!);
    // 仅破坏本次隔离目录中的新文件，验证真实缺失及解码失败状态
    final missing = File(damaged[0].localPath);
    final corrupt = File(damaged[1].localPath);
    if (!missing.path.startsWith(_temporary.path) ||
        !corrupt.path.startsWith(_temporary.path)) {
      throw StateError('测试文件未位于本次隔离目录');
    }
    await missing.delete();
    await corrupt.writeAsBytes([0, 1, 2, 3, 4]);
    // 故障详情仍可打开，时间轴只保留两张自然卡片
    await database.connection.update(
      'place_event',
      {'deleted_at': null},
      where: 'id = ?',
      whereArgs: [_events['files-error']!],
    );
    await database.connection.update(
      'trip',
      {
        'status': 'ENDED',
        'ended_at': DateTime.utc(2026, 5, 3).millisecondsSinceEpoch,
        'updated_at': DateTime.utc(2026, 5, 3).millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [_tripId],
    );
    await database.close();
  }

  LocalImageStore get _store => LocalImageStore(
    directoryProvider: () async => Directory('${_temporary.path}/images'),
    journalPath: '${_temporary.path}/pending-image.json',
  );

  Future<void> _load(String scene, bool narrow) async {
    await _unmount();
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${_temporary.path}/preview.sqlite',
    );
    final media = scene == 'read-error'
        ? _ReadErrorImages(database.connection)
        : MediaRepository(database.connection);
    setState(() {
      _database = database;
      _mediaRepository = media;
      _importService = ImageImportService(
        repository: media,
        picker: _PreviewPicker(fail: scene == 'import-error'),
        store: _store,
      );
      _cache = ThumbnailCache(
        directoryProvider: () async =>
            Directory('${_temporary.path}/thumbnails'),
      );
      _scene = scene;
      _revision++;
      _width = narrow ? 360 : 390;
      _height = narrow ? 800 : 844;
      _scale = narrow ? 1.3 : 1;
    });
    await _frame();
    _router.go('/journeys/$_tripId/events/${_events[scene]}');
    await _frame();
  }

  Future<void> _unmount() async {
    final database = _database;
    if (mounted) setState(() => _database = null);
    await _frame();
    await database?.close();
  }

  // 从正式 MaterialApp 取路由，预览不另造详情页导航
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
    if (found == null) throw StateError('未找到截图目标 $_scene');
    return found!;
  }

  List<Element> _findAll(bool Function(Widget) matches) {
    final found = <Element>[];
    void visit(Element element) {
      if (matches(element.widget)) found.add(element);
      element.visitChildren(visit);
    }

    _captureKey.currentContext!.visitChildElements(visit);
    return found;
  }

  void _pressKey(Key key) {
    final w = _find((w) => w.key == key).widget;
    if (w is ButtonStyleButton) {
      w.onPressed!();
    } else if (w is IconButton) {
      w.onPressed!();
    } else {
      throw StateError('无法点击 $key');
    }
  }

  ScrollPosition get _position =>
      ((_find(
                        (widget) =>
                            widget is Scrollable &&
                            widget.axisDirection == AxisDirection.down,
                      )
                      as StatefulElement)
                  .state
              as ScrollableState)
          .position;

  Future<void> _scrollPhotos() async {
    final target = _find((widget) => widget is Text && widget.data == '照片');
    final object = target.findRenderObject()!;
    final offset = RenderAbstractViewport.of(
      object,
    ).getOffsetToReveal(object, 0);
    _position.jumpTo(offset.offset.clamp(0, _position.maxScrollExtent));
    await _frame();
  }

  Future<void> _revealAdd() async {
    _position.jumpTo(_position.maxScrollExtent);
    await _frame();
    final target = _find(
      (widget) => widget.key == const Key('event-photo-add'),
    );
    final object = target.findRenderObject()!;
    final offset = RenderAbstractViewport.of(
      object,
    ).getOffsetToReveal(object, .5);
    _position.jumpTo(offset.offset.clamp(0, _position.maxScrollExtent));
    await _frame();
  }

  Future<void> _scrollToBottom() async {
    for (var attempt = 0; attempt < 8; attempt++) {
      _position.jumpTo(_position.maxScrollExtent);
      await _frame();
      if ((_position.maxScrollExtent - _position.pixels).abs() < 1) return;
    }
  }

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    // 等待真实 IO、共享解码队列和当前页面像素，不能把加载中的格子当成照片证据
    for (var attempt = 0; attempt < 200; attempt++) {
      final busy = _findAll(
        (w) =>
            w is CircularProgressIndicator ||
            (w is RawImage && w.image == null),
      );
      if (busy.isEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  Future<void> _capture(String name) async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final bitmap = await boundary.toImage(pixelRatio: 1);
    final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_captureDirectory/$name.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    final capture = <String, Object?>{
      'file': file.path,
      'scene': _scene,
      'path': _router.routeInformationProvider.value.uri.toString(),
      'viewport': [_width, _height],
      'size': [bitmap.width, bitmap.height],
      'textScale': _scale,
      'devicePixelRatio': 1,
      'scrollOffset':
          _findAll(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ).isEmpty
          ? null
          : _position.pixels,
      'databasePhotoCount': _scene == 'empty'
          ? 0
          : _scene == 'photos'
          ? 18
          : 4,
    };
    _captures.add(capture);
    debugPrint('E02_CAPTURE ${jsonEncode(capture)}');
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
                        '隔离测试数据 · 自绘图片 · Windows Flutter',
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
                          mediaRepository: _mediaRepository,
                          imageImportService: _importService,
                          thumbnailCache: _cache,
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

class _ReadErrorImages extends MediaRepository {
  _ReadErrorImages(super.database);

  @override
  Future<List<ImageMedia>> listImages(String tripId, String eventId) =>
      Future.error(
        const ImageImportException('照片读取失败，请重试', code: 'query_failed'),
      );
  @override
  Future<Map<String, EventImageSummary>> imageSummaries(
    String tripId,
    List<String> eventIds,
  ) => Future.error(
    const ImageImportException('照片读取失败，请重试', code: 'query_failed'),
  );
}

class _PreviewPicker implements ImagePickerAdapter {
  const _PreviewPicker({this.file, this.fail = false});

  final XFile? file;
  final bool fail;

  @override
  Future<XFile?> pickImage() async {
    if (fail) {
      throw const ImageImportException('无法打开照片选择器，请重试', code: 'picker_failed');
    }
    return file;
  }

  @override
  Future<XFile?> recoverLostImage() async => null;
}

// 自绘的四幅测试插画用于真实文件导入，不引用设计照片或用户图片
Future<void> _drawTestImage(File file, int index) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(1600, 1200);
  final skies = [0xFFE9C8A4, 0xFFC1DFE4, 0xFFE2D1C0, 0xFFD2E5CC];
  final hills = [0xFF6F8C77, 0xFF507F85, 0xFF96725D, 0xFF739361];
  canvas.drawColor(Color(skies[index]), BlendMode.src);
  canvas.drawCircle(
    const Offset(1250, 255),
    128,
    Paint()..color = const Color(0xFFFFF1CA),
  );
  final mountains = Path()
    ..moveTo(0, 700)
    ..lineTo(260, 350)
    ..lineTo(610, 650)
    ..lineTo(980, 390)
    ..lineTo(1600, 720)
    ..lineTo(1600, 1200)
    ..lineTo(0, 1200)
    ..close();
  canvas.drawPath(mountains, Paint()..color = Color(hills[index]));
  canvas.drawRect(
    const Rect.fromLTWH(0, 735, 1600, 465),
    Paint()..color = const Color(0xFF8AB9B4),
  );
  for (var row = 0; row < 6; row++) {
    canvas.drawLine(
      Offset(100 + row * 30, 810 + row * 57),
      Offset(1280 - row * 40, 810 + row * 57),
      Paint()
        ..color = const Color(0xFFAED3C9)
        ..strokeWidth = 12,
    );
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(540, 890, 580, 72),
      const Radius.circular(36),
    ),
    Paint()..color = const Color(0xFF664F40),
  );
  canvas.drawLine(
    const Offset(770, 910),
    const Offset(970, 720),
    Paint()
      ..color = const Color(0xFFEADCC5)
      ..strokeWidth = 22,
  );
  final painter = TextPainter(
    text: TextSpan(
      text: '自绘测试图片 ${index + 1}',
      style: const TextStyle(
        fontFamily: 'Roboto',
        fontSize: 52,
        color: Color(0xFF244945),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: size.width);
  painter.paint(canvas, const Offset(70, 70));
  final picture = recorder.endRecording();
  final bitmap = await picture.toImage(size.width.toInt(), size.height.toInt());
  final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
  await file.writeAsBytes(bytes!.buffer.asUint8List());
  painter.dispose();
  bitmap.dispose();
  picture.dispose();
}
