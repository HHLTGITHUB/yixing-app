// E04 Windows 实际 Flutter 引擎页面，全部为独立测试库与自制照片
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
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';

import 'e02_fixture.dart';

const captureDirectory = String.fromEnvironment(
  'E04_CAPTURE_DIR',
  defaultValue: 'D:/yixing-app/docs/qa/E04/windows',
);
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
  final key = GlobalKey();
  E02Fixture? fixture;
  _PreviewReads? reads;
  final captures = <Map<String, Object?>>[], errors = <String>[];
  final returns = <Map<String, Object?>>[];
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
      final now = DateTime.now().toUtc();
      await f.database.connection.update(
        'trip',
        {
          'title': '测试数据 · 湖畔散步',
          'started_at': now
              .subtract(const Duration(hours: 3))
              .millisecondsSinceEpoch,
          'ended_at': now.millisecondsSinceEpoch,
          'updated_at': now.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: ['trip-a'],
      );
      await f.database.connection.update(
        'trip',
        {'title': '测试数据 · 山间小路'},
        where: 'id = ?',
        whereArgs: ['trip-b'],
      );
      // 当前月份筛选样例的地点同时移动到该测试旅程内，避免图示时间自相矛盾
      for (var i = 0; i < 2; i++) {
        await f.database.connection.update(
          'place_event',
          {
            'arrived_at': now
                .subtract(Duration(minutes: 150 - i * 70))
                .millisecondsSinceEpoch,
            'departed_at': now
                .subtract(Duration(minutes: 120 - i * 70))
                .millisecondsSinceEpoch,
            'updated_at': now.millisecondsSinceEpoch,
            'memo': i == 0 ? '测试数据：沿湖慢走，记录这一段旅程。' : null,
          },
          where: 'id = ?',
          whereArgs: ['event-$i'],
        );
      }
      final a = await f.add('e04-cover-a'), b = await f.add('e04-cover-b');
      for (var i = 0; i < 65; i++) {
        final stamp = now
            .subtract(Duration(days: i + 1))
            .millisecondsSinceEpoch;
        await f.database.connection.insert('trip', {
          'id': 'e04-trip-${i.toString().padLeft(3, '0')}',
          'title': i == 64 ? '测试数据 · 最早保存的码头行' : '测试数据 · 第${i + 1}次周末漫步',
          'status': 'ENDED',
          'time_zone': 'Asia/Shanghai',
          'started_at': stamp,
          'ended_at': stamp + 3600000,
          'updated_at': stamp,
        });
      }
      await f.database.connection.insert('place_event', {
        'id': 'e04-old-place',
        'trip_id': 'e04-trip-064',
        'place_name': '测试数据 · 特殊码头',
        'category': 'SIGHT',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': now
            .subtract(const Duration(days: 65))
            .add(const Duration(minutes: 20))
            .millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
      });
      await TripRepository(f.database.connection).setCity('trip-b', '上海');
      await TripRepository(f.database.connection).setCity('e04-trip-010', '成都');
      reads = _PreviewReads(f.database.connection);
      setState(() => fixture = f);
      await _frame();
      for (final setting in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        setState(() {
          width = setting.$1;
          height = setting.$2;
          scale = setting.$3;
        });
        final suffix = '${width.toInt()}-${height.toInt()}-$scale';
        router.go('/journeys');
        await _frame();
        await _capture('home-neutral-$suffix');
        reads!.hold = Completer<void>();
        router.go('/journey-list');
        await _frame();
        await _capture('history-loading-$suffix');
        reads!.hold!.complete();
        reads!.hold = null;
        await _frame();
        await _capture('history-data-$suffix');
        _scroll(380);
        await _frame();
        await _capture('history-card-$suffix');
        (_find((w) => w.key == const ValueKey('edit-city-trip-a')).widget
                as TextButton)
            .onPressed!();
        await _frame();
        final cityField =
            _find((w) => w.key == const Key('trip-city-field')).widget
                as TextField;
        cityField.controller!.text = '杭州';
        await _frame();
        await _capture('city-editor-$suffix');
        (_find(
                  (w) =>
                      w is FilledButton &&
                      w.child is Text &&
                      (w.child as Text).data == '保存城市',
                ).widget
                as FilledButton)
            .onPressed!();
        await _frame();
        await _capture('city-marked-$suffix');
        _button('选择封面').onPressed!();
        await _frame();
        await _capture('cover-choice-$suffix');
        (_find(
                  (w) => w.key == const ValueKey('choose-cover-e04-cover-a'),
                ).widget
                as TextButton)
            .onPressed!();
        await _frame();
        await _capture('history-cover-selected-$suffix');
        router.go('/journeys/trip-a/journal');
        await _frame();
        await _capture('journal-cover-$suffix');
        router.go('/journeys');
        await _frame();
        _scroll(420);
        await _frame();
        await _capture('home-cover-$suffix');
        router.go('/journey-list');
        await _frame();
        _search(' 特殊码头 ');
        await _frame();
        await _capture('search-oldest-$suffix');
        _search('不存在的测试词');
        await _frame();
        await _capture('search-no-results-$suffix');
        _search('上海');
        await _frame();
        await _capture('search-saved-city-$suffix');
        _button('清空全部条件').onPressed!();
        await _frame();
        _city(null, unmarked: true);
        await _frame();
        await _capture('unmarked-city-$suffix');
        _button('清空全部条件').onPressed!();
        await _frame();
        _search('湖畔');
        _chip('本月').onSelected!(true);
        _city('杭州');
        await _frame();
        await _capture('time-search-combined-$suffix');
        _scroll(300);
        await _frame();
        await _capture('time-search-card-$suffix');
        _scroll(0);
        await _frame();
        _button('清空全部条件').onPressed!();
        await _frame();
        for (var i = 0; i < 4; i++) {
          _scroll(double.infinity);
          await _frame();
        }
        await _capture('pagination-first-end-$suffix');
        reads!.failNext = true;
        _button('加载更多旅程').onPressed!();
        await _frame();
        await _capture('pagination-error-$suffix');
        _button('重试加载更多').onPressed!();
        await _frame();
        await _capture('pagination-loaded-$suffix');
        final action =
            _all(
                  (w) =>
                      w is TextButton && w.key.toString().contains('-timeline'),
                ).first.widget
                as TextButton;
        final before = _position().pixels;
        action.onPressed!();
        await _frame();
        await _capture('return-target-$suffix');
        router.pop();
        await _frame();
        final after = _position().pixels;
        returns.add({
          'viewport': suffix,
          'before': before,
          'after': after,
          'matches': (before - after).abs() < 1,
        });
        await _capture('return-refreshed-$suffix');
        _scroll(0);
        await _frame();
        reads!.failNext = true;
        await (_find((w) => w is RefreshIndicator).widget as RefreshIndicator)
            .onRefresh();
        await _frame();
        _scroll(150);
        await _frame();
        await _capture('read-error-$suffix');
        _button('重新读取').onPressed!();
        await _frame();
        await _capture('read-retried-$suffix');
        await TripRepository(
          f.database.connection,
        ).history.setCover('trip-a', b.id);
        await f.database.connection.update(
          'media',
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: [b.id],
        );
        router.go('/journeys');
        await _frame();
        router.go('/journey-list');
        await _frame();
        _scroll(260);
        await _frame();
        await _capture('cover-invalid-$suffix');
        await f.database.connection.update(
          'media',
          {'deleted_at': null},
          where: 'id = ?',
          whereArgs: [b.id],
        );
        await TripRepository(
          f.database.connection,
        ).history.setCover('trip-a', a.id);
        final missing = await f.add('e04-missing-${width.toInt()}');
        await TripRepository(
          f.database.connection,
        ).history.setCover('trip-a', missing.id);
        await File(missing.localPath).delete();
        router.go('/journeys');
        await _frame();
        router.go('/journey-list');
        await _frame();
        _scroll(260);
        await _frame();
        await _capture('cover-file-missing-$suffix');
        await TripRepository(
          f.database.connection,
        ).history.setCover('trip-a', null);
        await f.database.connection.update('trip', {'deleted_at': 1});
        router.go('/journeys');
        await _frame();
        router.go('/journey-list');
        await _frame();
        await _capture('history-empty-$suffix');
        await f.database.connection.update('trip', {'deleted_at': null});
        await TripRepository(f.database.connection).setCity('trip-a', null);
        router.go('/journeys');
        await _frame();
      }
      await File('$captureDirectory/evidence.json').writeAsString(
        jsonEncode({
          'platform': 'Windows flutter-tester 实际引擎，正式 YixingApp 路由',
          'dpr': 1,
          'font': '本机 Microsoft YaHei，以 Roboto 注册，不复制分发字体',
          'data': '67段测试旅程，4个测试事件，自制照片，无真实用户资料',
          'captures': captures,
          'returns': returns,
          'flutterErrors': errors,
          'city': '按主 Agent 确认契约手动标注，杭州/上海/成都均为隔离测试数据；时间筛选按各旅程时区',
        }),
      );
      setState(() => fixture = null);
      await _frame();
      await f.dispose();
      exit(
        errors.isEmpty && returns.every((e) => e['matches'] == true) ? 0 : 1,
      );
    } catch (error, stack) {
      debugPrint('E04_VISUAL_ERROR $error\n$stack');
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
  TextButton _button(String label) {
    bool containsLabel(Element element) {
      if (element.widget case Text(data: final text) when text == label) {
        return true;
      }
      var found = false;
      element.visitChildElements((child) {
        found |= containsLabel(child);
      });
      return found;
    }

    return _all((w) => w is TextButton).firstWhere(containsLabel).widget
        as TextButton;
  }

  ChoiceChip _chip(String label) =>
      _find((w) => w is ChoiceChip && (w.label as Text).data == label).widget
          as ChoiceChip;
  void _search(String value) {
    final field =
        _find((w) => w.key == const Key('history-search')).widget as TextField;
    field.controller!.text = value;
    field.onChanged!(value);
  }

  void _city(String? name, {bool unmarked = false}) {
    final dropdown =
        _find((w) => w.key == const Key('history-city-filter')).widget
            as DropdownButton<({String? city, bool unmarked})>;
    dropdown.onChanged!((city: name, unmarked: unmarked));
  }

  ScrollPosition _position() =>
      ((_find((w) => w is Scrollable && w.axisDirection == AxisDirection.down)
                      as StatefulElement)
                  .state
              as ScrollableState)
          .position;
  void _scroll(double offset) {
    final position = _position();
    position.jumpTo(offset.clamp(0, position.maxScrollExtent));
  }

  Future<void> _frame() async {
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 650));
    var quietFrames = 0;
    for (var i = 0; i < 80; i++) {
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (_all((w) => w is CircularProgressIndicator).isEmpty) {
        if (++quietFrames >= 3) break;
      } else {
        quietFrames = 0;
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  Future<void> _capture(String name) async {
    final photoStates = _all((w) => w is PhotoThumbnail)
        .map(
          (element) => {
            'id': (element.widget as PhotoThumbnail).media.id,
            'current': ModalRoute.of(element)?.isCurrent,
            'ticker': TickerMode.valuesOf(element).enabled,
          },
        )
        .toList();
    if (name.startsWith('journal-cover-') ||
        name.startsWith('home-cover-') ||
        name.startsWith('history-cover-selected-') ||
        name.startsWith('cover-choice-')) {
      final hasPixels = _all(
        (w) => w is RawImage && w.image != null,
      ).isNotEmpty;
      if (!hasPixels) throw StateError('封面像素尚未显示：$name $photoStates');
    }
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    await File(
      '$captureDirectory/$name.png',
    ).writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': '$name.png',
      'route':
          switch (router.routerDelegate.currentConfiguration.matches.last) {
            ImperativeRouteMatch match => match.matches.uri.toString(),
            _ => router.routerDelegate.currentConfiguration.uri.toString(),
          },
      'visiblePages':
          _all(
                (w) => [
                  'JourneysPage',
                  'JourneyListPage',
                  'PlaceTimelinePage',
                  'CoverSelectionPage',
                ].contains(w.runtimeType.toString()),
              )
              .where((element) => ModalRoute.of(element)?.isCurrent ?? true)
              .map((element) => element.widget.runtimeType.toString())
              .toList(),
      'photoStates': photoStates,
      'coverIds': _all((w) => w is JourneyCover)
          .map((element) => (element.widget as JourneyCover).item?.coverId)
          .toList(),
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
                        'E04 隔离测试 · Windows 实际 Flutter 页面',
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
                          repository: TripRepository(reads!),
                          eventRepository: PlaceEventRepository(
                            fixture!.database.connection,
                          ),
                          localRecordRepository: LocalRecordRepository(
                            fixture!.database.connection,
                          ),
                          mediaRepository: fixture!.media,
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

/// 只对下一次真实查询注入读取失败或延迟，截图中仍为生产页面状态
class _PreviewReads implements Database {
  _PreviewReads(this.database);
  @override
  final Database database;
  Completer<void>? hold;
  bool failNext = false;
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
  }) async {
    final gate = hold;
    if (gate != null) await gate.future;
    if (failNext) {
      failNext = false;
      throw StateError('E04 隔离测试：读取故障');
    }
    return database.query(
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
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => database.rawQuery(sql, arguments);
  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) => database.transaction(action, exclusive: exclusive);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
