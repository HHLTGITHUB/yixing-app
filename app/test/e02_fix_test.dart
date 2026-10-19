import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_import_exception.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'support/e02_fixture.dart';
import 'e02_page_test.dart' show settle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  for (final response in ['success', 'error', 'same-date']) {
    testWidgets('返回概览 $response 不覆盖主动日期及新滚动位置', (tester) async {
      final f = (await tester.runAsync(() => E02Fixture.open(eventCount: 30)))!;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(f.dispose);
      });
      final delayed = _DelayedDatabase(f.database.connection);
      await tester.pumpWidget(
        YixingApp(
          repository: TripRepository(delayed),
          eventRepository: PlaceEventRepository(f.database.connection),
          localRecordRepository: LocalRecordRepository(f.database.connection),
          mediaRepository: f.media,
          thumbnailCache: f.cache,
          imageImportService: f.importer(),
          hasSeenOnboarding: true,
        ),
      );
      await settle(tester);
      final router =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
              as GoRouter;
      router.go('/journeys/trip-a/journal');
      await settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, '2026-05-01'));
      await settle(tester);
      final scroll = find.descendant(
        of: find.byKey(const Key('journal-event-list')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('测试数据 · 湖畔第10站'),
        500,
        scrollable: scroll,
      );
      // E04 封面头部改变有效视口，等待最终布局再进入地点详情
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scroll).position.pixels,
        greaterThan(1000),
      );
      await tester.tap(find.text('测试数据 · 湖畔第10站'));
      await settle(tester);
      delayed.nextRead = Completer<void>();
      delayed.fail = response == 'error';
      await tester.tap(find.byTooltip('返回'));
      await settle(tester);
      final selected = response == 'same-date' ? '2026-05-01' : '2026-05-02';
      await tester.tap(find.widgetWithText(ChoiceChip, selected));
      await settle(tester);
      final before = tester.state<ScrollableState>(scroll).position.pixels;
      delayed.nextRead!.complete();
      await settle(tester);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, selected))
            .selected,
        isTrue,
      );
      expect(
        tester.state<ScrollableState>(scroll).position.pixels,
        closeTo(before, 1),
      );
      expect(find.text('地点时间线暂时没有读取成功'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test('最后一个需求释放才撤销任务，共享请求和重复释放安全', () async {
    final f = await E02Fixture.open();
    final cache = _BlockedCache(f.root);
    final media = [for (var i = 0; i < 4; i++) await f.add('lease-$i')];
    final running = [cache.get(media[0]), cache.get(media[1])];
    await _waitStarted(cache);
    final first = cache.requestThumbnail(media[2]);
    final second = cache.requestThumbnail(media[2]);
    expect(identical(first.future, second.future), isTrue);
    first.release();
    first.release();
    cache.release.complete();
    await Future.wait(running);
    await second.future;
    expect(cache.started.where((e) => e.path == media[2].localPath).length, 1);
    second.release();
    await f.dispose();
  });

  test('取消后立即重新请求同一媒体可成功，旧取消不移除新请求', () async {
    final f = await E02Fixture.open();
    final cache = _BlockedCache(f.root);
    final media = [for (var i = 0; i < 3; i++) await f.add('rejoin-$i')];
    final running = [cache.get(media[0]), cache.get(media[1])];
    await _waitStarted(cache);
    final old = cache.requestThumbnail(media[2]);
    old.release();
    await expectLater(old.future, throwsA(_cancelled));
    final replacement = cache.requestThumbnail(media[2]);
    cache.release.complete();
    await Future.wait(running);
    final saved = await replacement.future;
    expect(await File(saved.path).exists(), isTrue);
    replacement.release();
    await f.dispose();
  });

  test('预览优先于当前缩略图，当前缩略图优先于后台读取', () async {
    final f = await E02Fixture.open();
    final cache = _BlockedCache(f.root);
    final media = [for (var i = 0; i < 5; i++) await f.add('priority-$i')];
    final running = [cache.get(media[0]), cache.get(media[1])];
    await _waitStarted(cache);
    final background = cache.get(media[2]);
    final visible = cache.requestThumbnail(media[3]);
    final preview = cache.loadPreview(media[4]);
    cache.release.complete();
    await Future.wait(running);
    (await preview).dispose();
    await visible.future;
    await background;
    expect(cache.started.take(4).map((e) => e.path), [
      media[0].localPath,
      media[1].localPath,
      media[4].localPath,
      media[3].localPath,
    ]);
    expect(cache.maximum, 2);
    visible.release();
    await f.dispose();
  });

  test('排队预览释放不进入解码，运行中预览释放后像素被处置', () async {
    final f = await E02Fixture.open();
    final cache = _BlockedCache(f.root);
    final media = [for (var i = 0; i < 3; i++) await f.add('preview-$i')];
    final running = [cache.get(media[0]), cache.get(media[1])];
    await _waitStarted(cache);
    final request = cache.requestPreview(media[2]);
    request.release();
    await expectLater(request.future, throwsA(_cancelled));
    cache.release.complete();
    await Future.wait(running);
    expect(cache.started.where((e) => e.edge == 1920), isEmpty);
    final late = _BlockedCache(f.root);
    final active = late.requestPreview(media[2]);
    await _waitStarted(late, 1);
    active.release();
    late.release.complete();
    await expectLater(active.future, throwsA(_cancelled));
    expect(late.images.single.debugDisposed, isTrue);
    await f.dispose();
  });

  test('运行中生成重新被需要时复用原任务，不重复解码', () async {
    final f = await E02Fixture.open();
    final cache = _BlockedCache(f.root);
    final media = await f.add('active-rejoin');
    final old = cache.requestThumbnail(media);
    await _waitStarted(cache, 1);
    old.release();
    final current = cache.requestThumbnail(media);
    expect(identical(old.future, current.future), isTrue);
    cache.release.complete();
    await current.future;
    expect(cache.started.length, 1);
    current.release();
    await f.dispose();
  });

  testWidgets('切换目标撤销旧排队任务，组件销毁不继续生成', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final cache = _BlockedCache(f.root);
    final media = (await tester.runAsync(
      () async => [for (var i = 0; i < 4; i++) await f.add('target-$i')],
    ))!;
    final running = [cache.get(media[0]), cache.get(media[1])];
    await tester.runAsync(() => _waitStartedWidget(tester, cache));
    Widget tile(int index) => MaterialApp(
      home: SizedBox.square(
        dimension: 100,
        child: PhotoThumbnail(
          key: const Key('same'),
          media: media[index],
          cache: cache,
        ),
      ),
    );
    await tester.pumpWidget(tile(2));
    await tester.pumpWidget(tile(3));
    cache.release.complete();
    await settle(tester);
    await Future.wait(running);
    expect(cache.started.where((e) => e.path == media[2].localPath), isEmpty);
    expect(cache.started.where((e) => e.path == media[3].localPath).length, 1);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
    await tester.runAsync(f.dispose);
    expect(tester.takeException(), isNull);
  });

  testWidgets('路由覆盖时撤销后台照片区任务，返回重新读取', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final cache = _BlockedCache(f.root);
    final media = (await tester.runAsync(
      () async => [for (var i = 0; i < 8; i++) await f.add('route-$i')],
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(body: Text('测试覆盖页')),
                    ),
                  ),
                  child: const Text('覆盖照片区'),
                ),
                Wrap(
                  children: [
                    for (final photo in media)
                      SizedBox.square(
                        dimension: 90,
                        child: PhotoThumbnail(media: photo, cache: cache),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => _waitStartedWidget(tester, cache));
    await tester.tap(find.text('覆盖照片区'));
    await tester.pumpAndSettle();
    cache.release.complete();
    await settle(tester);
    expect(cache.started.length, 2);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(cache.started.length, greaterThan(2));
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
    await tester.runAsync(f.dispose);
    expect(tester.takeException(), isNull);
  });

  test('缓存缺少 IEND 重建，公开解码仍保持像素容错对照', () async {
    final f = await E02Fixture.open();
    final media = await f.add('iend');
    final cache = f.cache;
    final file = File((await cache.get(media)).path);
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(bytes.sublist(0, bytes.length - 12));
    final decoded = await cache.decodeFile(file.path, 384);
    decoded.dispose();
    await cache.get(media);
    expect(await file.readAsBytes(), bytes);
    expect(await File(media.localPath).exists(), isTrue);
    await f.dispose();
  });

  testWidgets('后台目标变化后返回不复用上一张已显示像素', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final media = (await tester.runAsync(
      () async => [await f.add('hidden-a'), await f.add('hidden-b')],
    ))!;
    final cache = _BlockedCache(f.root);
    cache.release.complete();
    final selected = ValueNotifier(media[0]);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(body: Text('测试覆盖页')),
                    ),
                  ),
                  child: const Text('覆盖已显示照片'),
                ),
                ValueListenableBuilder(
                  valueListenable: selected,
                  builder: (_, photo, _) => SizedBox.square(
                    dimension: 120,
                    child: PhotoThumbnail(
                      key: const Key('retained-photo'),
                      media: photo,
                      cache: cache,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    await tester.tap(find.text('覆盖已显示照片'));
    await tester.pumpAndSettle();
    selected.value = media[1];
    await tester.pump();
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      cache.started.any((entry) => entry.path == media[1].localPath),
      isTrue,
    );
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
    selected.dispose();
    await tester.runAsync(f.dispose);
    expect(tester.takeException(), isNull);
  });
}

Matcher get _cancelled => isA<ImageImportException>().having(
  (e) => e.code,
  'code',
  'request_cancelled',
);
Future<void> _waitStarted(_BlockedCache cache, [int count = 2]) async {
  for (var i = 0; i < 100 && cache.started.length < count; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(cache.started.length, count);
}

Future<void> _waitStartedWidget(
  WidgetTester tester,
  _BlockedCache cache,
) async {
  for (var i = 0; i < 100 && cache.started.length < 2; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(cache.started.length, 2);
}

class _BlockedCache extends ThumbnailCache {
  _BlockedCache(Directory root)
    : super(
        directoryProvider: () async => Directory('${root.path}/fix-blocked'),
      );
  final release = Completer<void>();
  final started = <({String path, int edge})>[];
  final images = <ui.Image>[];
  int active = 0, maximum = 0;
  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    started.add((path: path, edge: edge));
    active++;
    if (active > maximum) maximum = active;
    await release.future;
    try {
      final image = await super.decodeFile(path, edge);
      images.add(image);
      return image;
    } finally {
      active--;
    }
  }
}

class _DelayedDatabase implements Database {
  _DelayedDatabase(this.inner);
  final Database inner;
  Completer<void>? nextRead;
  bool fail = false;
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
    final gate = table == 'trip' && where == 'id = ? AND deleted_at IS NULL'
        ? nextRead
        : null;
    if (gate != null) {
      await gate.future;
      if (fail) throw StateError('测试迟到读取失败');
    }
    return inner.query(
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
  Future<T> transaction<T>(
    Future<T> Function(Transaction) action, {
    bool? exclusive,
  }) => inner.transaction(action, exclusive: exclusive);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
