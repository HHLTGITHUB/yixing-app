// 隔离截图入口：直接 flutter run，不调用 testWidgets，不打开用户的 yixing.db
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_detail_page.dart';
import 'package:yixing_app/features/journeys/domain/place_event.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // 无窗口引擎显式加载本机系统字体，不将字体文件复制到工程或分发
  final font = FontLoader('A02PreviewChinese');
  font.addFont(
    File('C:/Windows/Fonts/msyh.ttc').readAsBytes().then(ByteData.sublistView),
  );
  await font.load();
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
  GoRouter? _router;
  double _width = 390;
  double _scale = 1;
  String _scene = 'manual';
  final _clock = DateTime.utc(2026, 9, 30, 2);

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      for (final scene in [
        'manual',
        'starting',
        'recording',
        'paused',
        'interrupted',
        'status-error',
        'summary-error',
        'empty',
        'event-error',
        'ended',
        'unsupported',
        'long',
      ]) {
        await _load(scene, width: 390, scale: 1);
        await _capture('$scene-390-1.0');
        if (scene == 'recording') {
          await _scroll(offset: 390);
          await _capture('recording-events-390-1.0');
        }
        if ([
          'recording',
          'paused',
          'empty',
          'event-error',
          'ended',
          'long',
        ].contains(scene)) {
          await _scroll();
          await _capture('$scene-bottom-390-1.0');
        }
      }
      await _load('long', width: 360, scale: 1.3);
      await _capture('long-360-1.3');
      await _scroll();
      await _capture('long-bottom-360-1.3');
      debugPrint('A02_U2_CAPTURE_COMPLETE');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      exit(0);
    } catch (error, stack) {
      debugPrint('A02_U2_CAPTURE_FAILED $error\n$stack');
      exit(1);
    }
  }

  Future<void> _load(
    String scene, {
    required double width,
    required double scale,
  }) async {
    final previousDatabase = _database;
    final previousRouter = _router;
    setState(() {
      _database = null;
      _router = null;
    });
    await _frame();
    previousRouter?.dispose();
    await previousDatabase?.close();
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    final status = scene == 'paused'
        ? 'PAUSED'
        : scene == 'ended'
        ? 'ENDED'
        : 'ACTIVE';
    await db.connection.insert('trip', {
      'id': 'preview-trip',
      'title': scene == 'long'
          ? '测试数据 · 沿着城市河岸慢慢走到远处的老街再去看看山与湖的超长中文旅程名称'
          : '测试数据 · 西湖慢慢走',
      'status': status,
      'time_zone': 'Asia/Shanghai',
      'started_at': _clock
          .subtract(const Duration(days: 1))
          .millisecondsSinceEpoch,
      'ended_at': status == 'ENDED' ? _clock.millisecondsSinceEpoch : null,
      'updated_at': _clock.millisecondsSinceEpoch,
    });
    if (scene != 'empty') {
      for (var i = 0; i < 8; i++) {
        await db.connection.insert('place_event', {
          'id': 'preview-event-$i',
          'trip_id': 'preview-trip',
          'place_name': scene == 'long'
              ? '测试数据 · 山间湖边步行道尽头的旧街巷附近超长中文地点名称第$i站'
              : '测试数据 · ${i == 7
                    ? '湖畔小馆'
                    : i == 6
                    ? '河岸步道'
                    : '街巷第$i站'}',
          'category': i == 7 ? 'FOOD' : 'SIGHT',
          'source': 'MANUAL',
          'confirmation': 'CONFIRMED',
          'arrived_at': _clock
              .subtract(Duration(hours: 8 - i))
              .millisecondsSinceEpoch,
          'departed_at': i == 7
              ? null
              : _clock
                    .subtract(Duration(hours: 8 - i, minutes: -30))
                    .millisecondsSinceEpoch,
          'updated_at': _clock.millisecondsSinceEpoch,
        });
      }
    }
    if (!['manual', 'empty', 'event-error', 'long'].contains(scene)) {
      await db.connection.insert('tracking_session', {
        'trip_id': 'preview-trip',
        'enabled': 1,
        'state': scene == 'starting'
            ? 'STARTING'
            : status == 'ACTIVE'
            ? 'RECORDING'
            : status,
        'updated_at': _clock.millisecondsSinceEpoch,
      });
      await db.connection.insert('tracking_segment', {
        'id': 'preview-segment',
        'trip_id': 'preview-trip',
        'started_at': _clock
            .subtract(const Duration(hours: 1))
            .millisecondsSinceEpoch,
        'end_reason': null,
      });
      await db.connection.insert('track_point', {
        'id': 'preview-point',
        'trip_id': 'preview-trip',
        'segment_id': 'preview-segment',
        'recorded_at': _clock.millisecondsSinceEpoch,
        'latitude': 30.0,
        'longitude': 120.0,
        'accuracy_meters': 8.0,
      });
    }
    debugDefaultTargetPlatformOverride = scene == 'unsupported'
        ? TargetPlatform.windows
        : TargetPlatform.android;
    final events = _PreviewEvents(db.connection, scene);
    final tracking = _PreviewTracking(db.connection, db.path, scene);
    final router = GoRouter(
      initialLocation: '/journeys/preview-trip',
      routes: [
        GoRoute(
          path: '/journeys/:id',
          builder: (_, state) => JourneyDetailPage(
            repository: TripRepository(db.connection, clock: () => _clock),
            eventRepository: events,
            trackingRepository: tracking,
            tripId: state.pathParameters['id']!,
          ),
        ),
      ],
    );
    setState(() {
      _database = db;
      _router = router;
      _scene = scene;
      _width = width;
      _scale = scale;
    });
    await _frame();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await _frame();
  }

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  // 用同一正文控制器展示事件区和底部，取图始终来自运行页面
  Future<void> _scroll({double? offset}) async {
    ScrollController? controller;
    void visit(Element element) {
      if (element.widget case final ListView list) controller = list.controller;
      element.visitChildren(visit);
    }

    _captureKey.currentContext!.visitChildElements(visit);
    controller!.jumpTo(
      (offset ?? controller!.position.maxScrollExtent).clamp(
        0,
        controller!.position.maxScrollExtent,
      ),
    );
    await _frame();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }

  Future<void> _capture(String name) async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final bitmap = await boundary.toImage(pixelRatio: 1);
    final bytes = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    const directory = String.fromEnvironment(
      'A02_CAPTURE_DIR',
      defaultValue: 'D:/yixing-app/docs/qa/A02-U2/screenshots',
    );
    await Directory(directory).create(recursive: true);
    final file = File('$directory/$name.png');
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    debugPrint(
      'A02_U2_CAPTURE ${jsonEncode({
        'file': file.path,
        'scene': _scene,
        'size': [bitmap.width, bitmap.height],
        'scale': _scale,
        'platform': 'Windows flutter-tester run',
        'database': ':memory:',
        'service': '模拟预览状态',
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
        minHeight: 844,
        maxHeight: 844,
        child: SizedBox(
          width: _width,
          height: 844,
          child: RepaintBoundary(
            key: _captureKey,
            child: _router == null
                ? const ColoredBox(color: Colors.white)
                : MaterialApp.router(
                    key: ValueKey('$_scene-$_width-$_scale'),
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.light.copyWith(
                      textTheme: AppTheme.light.textTheme.apply(
                        fontFamily: 'A02PreviewChinese',
                      ),
                    ),
                    routerConfig: _router,
                    builder: (context, child) => MediaQuery(
                      data: MediaQueryData(
                        size: Size(_width, 844),
                        devicePixelRatio: 1,
                        padding: const EdgeInsets.only(top: 24, bottom: 34),
                        textScaler: TextScaler.linear(_scale),
                      ),
                      child: child!,
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}

/// 仅预览注入事件失败，其他读取仍来自隔离 SQLite
class _PreviewEvents extends PlaceEventRepository {
  _PreviewEvents(super.database, this.scene);
  final String scene;
  @override
  Future<({int total, List<PlaceEvent> recent})> overview(
    String tripId, {
    int limit = 5,
  }) {
    if (scene == 'event-error') throw const PlaceEventStorageException();
    return super.overview(tripId, limit: limit);
  }
}

/// 原生服务是否运行为明确标记的模拟数据，不调用高德或定位权限
class _PreviewTracking extends TrackingRepository {
  _PreviewTracking(this.db, String path, this.scene) : super(db, path);
  final Database db;
  final String scene;
  @override
  Future<TrackingSummary> summary(String tripId) async {
    if (scene == 'summary-error') throw StateError('测试数据 · 摘要故障');
    final points = (await db.rawQuery(
      'SELECT COUNT(*) AS count, MIN(recorded_at) AS first_at, MAX(recorded_at) AS last_at FROM track_point WHERE trip_id = ?',
      [tripId],
    )).single;
    final segments = Sqflite.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM tracking_segment WHERE trip_id = ?',
        [tripId],
      ),
    )!;
    final sessions = await db.query(
      'tracking_session',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      limit: 1,
    );
    final row = sessions.firstOrNull;
    return TrackingSummary(
      count: points['count'] as int,
      segments: segments,
      firstAt: points['first_at'] as int?,
      lastAt: points['last_at'] as int?,
      state: row?['state'] as String?,
      enabled: row?['enabled'] == 1,
      running: ['recording', 'starting'].contains(scene),
      statusError: scene == 'status-error' ? '测试数据 · 服务状态查询失败' : null,
      error: scene == 'interrupted' ? '测试数据 · 服务已消失' : null,
    );
  }
}
