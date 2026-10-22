// E07 七张设计图的真实页面取证：Windows Flutter 引擎、正式路由，全部数据为自制隔离测试数据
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
import 'package:yixing_app/features/journeys/domain/trip.dart';

import '../../../../app/test/e07_integration_test.dart' show E07Fixture;

const outputDirectory = String.fromEnvironment('E07_CAPTURE_DIR');

// 每个场景只为页面取证做一次真实读取，不修改正式业务状态
class _Scene {
  const _Scene(this.name, this.expect, {this.reveal, this.key});
  final String name;
  final String expect;
  final String? reveal;
  final Key? key;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // 使用本机中文字体，避免 Windows 默认字体改变换行和字重比较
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
  E07Fixture? fixture;
  bool onboarding = false;
  double width = 390, height = 844, scale = 1;
  final checks = <Map<String, Object?>>[], captures = <Map<String, Object?>>[];
  final errors = <String>[];
  int sequence = 0;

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
      if (outputDirectory.isEmpty) throw StateError('须指定本轮独立输出目录');
      await Directory(outputDirectory).create(recursive: true);
      for (final viewport in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        setState(() {
          width = viewport.$1;
          height = viewport.$2;
          scale = viewport.$3;
        });

        // 01 首次进入的授权说明，空库不会伪造任何业务记录
        final intro = await _openFixture();
        await _use(intro, onboarding: true);
        await _waitFor('出发前，先了解授权');
        await _capture(
          '01-authorization-top',
          expect: '出发前，先了解授权',
          target: '01_授权引导页面.png',
          note: '首次进入的授权说明顶部；正式页面为长列表，无法在一屏复刻设计图的整页拼版',
        );
        await _reveal('本机保存与隐私');
        await _capture(
          '01-authorization-cards',
          expect: '本机保存与隐私',
          target: '01_授权引导页面.png',
          note: '滚动到本机保存与隐私卡片；页面保留撤回和系统状态说明',
        );
        await _dropFixture(intro);

        // 02、04、05、06、07 共用同一组已结束旅程，三张封面和媒体均为本轮生成
        final history = await _openFixture();
        await _seedHistory(history);
        await _use(history, onboarding: false);
        await _waitFor('准备记录新旅程');
        await _waitFor('最近旅程');
        await _capture(
          '02-home-top',
          expect: '准备记录新旅程',
          target: '02_首页.png',
          note: '本机无进行中旅程时的首页；位置、天气、里程按实际能力显示未接入',
        );
        await _reveal('测试数据 · 武林商圈购物');
        await _capture(
          '02-home-recent',
          expect: '测试数据 · 武林商圈购物',
          target: '02_首页.png',
          note: '向下查看最近旅程卡片，封面与本机事件摘要来自真实查询',
        );

        _go('/journey-list');
        await _waitFor('过往旅程');
        await _waitFor('共 3 段可查看旅程');
        await _capture(
          '05-history-top',
          expect: '过往旅程',
          target: '05_过往旅程列表.png',
          note: '独立历史页顶部，搜索、统计和筛选为正式组件；无骨架示意数据',
        );
        await _revealKey(
          const ValueKey('history-trip-e07-west-lake'),
          alignment: 0.05,
        );
        await _capture(
          '05-history-cards',
          expect: '测试数据 · 西湖漫步',
          target: '05_过往旅程列表.png',
          note: '滚动到旅程卡片的旅记/轨迹入口，封面比例取本机图片',
        );

        _go('/journeys/trip-e07-west-lake/journal');
        await _waitFor('时间记录');
        await _waitFor('楼外楼（西湖店）');
        await _capture(
          '06-timeline-top',
          expect: '时间记录',
          target: '06_旅记时间轴.png',
          note: '旅记时间轴顶部，封面、日期选择和首条地点事件为正式页面',
        );
        await _reveal('本次旅程已结束 · 这一天的记录已读完');
        await _capture(
          '06-timeline-events',
          expect: '本次旅程已结束 · 这一天的记录已读完',
          target: '06_旅记时间轴.png',
          note: '向下查看同日多条事件和结束提示；不生成设计图中的回放和总里程',
        );

        await _push('/journeys/trip-e07-west-lake/events/event-e07-louwailou');
        await _waitFor('地点事件');
        await _waitFor('楼外楼（西湖店）');
        await _capture(
          '04-event-top',
          expect: '楼外楼（西湖店）',
          target: '04_地点事件与详情.png',
          note: '地点事件详情顶部，时间、来源、分类和媒体数量均来自本机记录',
        );
        await _reveal('个人评价');
        await _capture(
          '04-event-media',
          expect: '个人评价',
          target: '04_地点事件与详情.png',
          note: '向下查看照片、视频与备忘录、个人评价；设计图的评分和标签未实现',
        );

        _go('/journey-list');
        await _waitFor('过往旅程');
        await _push('/journeys/trip-e07-west-lake/tracks');
        await _waitFor('轨迹回看尚未接入');
        await _capture(
          '07-tracks',
          expect: '轨迹回看尚未接入',
          target: '07_轨迹图.png',
          note: '轨迹页按实际能力明确说明未接入；不绘制示意路线，也不伪造回放',
        );
        await _dropFixture(history);

        // 03 记录中需要进行中旅程，和首页空态使用不同隔离库
        final active = await _openFixture();
        await _seedActive(active);
        await _use(active, onboarding: false);
        _go('/journeys/trip-e07-active');
        await _waitFor('当前旅程');
        await _waitFor('测试数据 · 西溪湿地散步');
        await _capture(
          '03-recording-top',
          expect: '位置未开始记录',
          target: '03_记录中.png',
          note: '进行中旅程详情；Windows 无轨迹采集，地图和自动地点识别按实际能力显示未接入',
        );
        await _reveal('河渚街茶室');
        await _capture(
          '03-recording-events',
          expect: '河渚街茶室',
          target: '03_记录中.png',
          note: '向下查看真实地点事件和素材计数，底部暂停、结束和手动补记入口保持可见',
        );
        await _dropFixture(active);
      }
      await _save();
      exit(errors.isEmpty ? 0 : 1);
    } catch (error, stack) {
      errors.add('$error');
      debugPrint('E07_PAGE_FAILURE $error\n$stack');
      await _save();
      exit(1);
    }
  }

  Future<E07Fixture> _openFixture() => E07Fixture.open();

  Future<void> _use(E07Fixture f, {required bool onboarding}) async {
    setState(() {
      fixture = f;
      this.onboarding = onboarding;
    });
    await _frame();
    await _frame();
  }

  Future<void> _dropFixture(E07Fixture f) async {
    setState(() => fixture = null);
    await _frame();
    await f.dispose();
  }

  List<Element> _all(bool Function(Widget) test) {
    final results = <Element>[];
    void visit(Element e) {
      if (test(e.widget) && (ModalRoute.of(e)?.isCurrent ?? true))
        results.add(e);
      e.visitChildren(visit);
    }

    boundary.currentContext!.visitChildElements(visit);
    return results;
  }

  GoRouter get router =>
      (_all((w) => w is MaterialApp).single.widget as MaterialApp).routerConfig!
          as GoRouter;

  String get route => router.state.uri.toString();

  void _go(String path) {
    router.go(path);
  }

  Future<void> _push(String path) async {
    router.push(path);
    await _frame();
  }

  ScrollableState? get _verticalScroll {
    final elements = _all(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    if (elements.isEmpty) return null;
    final element = elements.first;
    if (element is StatefulElement && element.state is ScrollableState) {
      return element.state as ScrollableState;
    }
    return null;
  }

  Future<bool> _waitFor(String text, {int attempts = 120}) async {
    for (var i = 0; i < attempts; i++) {
      await _frame();
      if (_all((w) => _contains(w, text)).isNotEmpty) return true;
    }
    return false;
  }

  bool _contains(Widget w, String text) =>
      w is Text && (w.data?.contains(text) ?? false) ||
      w is SelectableText && (w.data?.contains(text) ?? false);

  /// 只滚动正式页面的滚动视图，不直接修改业务列表
  Future<void> _reveal(String text) async {
    for (var i = 0; i < 18; i++) {
      final found = _all((w) => _contains(w, text));
      if (found.isNotEmpty) {
        await Scrollable.ensureVisible(
          found.last,
          alignment: 0.2,
          duration: const Duration(milliseconds: 220),
        );
        await _settle();
        return;
      }
      final scroll = _verticalScroll;
      if (scroll == null || !scroll.position.hasContentDimensions) break;
      final position = scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + 320).clamp(0, position.maxScrollExtent),
      );
      await _frame();
    }
    throw StateError('没有找到可滚动到的内容：$text');
  }

  Future<void> _revealKey(Key key, {double alignment = 0.25}) async {
    for (var i = 0; i < 18; i++) {
      final found = _all((w) => w.key == key);
      if (found.isNotEmpty) {
        await Scrollable.ensureVisible(
          found.first,
          alignment: alignment,
          duration: const Duration(milliseconds: 220),
        );
        await _settle();
        return;
      }
      final scroll = _verticalScroll;
      if (scroll == null || !scroll.position.hasContentDimensions) break;
      final position = scroll.position;
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(
        (position.pixels + 320).clamp(0, position.maxScrollExtent),
      );
      await _frame();
    }
    throw StateError('没有找到可滚动到的控件：$key');
  }

  Future<void> _capture(
    String scene, {
    required String expect,
    required String target,
    required String note,
  }) async {
    await _settle();
    final present = _all((w) => _contains(w, expect)).isNotEmpty;
    checks.add({
      'scene': scene,
      'target': target,
      'expect': expect,
      'matches': present,
      'route': route,
      'viewport': [width, height],
      'scale': scale,
    });
    if (!present) throw StateError('页面反馈不符 $scene: $expect');
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final name =
        '${scene.padLeft(2, '0')}-${width.toInt()}x${height.toInt()}-s${scale.toStringAsFixed(1)}.png';
    await File(
      p.join(outputDirectory, name),
    ).writeAsBytes(data.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': name,
      'scene': scene,
      'target': target,
      'note': note,
      'route': route,
      'scroll': _verticalScroll?.position.pixels,
      'viewport': [width, height],
      'scale': scale,
    });
  }

  Future<void> _frame() async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _settle() async {
    for (var i = 0; i < 24; i++) {
      await _frame();
      if (i >= 5 &&
          !WidgetsBinding.instance.hasScheduledFrame &&
          PaintingBinding.instance.imageCache.pendingImageCount == 0) {
        return;
      }
    }
  }

  Future<void> _save() async {
    final target = File(p.join(outputDirectory, 'evidence.json'));
    await target.writeAsString(
      jsonEncode({
        'platform':
            'Windows flutter-tester 实际 Flutter 引擎；正式 YixingApp 路由、组件、SQLite 和文件服务',
        'font': 'Microsoft YaHei 本机字体注册为 Roboto',
        'dpr': 1,
        'data':
            'E07 每轮临时 SQLite、页面内生成图片和既有自制视频；不读取用户数据，不使用设计图或网络素材',
        'targets': [
          '01_授权引导页面.png',
          '02_首页.png',
          '03_记录中.png',
          '04_地点事件与详情.png',
          '05_过往旅程列表.png',
          '06_旅记时间轴.png',
          '07_轨迹图.png',
        ],
        'checks': checks,
        'captures': captures,
        'flutterErrors': errors,
      }),
    );
    sequence++;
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
                        'E07 自制隔离测试 · Windows 实际 Flutter 页面',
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
                          hasSeenOnboarding: !onboarding,
                          repository: fixture!.trips,
                          eventRepository: fixture!.events,
                          localRecordRepository: fixture!.records,
                          mediaRepository: fixture!.media,
                          imageImportService: fixture!.images,
                          videoImportService: fixture!.videos,
                          videoCoverCache: fixture!.videoCache,
                          thumbnailCache: fixture!.cache,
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

/// 页面内绘制简易风景，确保封面和媒体均为可追溯的自制素材
Future<Uint8List> _artBytes({
  required double width,
  required double height,
  required Color top,
  required Color bottom,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Offset.zero & Size(width, height);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [
        top,
        bottom,
      ]),
  );
  canvas.drawCircle(
    Offset(width * 0.76, height * 0.2),
    height * 0.1,
    Paint()..color = const Color(0xFFFFE3A8),
  );
  final hill = Path()
    ..moveTo(0, height * 0.62)
    ..quadraticBezierTo(width * 0.24, height * 0.4, width * 0.5, height * 0.62)
    ..quadraticBezierTo(width * 0.75, height * 0.8, width, height * 0.56)
    ..lineTo(width, height)
    ..lineTo(0, height)
    ..close();
  canvas.drawPath(hill, Paint()..color = const Color(0xFF2F6F61));
  canvas.drawRect(
    Rect.fromLTRB(0, height * 0.72, width, height),
    Paint()..color = const Color(0xFFB8DCE4),
  );
  for (var i = 0; i < 6; i++) {
    final y = height * (0.78 + i * 0.035);
    canvas.drawLine(
      Offset(width * (0.05 + i * 0.04), y),
      Offset(width * (0.65 + i * 0.05), y),
      Paint()
        ..color = const Color(0x66FFFFFF)
        ..strokeWidth = 3,
    );
  }
  final foreground = Path()
    ..moveTo(0, height * 0.92)
    ..lineTo(width * 0.26, height * 0.86)
    ..lineTo(width * 0.5, height * 0.94)
    ..lineTo(width, height * 0.88)
    ..lineTo(width, height)
    ..lineTo(0, height)
    ..close();
  canvas.drawPath(foreground, Paint()..color = const Color(0xFF1E4D45));
  final image = await recorder.endRecording().toImage(
    width.toInt(),
    height.toInt(),
  );
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  return data.buffer.asUint8List();
}

Future<File> _paint(
  E07Fixture f,
  String id, {
  required Color top,
  required Color bottom,
  bool portrait = false,
}) async {
  final bytes = await _artBytes(
    width: portrait ? 600 : 960,
    height: portrait ? 800 : 640,
    top: top,
    bottom: bottom,
  );
  final file = File(p.join(f.root.path, 'media', 'images', '$id.png'));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
  return file;
}

Future<File> _image(
  E07Fixture f,
  String id,
  String tripId,
  String eventId,
  int order, {
  required Color top,
  required Color bottom,
  bool portrait = false,
}) async {
  final file = await _paint(
    f,
    id,
    top: top,
    bottom: bottom,
    portrait: portrait,
  );
  await f.image(
    id,
    tripId: tripId,
    eventId: eventId,
    sortOrder: order,
    shared: file,
  );
  return file;
}

Future<void> _seedHistory(E07Fixture f) async {
  const trip = 'trip-e07-west-lake';
  const eventA = 'event-e07-louwailou';
  const eventB = 'event-e07-duanqiao';
  const eventC = 'event-e07-in77';
  const eventD = 'event-e07-arabica';

  // 视频封面只接受不超过 384 像素的图片，使用页面生成的 320 像素封面
  final videoCover = await _artBytes(
    width: 320,
    height: 220,
    top: const Color(0xFF6C8FA6),
    bottom: const Color(0xFFE5D9C1),
  );
  f.videoPlatform.coverAction = (_, _) async => videoCover;

  await f.trip(
    trip,
    status: TripStatus.ended,
    title: '测试数据 · 西湖漫步',
    city: '杭州',
    startedAt: 1792198800000,
    endedAt: 1792229520000,
  );
  await f.event(
    eventA,
    tripId: trip,
    name: '楼外楼（西湖店）',
    arrivedAt: 1792218000000,
    departedAt: 1792220700000,
    memo: '窗边能看到湖景，东坡肉和西湖醋鱼很正宗。饭点人多，建议提前一点来。',
  );
  await f.database.connection.update(
    'place_event',
    {
      'category': 'FOOD',
      'review': '环境很好，靠窗位置能直接看到湖景。推荐东坡肉和西湖醋鱼，味道很正宗，就是饭点人多需要排队，建议提前一点来。',
      'latitude': 30.2531,
      'longitude': 120.1402,
    },
    where: 'id = ?',
    whereArgs: [eventA],
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000001',
    trip,
    eventA,
    0,
    top: const Color(0xFF789AB0),
    bottom: const Color(0xFFE8D6B8),
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000002',
    trip,
    eventA,
    1,
    top: const Color(0xFFB08363),
    bottom: const Color(0xFFF2D9B8),
    portrait: true,
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000003',
    trip,
    eventA,
    2,
    top: const Color(0xFF8BA98B),
    bottom: const Color(0xFFDCE8D2),
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000004',
    trip,
    eventA,
    3,
    top: const Color(0xFFA8B7C7),
    bottom: const Color(0xFFE7EEF3),
  );
  await f.video(
    '10000000-0000-4000-8000-000000000005',
    tripId: trip,
    eventId: eventA,
    sortOrder: 4,
  );

  await f.event(
    eventB,
    tripId: trip,
    name: '断桥残雪',
    arrivedAt: 1792221600000,
    departedAt: 1792223520000,
    memo: '傍晚的湖风很舒服，桥上人不多。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'SIGHT'},
    where: 'id = ?',
    whereArgs: [eventB],
  );
  await f.video(
    '10000000-0000-4000-8000-000000000006',
    tripId: trip,
    eventId: eventB,
    sortOrder: 0,
  );

  await f.event(
    eventC,
    tripId: trip,
    name: '湖滨银泰 in77',
    arrivedAt: 1792224600000,
    departedAt: 1792226880000,
    memo: '在商场里避雨，顺便吃了个晚饭。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'OTHER'},
    where: 'id = ?',
    whereArgs: [eventC],
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000007',
    trip,
    eventC,
    0,
    top: const Color(0xFF8E8AA6),
    bottom: const Color(0xFFE7DCEF),
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000008',
    trip,
    eventC,
    1,
    top: const Color(0xFFA77464),
    bottom: const Color(0xFFF4DCCF),
  );

  await f.event(
    eventD,
    tripId: trip,
    name: '%Arabica 咖啡（湖滨店）',
    arrivedAt: 1792227900000,
    departedAt: 1792229520000,
    memo: '傍晚的湖风很舒服，点了一杯拿铁在户外座位坐了一会儿。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'FOOD'},
    where: 'id = ?',
    whereArgs: [eventD],
  );
  await f.cover(trip, '10000000-0000-4000-8000-000000000001');

  const trip2 = 'trip-e07-wulin';
  await f.trip(
    trip2,
    status: TripStatus.ended,
    title: '测试数据 · 武林商圈购物',
    city: '杭州',
    startedAt: 1792112400000,
    endedAt: 1792139400000,
  );
  await f.event(
    'event-e07-wulin',
    tripId: trip2,
    name: '测试数据 · 武林广场',
    arrivedAt: 1792135800000,
    departedAt: 1792139400000,
    memo: '测试数据：商场与街区步行记录。',
  );
  await _image(
    f,
    '10000000-0000-4000-8000-000000000009',
    trip2,
    'event-e07-wulin',
    0,
    top: const Color(0xFF4C6E91),
    bottom: const Color(0xFFD8E6F1),
  );
  await f.video(
    '10000000-0000-4000-8000-00000000000a',
    tripId: trip2,
    eventId: 'event-e07-wulin',
    sortOrder: 1,
  );
  await f.cover(trip2, '10000000-0000-4000-8000-000000000009');

  const trip3 = 'trip-e07-chengdu';
  await f.trip(
    trip3,
    status: TripStatus.ended,
    title: '测试数据 · 宽窄巷子一日',
    city: '成都',
    startedAt: 1791939600000,
    endedAt: 1791957600000,
  );
  await f.event(
    'event-e07-chengdu',
    tripId: trip3,
    name: '测试数据 · 宽窄巷子',
    arrivedAt: 1791946800000,
    departedAt: 1791957600000,
    memo: '测试数据：巷子里的步行记录。',
  );
  await _image(
    f,
    '10000000-0000-4000-8000-00000000000b',
    trip3,
    'event-e07-chengdu',
    0,
    top: const Color(0xFF7E8C5A),
    bottom: const Color(0xFFE7E7C8),
  );
  await _image(
    f,
    '10000000-0000-4000-8000-00000000000c',
    trip3,
    'event-e07-chengdu',
    1,
    top: const Color(0xFFB07C6B),
    bottom: const Color(0xFFF0DED4),
    portrait: true,
  );
  await f.cover(trip3, '10000000-0000-4000-8000-00000000000b');
}

Future<void> _seedActive(E07Fixture f) async {
  const trip = 'trip-e07-active';
  const eventA = 'event-e07-active-a';
  const eventB = 'event-e07-active-b';

  await f.trip(
    trip,
    status: TripStatus.active,
    title: '测试数据 · 西溪湿地散步',
    city: '杭州',
    startedAt: 1792458000000,
  );
  await f.event(
    eventA,
    tripId: trip,
    name: '西溪湿地北门',
    arrivedAt: 1792458000000,
    departedAt: 1792463400000,
    memo: '测试数据：从北门进入，沿水边步行。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'SIGHT'},
    where: 'id = ?',
    whereArgs: [eventA],
  );
  await _image(
    f,
    '20000000-0000-4000-8000-000000000001',
    trip,
    eventA,
    0,
    top: const Color(0xFF6F93A8),
    bottom: const Color(0xFFE2E9D8),
  );
  await _image(
    f,
    '20000000-0000-4000-8000-000000000002',
    trip,
    eventA,
    1,
    top: const Color(0xFF86A36E),
    bottom: const Color(0xFFE9E6C8),
  );
  await f.video(
    '20000000-0000-4000-8000-000000000003',
    tripId: trip,
    eventId: eventA,
    sortOrder: 2,
  );

  await f.event(
    eventB,
    tripId: trip,
    name: '河渚街茶室',
    arrivedAt: 1792463400000,
    memo: '测试数据：在茶室休息。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'FOOD'},
    where: 'id = ?',
    whereArgs: [eventB],
  );
  await _image(
    f,
    '20000000-0000-4000-8000-000000000004',
    trip,
    eventB,
    0,
    top: const Color(0xFF9B7A61),
    bottom: const Color(0xFFF0DDC8),
  );

  await f.event(
    'event-e07-active-c',
    tripId: trip,
    name: '西溪湿地东门',
    arrivedAt: 1792467600000,
    memo: '测试数据：从东门离开。',
  );
  await f.database.connection.update(
    'place_event',
    {'category': 'SIGHT'},
    where: 'id = ?',
    whereArgs: ['event-e07-active-c'],
  );
}
