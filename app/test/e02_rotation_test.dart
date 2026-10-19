import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:go_router/go_router.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'support/e02_fixture.dart';
import 'e02_page_test.dart' show settle;

// 旋转回归采用原独立探针断言，额外检查无 IO 返回与重新排队后的释放
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  for (final covered in [false, true]) {
    testWidgets('已显示照片 resize，曾被路由覆盖=$covered', (tester) async {
      final f = (await tester.runAsync(E02Fixture.open))!;
      final media = (await tester.runAsync(() => f.add('resize-photo')))!;
      final size = ValueNotifier<double>(100);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        size.dispose();
        await tester.runAsync(f.dispose);
      });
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
                    child: const Text('打开覆盖页'),
                  ),
                  ValueListenableBuilder<double>(
                    valueListenable: size,
                    builder: (_, edge, _) => SizedBox.square(
                      dimension: edge,
                      child: PhotoThumbnail(media: media, cache: f.cache),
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
      if (covered) {
        await tester.tap(find.text('打开覆盖页'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      }
      size.value = 160;
      await settle(tester);
      final error = find.text('缩略图无法读取，重试');
      debugPrint(
        'covered=$covered, resizeErrorCount=${error.evaluate().length}, rawImages=${find.byType(RawImage).evaluate().length}',
      );
      expect(error, findsNothing, reason: '已显示图片在返回后仍应支持新尺寸派生解码');
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('实际详情预览返回后旋转视口不应丢失缩略图', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    await tester.runAsync(() => f.add('detail-resize-photo'));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      tester.view.reset();
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(
      YixingApp(
        repository: TripRepository(f.database.connection),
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
    router.go('/journeys/trip-a/events/event-0');
    await settle(tester);
    final thumbnail = find.byType(PhotoThumbnail);
    await tester.ensureVisible(thumbnail);
    await settle(tester);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    await tester.tap(thumbnail);
    await settle(tester);
    expect(find.text('1 / 1'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    tester.view.physicalSize = const Size(844, 390);
    await settle(tester);
    await tester.ensureVisible(thumbnail);
    await settle(tester);
    debugPrint(
      'detailAfterRotationError=${find.text('缩略图无法读取，重试').evaluate().length}',
    );
    expect(find.text('缩略图无法读取，重试'), findsNothing);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览中旋转再返回仍显示缩略图', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    await tester.runAsync(() => f.add('detail-resize-photo'));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      tester.view.reset();
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(
      YixingApp(
        repository: TripRepository(f.database.connection),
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
    router.go('/journeys/trip-a/events/event-0');
    await settle(tester);
    final thumbnail = find.byType(PhotoThumbnail);
    await tester.ensureVisible(thumbnail);
    await settle(tester);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    await tester.tap(thumbnail);
    await settle(tester);
    expect(find.text('1 / 1'), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    tester.view.physicalSize = const Size(844, 390);
    await settle(tester);
    await tester.ensureVisible(thumbnail);
    await settle(tester);
    debugPrint(
      'detailAfterRotationError=${find.text('缩略图无法读取，重试').evaluate().length}',
    );
    expect(find.text('缩略图无法读取，重试'), findsNothing);
    expect(
      tester
          .widget<RawImage>(
            find.descendant(of: thumbnail, matching: find.byType(RawImage)),
          )
          .image,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  for (final trigger in ['dpr', 'image-cache']) {
    testWidgets('普通返回不重复读取，$trigger 重载在反复覆盖后成功', (tester) async {
      final f = (await tester.runAsync(E02Fixture.open))!;
      final media = (await tester.runAsync(() => f.add('retained-$trigger')))!;
      final cache = _ObservedCache(f.root);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        tester.view.reset();
        await tester.runAsync(f.dispose);
      });
      tester.view.devicePixelRatio = trigger == 'dpr' ? 1 : 4;
      await tester.pumpWidget(_tile(media, cache));
      await settle(tester);
      for (var round = 0; round < 2; round++) {
        final requests = cache.requests.length;
        final reads = cache.displayReads;
        await tester.tap(find.text('打开覆盖页'));
        await tester.pumpAndSettle();
        expect(cache.requests.last.active, isFalse);
        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(cache.requests.length, requests, reason: '普通返回不重新登记或读取');
        expect(cache.displayReads, reads);
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        if (trigger == 'dpr') {
          tester.view.devicePixelRatio = 2 + round.toDouble();
        } else {
          // DPR 大于 4 时派生尺寸都夹在 384，强制重解析已淘汰的同一缓存键
          tester.binding.imageCache.clear();
          tester.binding.imageCache.clearLiveImages();
          tester.view.devicePixelRatio = 5 + round.toDouble();
        }
        await settle(tester);
        expect(cache.requests.length, requests + 1);
        expect(cache.requests.last.active, isTrue);
        expect(cache.displayReads, reads + 1);
        expect(find.text('缩略图无法读取，重试'), findsNothing);
        expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('返回后尺寸重载排队，再次覆盖会释放新需求且不继续解码', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final media = (await tester.runAsync(() => f.add('queued-resize')))!;
    final cache = _ObservedCache(f.root);
    final edge = ValueNotifier<double>(100);
    addTearDown(() async {
      if (!cache.gate.isCompleted) cache.gate.complete();
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      edge.dispose();
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(_tile(media, cache, edge: edge));
    await settle(tester);
    await tester.tap(find.text('打开覆盖页'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await settle(tester);
    final reads = cache.displayReads;
    final decodes = cache.thumbnailDecodes;
    // 两个真实预览占满解码槽，新的缩略图需求只能排队
    cache.blockPreview = true;
    final blockers = [cache.loadPreview(media), cache.loadPreview(media)];
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && cache.previewsStarted < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(cache.previewsStarted, 2);
    edge.value = 160;
    await tester.pump();
    expect(cache.requests.length, 2);
    final newRequest = cache.requests.last;
    expect(newRequest.active, isTrue);
    await tester.tap(find.text('打开覆盖页'));
    await tester.pumpAndSettle();
    expect(newRequest.active, isFalse);
    cache.gate.complete();
    await settle(tester);
    await tester.runAsync(() async {
      for (final image in await Future.wait(blockers)) {
        image.dispose();
      }
    });
    await settle(tester);
    expect(cache.thumbnailDecodes, decodes, reason: '离开后新排队任务不得继续读取');
    expect(cache.displayReads, reads);
    expect(tester.takeException(), isNull);
  });
}

/// 用真实路由覆盖照片，保留 PhotoThumbnail State 和图片提供者
Widget _tile(
  ImageMedia media,
  ThumbnailCache cache, {
  ValueNotifier<double>? edge,
}) => MaterialApp(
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
            child: const Text('打开覆盖页'),
          ),
          if (edge == null)
            SizedBox.square(
              dimension: 100,
              child: PhotoThumbnail(media: media, cache: cache),
            )
          else
            ValueListenableBuilder<double>(
              valueListenable: edge,
              builder: (_, size, _) => SizedBox.square(
                dimension: size,
                child: PhotoThumbnail(media: media, cache: cache),
              ),
            ),
        ],
      ),
    ),
  ),
);

class _ObservedCache extends ThumbnailCache {
  _ObservedCache(Directory root)
    : super(directoryProvider: () async => Directory('${root.path}/observed'));
  final requests = <ThumbnailRequest>[];
  final gate = Completer<void>();
  bool blockPreview = false;
  int displayReads = 0, thumbnailDecodes = 0, previewsStarted = 0;
  @override
  ThumbnailRequest requestThumbnail(ImageMedia media) {
    final request = super.requestThumbnail(media);
    requests.add(request);
    return request;
  }

  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    if (edge == ThumbnailCache.previewEdge && blockPreview) {
      previewsStarted++;
      await gate.future;
    } else {
      thumbnailDecodes++;
    }
    return super.decodeFile(path, edge);
  }

  @override
  Future<ui.Image> loadCachedImage(
    String path,
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) {
    displayReads++;
    return super.loadCachedImage(path, decode);
  }
}
