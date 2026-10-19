// 仅供隔离截图 APK 的入口，不由 lib/main.dart 引用，不打开 yixing.db
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PreviewApp());
}

/// 独立 SQLite 内存库和固定时钟，用正式页面渲染而不是静态仿图
class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key});
  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<PreviewApp> {
  final _captureKey = GlobalKey();
  AppDatabase? _db;
  PreviewDatabase? _source;
  String _scene = 'empty';
  int _revision = 0;
  double _width = 390;
  double _scale = 1;
  final _clock = DateTime(2026, 9, 26, 12);

  @override
  void initState() {
    super.initState();
    _load('empty');
  }

  Future<void> _load(String scene) async {
    final previous = _db;
    setState(() {
      _db = null;
      _source = null;
    });
    await previous?.close();
    final db = await AppDatabase.open(path: inMemoryDatabasePath);
    // 所有标题显式标注测试数据，不向用户库写入样例
    if (!['empty', 'loading', 'error'].contains(scene)) {
      await _seedTrip(
        db,
        'history1',
        '测试数据 · 西湖漫步',
        'ENDED',
        DateTime(2026, 9, 25, 14, 20),
        192,
      );
      await _seedTrip(
        db,
        'history2',
        '测试数据 · 街巷散步',
        'ENDED',
        DateTime(2026, 9, 24, 10, 5),
        155,
      );
      for (var i = 0; i < 3; i++) {
        await db.connection.insert('place_event', {
          'id': 'test-event$i',
          'trip_id': i < 2 ? 'history1' : 'history2',
          'place_name': '测试数据 · 地点$i',
          'category': 'SIGHT',
          'source': 'MANUAL',
          'confirmation': 'CONFIRMED',
          'arrived_at': DateTime(2026, 9, 25, 15, i).millisecondsSinceEpoch,
          'updated_at': _clock.millisecondsSinceEpoch,
        });
      }
    }
    if (['active', 'paused', 'conflict'].contains(scene)) {
      await _seedTrip(
        db,
        'current',
        scene == 'paused'
            ? '测试数据 · 沿着城市河岸慢慢走到远处的老街再去看看山与湖的超长中文旅程名称'
            : '测试数据 · 周末出发去走走',
        scene == 'paused' ? 'PAUSED' : 'ACTIVE',
        DateTime(2026, 9, 26, 9),
        null,
      );
    }
    if (scene == 'conflict') {
      await db.connection.execute('DROP TRIGGER trip_single_open_insert');
      await db.connection.execute('DROP INDEX idx_trip_single_open');
      await _seedTrip(
        db,
        'legacy',
        '测试数据 · 旧旅程待确认',
        'PAUSED',
        DateTime(2026, 9, 23, 9),
        null,
      );
    }
    if (!mounted) {
      await db.close();
      return;
    }
    setState(() {
      _scene = scene;
      _db = db;
      _source = PreviewDatabase(db.connection, scene);
      _revision++;
    });
  }

  Future<void> _seedTrip(
    AppDatabase db,
    String id,
    String title,
    String status,
    DateTime start,
    int? minutes,
  ) => db.connection.insert('trip', {
    'id': id,
    'title': title,
    'status': status,
    'time_zone': 'Asia/Shanghai',
    'started_at': start.toUtc().millisecondsSinceEpoch,
    'ended_at': minutes == null
        ? null
        : start.add(Duration(minutes: minutes)).toUtc().millisecondsSinceEpoch,
    'updated_at': _clock.toUtc().millisecondsSinceEpoch,
  });

  Future<void> _capture() async {
    final boundary =
        _captureKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(
      '${Directory.systemTemp.path}/a02_${_scene}_${_width.toInt()}_$_scale.png',
    );
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    debugPrint('A02_CAPTURE ${file.path} ${image.width}x${image.height}');
    image.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    // 宿主不创建额外 Navigator，生产对话框留在应用视口内
    builder: (context, child) => Scaffold(
      backgroundColor: const Color(0xFFE5E7EB),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 46,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('测试数据  '),
                  IconButton(
                    onPressed: _capture,
                    icon: const Icon(Icons.camera_alt_outlined),
                  ),
                  TextButton(
                    onPressed: () {
                      const scenes = [
                        'empty',
                        'history',
                        'active',
                        'paused',
                        'conflict',
                        'loading',
                        'error',
                      ];
                      _load(
                        scenes[(scenes.indexOf(_scene) + 1) % scenes.length],
                      );
                    },
                    child: SizedBox(width: 76, child: Text('$_scene ›')),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _width = _width == 390 ? 360 : 390;
                      _scale = _width == 360 ? 1.3 : 1;
                    }),
                    child: Text('${_width.toInt()} / $_scale'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: _width,
                    height: 844,
                    child: _db == null
                        ? const ColoredBox(color: Colors.white)
                        : MediaQuery(
                            data: MediaQueryData(
                              size: Size(_width, 844),
                              devicePixelRatio: 1,
                              padding: const EdgeInsets.only(
                                top: 24,
                                bottom: 24,
                              ),
                              textScaler: TextScaler.linear(_scale),
                            ),
                            child: RepaintBoundary(
                              key: _captureKey,
                              child: YixingApp(
                                hasSeenOnboarding: true,
                                key: ValueKey(_revision),
                                repository: TripRepository(
                                  _source!,
                                  clock: () => _clock,
                                ),
                                eventRepository: PlaceEventRepository(
                                  _source!,
                                  clock: () => _clock,
                                ),
                                localRecordRepository: LocalRecordRepository(
                                  _source!,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 截图只在聚合读取处注入可恢复故障或等待，其他操作仍使用 SQLite
class PreviewDatabase implements Database {
  PreviewDatabase(this.database, this.scene);
  @override
  final Database database;
  final String scene;
  bool _failed = false;
  final _wait = Completer<void>();

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    if (scene == 'loading' && sql.contains('weekly_trips')) await _wait.future;
    if (scene == 'error' && !_failed && sql.contains('weekly_trips')) {
      _failed = true;
      throw StateError('隔离测试故障');
    }
    return database.rawQuery(sql, arguments);
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) => database.query(
    table,
    distinct: distinct,
    columns: columns,
    where: where,
    whereArgs: whereArgs,
    groupBy: groupBy,
    having: having,
    orderBy: orderBy,
    limit: limit,
    offset: offset,
  );
  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool? exclusive,
  }) => database.transaction(action, exclusive: exclusive);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
