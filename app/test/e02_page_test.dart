import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/media/domain/image_import_exception.dart';
import 'package:yixing_app/features/media/presentation/photo_order_page.dart';
import 'package:yixing_app/features/media/presentation/photo_preview_page.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'support/e02_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  late E02Fixture f;
  Future<void> seed(WidgetTester tester, {int eventCount = 3}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    f = (await tester.runAsync(() => E02Fixture.open(eventCount: eventCount)))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      await tester.runAsync(f.dispose);
    });
  }

  testWidgets('稳定 mediaId 初始位置、切换、真实总数、缩放重置与返回', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await f.add('a');
      await f.add('b');
      await f.add('c');
      await f.add('foreign', tripId: 'trip-b', eventId: 'event-2');
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PhotoPreviewPage(
                    tripId: 'trip-a',
                    eventId: 'event-0',
                    mediaId: 'b',
                    repository: f.media,
                    cache: f.cache,
                  ),
                ),
              ),
              child: const Text('打开预览'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开预览'));
    await settle(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-b')), findsOneWidget);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer),
    );
    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 2);
    await tester.tap(find.text('适应屏幕'));
    await tester.pump();
    expect(viewer.transformationController!.value.getMaxScaleOnAxis(), 1);
    await tester.tap(find.byKey(const Key('photo-next')));
    await settle(tester);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('preview-c')), findsOneWidget);
    await tester.tap(find.byKey(const Key('photo-previous')));
    await settle(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('打开预览'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final kind in ['missing', 'corrupt', 'invalid', 'query', 'parent']) {
    testWidgets('预览 $kind 自然错误，无空白成功', (tester) async {
      await seed(tester);
      await tester.runAsync(() async {
        final media = await f.add('a');
        if (kind == 'missing') await File(media.localPath).delete();
        if (kind == 'corrupt') {
          await File(media.localPath).writeAsBytes([0, 1, 2]);
        }
        if (kind == 'parent') {
          await f.database.connection.update(
            'trip',
            {'deleted_at': 1},
            where: 'id = ?',
            whereArgs: ['trip-a'],
          );
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: PhotoPreviewPage(
            tripId: 'trip-a',
            eventId: 'event-0',
            mediaId: kind == 'invalid' ? 'foreign' : 'a',
            repository: kind == 'query'
                ? _QueryError(f.database.connection)
                : f.media,
            cache: f.cache,
          ),
        ),
      );
      await settle(tester);
      expect(find.text('重新读取'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsNothing);
      final message = {
        'missing': '照片文件缺失',
        'corrupt': '照片无法读取',
        'invalid': '这张照片已不存在或已失效',
        'query': '照片暂时没有读取成功，请重试',
        'parent': '旅程或地点已删除，无法查看照片',
      }[kind]!;
      expect(find.text(message), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('切换目标及销毁后迟到像素释放，旧图片不进入新目标', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await f.add('a');
      await f.add('b', eventId: 'event-1');
    });
    final cache = _LatePreview(f.root);
    Widget page(String eventId, String mediaId) => MaterialApp(
      home: PhotoPreviewPage(
        tripId: 'trip-a',
        eventId: eventId,
        mediaId: mediaId,
        repository: f.media,
        cache: cache,
      ),
    );
    await tester.pumpWidget(page('event-0', 'a'));
    await settle(tester, allowBusy: true);
    await tester.pumpWidget(page('event-1', 'b'));
    await settle(tester);
    expect(find.byKey(const ValueKey('preview-b')), findsOneWidget);
    await tester.runAsync(() async {
      cache.lateImage = await cache.decodeFile(
        (await f.media.listImages('trip-a', 'event-0')).single.localPath,
        64,
      );
      cache.release.complete(cache.lateImage);
    });
    await settle(tester);
    expect(cache.lateImage!.debugDisposed, isTrue);
    expect(find.byKey(const ValueKey('preview-a')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    expect(tester.takeException(), isNull);
  });
  testWidgets('排序草稿不改变详情，保存后数据库、预览和摘要采用同序', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await f.add('a');
      await f.add('b');
    });
    await mount(tester, f);
    await open(tester, '/journeys/trip-a/events/event-0');
    await tester.ensureVisible(find.byKey(const Key('event-photo-order')));
    await tester.tap(find.byKey(const Key('event-photo-order')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('up-b')));
    await tester.pump();
    expect((await f.media.listImages('trip-a', 'event-0')).first.id, 'a');
    await tester.tap(find.byKey(const Key('photo-order-save')));
    await settle(tester);
    expect(find.text('照片顺序已保存'), findsOneWidget);
    expect((await f.media.listImages('trip-a', 'event-0')).first.id, 'b');
    await tester.ensureVisible(find.byKey(const ValueKey('event-photo-b')));
    await tester.tap(find.byKey(const ValueKey('event-photo-b')));
    await settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      (await f.media.imageSummaries('trip-a', [
        'event-0',
      ]))['event-0']!.preview.first.id,
      'b',
    );
  });
  testWidgets('预览退出后迟到图片释放，不再更新页面', (tester) async {
    await seed(tester);
    await tester.runAsync(() => f.add('a'));
    final cache = _LatePreview(f.root);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoPreviewPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          mediaId: 'a',
          repository: f.media,
          cache: cache,
        ),
      ),
    );
    await settle(tester, allowBusy: true);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      cache.lateImage = await cache.decodeFile(
        (await f.media.listImages('trip-a', 'event-0')).single.localPath,
        64,
      );
      cache.release.complete(cache.lateImage);
    });
    await settle(tester);
    expect(cache.lateImage!.debugDisposed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('缩略图从旧错误切到新目标时显示加载，旧状态不外泄', (tester) async {
    await seed(tester);
    final a = (await tester.runAsync(() => f.add('a')))!;
    final b = (await tester.runAsync(() => f.add('b')))!;
    await tester.runAsync(() => File(a.localPath).delete());
    final cache = _DeferredThumbnail(f.root);
    Widget tile(ImageMedia media) => MaterialApp(
      home: Center(
        child: SizedBox.square(
          dimension: 120,
          child: PhotoThumbnail(
            key: const Key('same-tile'),
            media: media,
            cache: cache,
          ),
        ),
      ),
    );
    await tester.pumpWidget(tile(a));
    await settle(tester);
    expect(find.text('照片文件缺失'), findsOneWidget);
    await tester.pumpWidget(tile(b));
    await tester.pump();
    expect(find.text('照片文件缺失'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.runAsync(() async {
      cache.release.complete(await f.cache.get(b));
    });
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('派生文件在显示前被移除可显式重建，原图与媒体不变', (tester) async {
    await seed(tester);
    final media = (await tester.runAsync(() => f.add('a')))!;
    final cache = _DropCachedImage(f.root);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 120,
            child: PhotoThumbnail(media: media, cache: cache),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('缩略图无法读取，重试'), findsOneWidget);
    await tester.tap(find.text('缩略图无法读取，重试'));
    await settle(tester);
    expect(find.text('缩略图无法读取，重试'), findsNothing);
    expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
    expect(await tester.runAsync(() => File(media.localPath).exists()), isTrue);
    expect((await f.media.listImages('trip-a', 'event-0')).length, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('新增导致排序冲突，不显示已保存，重读后包含新图', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await f.add('a');
      await f.add('b');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoOrderPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          repository: f.media,
          cache: f.cache,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('up-b')));
    await tester.runAsync(() => f.add('c'));
    await tester.tap(find.byKey(const Key('photo-order-save')));
    await settle(tester);
    expect(find.text('照片已变化，请重新读取后排序'), findsOneWidget);
    expect(find.text('照片顺序已保存'), findsNothing);
    expect((await f.media.listImages('trip-a', 'event-0')).map((m) => m.id), [
      'a',
      'b',
      'c',
    ]);
    await tester.tap(find.text('重新读取'));
    await settle(tester);
    expect(find.byKey(const ValueKey('order-c')), findsOneWidget);
  });
  testWidgets('排序写失败保留草稿和数据库原序，可重试', (tester) async {
    await seed(tester);
    await tester.runAsync(() async {
      await f.add('a');
      await f.add('b');
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoOrderPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          repository: _SortError(f.database.connection),
          cache: f.cache,
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('up-b')));
    await tester.tap(find.byKey(const Key('photo-order-save')));
    await settle(tester);
    expect(find.text('順序故障'), findsOneWidget);
    expect((await f.media.listImages('trip-a', 'event-0')).first.id, 'a');
  });

  testWidgets('排序读取失败区别于真实空集合，保存入口不可用', (tester) async {
    await seed(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoOrderPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          repository: _QueryError(f.database.connection),
          cache: f.cache,
        ),
      ),
    );
    await settle(tester);
    expect(find.text('照片尚未读取，请重试'), findsOneWidget);
    expect(find.text('还没有可排序的照片'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('photo-order-save')))
          .onPressed,
      isNull,
    );
    expect(find.text('重新读取'), findsOneWidget);
  });
  testWidgets('时间轴日期升序、媒体真空与错误、照片点击不打开事件', (tester) async {
    await seed(tester);
    await tester.runAsync(() => f.add('a'));
    await mount(tester, f);
    await open(tester, '/journeys/trip-a/journal');
    final chips = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .map((c) => (c.label as Text).data)
        .toList();
    expect(chips, ['2026-05-01', '2026-05-02']);
    expect(find.text('还没有照片'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '2026-05-01'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('journal-photo-a')));
    await tester.tap(find.byKey(const ValueKey('journal-photo-a')));
    await settle(tester);
    expect(find.byType(PhotoPreviewPage), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2026-05-01'))
          .selected,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('分页末尾返回重读保持页数、滚动和当前旅程', (tester) async {
    await seed(tester, eventCount: 104);
    await mount(tester, f);
    await open(tester, '/journeys/trip-a/journal');
    await tester.tap(find.widgetWithText(ChoiceChip, '2026-05-01'));
    await settle(tester);
    final scroll = find.descendant(
      of: find.byKey(const Key('journal-event-list')),
      matching: find.byType(Scrollable),
    );
    for (var page = 0; page < 2; page++) {
      await tester.scrollUntilVisible(
        find.text('继续加载'),
        800,
        scrollable: scroll,
        maxScrolls: 150,
      );
      // E04 封面区域改变视口高度，等待 ensureVisible 的最终布局后再点击
      await tester.pumpAndSettle();
      await tester.tap(find.text('继续加载'));
      await settle(tester);
    }
    await tester.scrollUntilVisible(
      find.text('本次旅程已结束 · 这一天的记录已读完'),
      800,
      scrollable: scroll,
      maxScrolls: 150,
    );
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(scroll).position.pixels;
    final visible = find.text('测试数据 · 湖畔第103站');
    await tester.ensureVisible(visible);
    await tester.tap(visible);
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      closeTo(before, 1),
    );
    expect(find.text('测试数据 · 湖畔第103站'), findsOneWidget);
    expect(find.text('测试数据 · 湖畔第2站'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('媒体摘要读取失败显示数量未知，重试不伪造0张', (tester) async {
    await seed(tester);
    await mount(tester, f, media: _SummaryError(f.database.connection));
    await open(tester, '/journeys/trip-a/journal');
    expect(find.text('照片数量未读取'), findsOneWidget);
    expect(find.text('还没有照片'), findsNothing);
    expect(find.text('照片摘要暂未读取，点此重试'), findsOneWidget);
  });
}

Future<void> settle(WidgetTester tester, {bool allowBusy = false}) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await tester.pump(const Duration(milliseconds: 16));
      if (i >= 12 &&
          (allowBusy ||
              (!tester.binding.hasScheduledFrame &&
                  tester.binding.imageCache.pendingImageCount == 0))) {
        break;
      }
    }
  });
  if (!allowBusy) await tester.pumpAndSettle();
}

Future<void> mount(
  WidgetTester tester,
  E02Fixture f, {
  MediaRepository? media,
}) async {
  await tester.pumpWidget(
    YixingApp(
      repository: TripRepository(f.database.connection),
      eventRepository: PlaceEventRepository(f.database.connection),
      localRecordRepository: LocalRecordRepository(f.database.connection),
      mediaRepository: media ?? f.media,
      imageImportService: f.importer(),
      thumbnailCache: f.cache,
      hasSeenOnboarding: true,
    ),
  );
  await settle(tester);
}

Future<void> open(WidgetTester tester, String path) async {
  (tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
          as GoRouter)
      .go(path);
  await settle(tester);
}

class _LatePreview extends ThumbnailCache {
  _LatePreview(Directory root) : super(directoryProvider: () async => root);
  final release = Completer<ui.Image>();
  ui.Image? lateImage;
  @override
  Future<ui.Image> loadPreview(ImageMedia media) =>
      media.id == 'a' ? release.future : super.loadPreview(media);
}

class _DeferredThumbnail extends ThumbnailCache {
  _DeferredThumbnail(Directory root)
    : super(directoryProvider: () async => Directory('${root.path}/deferred'));
  final release = Completer<CachedThumbnail>();
  @override
  Future<CachedThumbnail> get(ImageMedia media) =>
      media.id == 'b' ? release.future : super.get(media);
}

class _DropCachedImage extends ThumbnailCache {
  _DropCachedImage(Directory root)
    : super(
        directoryProvider: () async => Directory('${root.path}/drop-cache'),
      );
  bool dropOnce = true;
  @override
  Future<ui.Image> loadCachedImage(
    String path,
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) async {
    if (dropOnce) {
      dropOnce = false;
      await File(path).delete();
    }
    return super.loadCachedImage(path, decode);
  }
}

class _QueryError extends MediaRepository {
  _QueryError(super.database);
  @override
  Future<List<ImageMedia>> listImages(String tripId, String eventId) =>
      Future.error(StateError('测试查询故障'));
}

class _SummaryError extends MediaRepository {
  _SummaryError(super.database);
  @override
  Future<Map<String, EventImageSummary>> imageSummaries(
    String tripId,
    List<String> eventIds,
  ) => Future.error(StateError('测试摘要故障'));
}

class _SortError extends MediaRepository {
  _SortError(super.database);
  @override
  Future<void> reorderImages({
    required String tripId,
    required String eventId,
    required List<ImageMedia> expected,
    required List<String> orderedIds,
  }) => Future.error(const ImageImportException('順序故障', code: 'sort_failed'));
}
