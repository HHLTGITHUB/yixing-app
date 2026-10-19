import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_selection.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_import_exception.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';

import 'e02_page_test.dart' show settle;
import 'support/e02_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('本次新建任务不重复校验，普通共享请求仍共用 Future', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('fresh-work');
    final cache = _GateCache(f.root);
    addTearDown(() => _closeFixture(f, cache));
    final first = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(first, photo);
    cache.revalidateThumbnail(first, photo);
    final ordinary = cache.requestThumbnail(photo);
    expect(identical(first.future, ordinary.future), isTrue);
    await cache.entered.future;
    cache.resume.complete();
    await Future.wait([first.future, ordinary.future]);
    expect(cache.reads, 1);
    expect(cache.getCalls, 2);
    first.release();
    ordinary.release();
  });

  test('等待旧任务时释放新需求，不执行后续文件校验且不取消旧共享需求', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('cancel-waiting');
    await f.cache.get(photo);
    final cache = _GateCache(f.root);
    addTearDown(() => _closeFixture(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered.future;
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    final result = expectLater(fresh.future, throwsA(cancelled));
    fresh.release();
    fresh.release();
    cache.resume.complete();
    await old.future;
    await result;
    expect(old.active, isTrue);
    expect(cache.getCalls, 2);
    expect(cache.reads, 1);
    old.release();
  });

  test('二次校验排队后释放需求，队列不继续读取且两槽上限保持', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('cancel-queued');
    final slots = [await f.add('slot-a'), await f.add('slot-b')];
    await f.cache.get(photo);
    final cache = _GateCache(f.root);
    addTearDown(() => _closeFixture(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered.future;
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    final result = expectLater(fresh.future, throwsA(cancelled));
    final blockers = slots.map(cache.loadPreview).toList();
    await waitFor(() => cache.slotCount == 1);
    cache.resume.complete();
    await old.future;
    await waitFor(() => cache.slotCount == 2 && cache.getCalls == 3);
    expect(cache.reads, 1, reason: '两个预览占满槽位时，二次校验不得提前进入解码');
    final before = cache.reads;
    fresh.release();
    await result;
    cache.slots.complete();
    for (final image in await Future.wait(blockers)) {
      image.dispose();
    }
    expect(cache.reads, before, reason: '取消的二次校验不应在槽位释放后继续读取');
    old.release();
  });

  test('连续新投影只校验最后仍有效的需求，旧共享需求保留原结果', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('rapid-refresh');
    await f.cache.get(photo);
    final cache = _GateCache(f.root);
    addTearDown(() => _closeFixture(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered.future;
    final obsolete = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(obsolete, photo);
    final cancelledResult = expectLater(obsolete.future, throwsA(cancelled));
    obsolete.release();
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    final future = fresh.future;
    cache.revalidateThumbnail(fresh, photo);
    expect(identical(future, fresh.future), isTrue);
    await File(photo.localPath).delete();
    cache.resume.complete();
    expect((await old.future).originalMissing, isFalse);
    expect((await fresh.future).originalMissing, isTrue);
    await cancelledResult;
    expect(old.active, isTrue);
    expect(cache.getCalls, 4);
    expect(cache.reads, 2);
    expect(await File((await fresh.future).path).exists(), isTrue);
    old.release();
    fresh.release();
  });

  test('旧运行任务失败不污染明确刷新，新校验成功后结束而不自动循环', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('old-error');
    final cache = _GateCache(f.root, failFirst: true);
    addTearDown(() => _closeFixture(f, cache));
    final old = cache.requestThumbnail(photo);
    final failed = expectLater(
      old.future,
      throwsA(isA<ImageImportException>()),
    );
    await cache.entered.future;
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    cache.resume.complete();
    final result = await fresh.future;
    await failed;
    expect(result.originalMissing, isFalse);
    expect(await File(result.path).exists(), isTrue);
    expect(cache.reads, 2);
    expect(cache.getCalls, 3);
    old.release();
    fresh.release();
  });

  test('二次校验运行中释放需求，不交付迟到状态并处置真实临时像素', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('cancel-running');
    await f.cache.get(photo);
    final cache = _GateCache(f.root, holdSecond: true);
    addTearDown(() => _closeFixture(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered.future;
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    final result = expectLater(fresh.future, throwsA(cancelled));
    cache.resume.complete();
    await cache.secondEntered.future;
    fresh.release();
    cache.secondResume.complete();
    await result;
    expect(old.active, isTrue);
    expect(cache.secondImage!.debugDisposed, isTrue);
    expect(cache.getCalls, 3);
    expect(cache.reads, 2);
    old.release();
  });

  for (final missing in [true, false]) {
    testWidgets('生产历史页进行中任务跨刷新，目标缺失=$missing', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final f = (await tester.runAsync(E02Fixture.open))!;
      final photo = (await tester.runAsync(() => f.add('page-refresh')))!;
      final repo = TripRepository(f.database.connection);
      await repo.history.setCover('trip-a', photo.id);
      await tester.runAsync(() => f.cache.get(photo));
      if (!missing) await tester.runAsync(() => File(photo.localPath).delete());
      final cache = _GateCache(f.root);
      final selection = TripSelection();
      addTearDown(() async {
        if (!cache.resume.isCompleted) cache.resume.complete();
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        selection.dispose();
        await tester.runAsync(() => _closeFixture(f, cache));
        tester.view.reset();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyListPage(
            repository: repo,
            selection: selection,
            thumbnailCache: cache,
          ),
        ),
      );
      await settle(tester, allowBusy: true);
      expect(cache.entered.isCompleted, isTrue);
      final cover = find.byWidgetPredicate(
        (w) => w is JourneyCover && w.item?.trip.id == 'trip-a',
      );
      final initial = tester.widget<JourneyCover>(cover).item;
      final count = cache.getCalls;
      tester.element(cover).markNeedsBuild();
      await tester.pump();
      expect(cache.getCalls, count);
      await tester.runAsync(() async {
        if (missing) {
          await File(photo.localPath).delete();
        } else {
          await f.source.copy(photo.localPath);
        }
      });
      await tester.runAsync(
        tester
            .widget<RefreshIndicator>(find.byType(RefreshIndicator))
            .onRefresh,
      );
      await tester.pump();
      expect(
        identical(initial, tester.widget<JourneyCover>(cover).item),
        isFalse,
      );
      cache.resume.complete();
      await settle(tester);
      expect(find.text('原图缺失'), missing ? findsOneWidget : findsNothing);
      expect(
        find.descendant(
          of: cover,
          matching: find.byWidgetPredicate(
            (w) => w is RawImage && w.image != null,
          ),
        ),
        findsOneWidget,
      );
      expect(
        (await repo.history.summaries(['trip-a']))['trip-a']!.coverId,
        photo.id,
      );
      expect(tester.takeException(), isNull);
    });
  }
}

final cancelled = isA<ImageImportException>().having(
  (e) => e.code,
  'code',
  'request_cancelled',
);

/// 故障注入只延迟真实像素交付，派生读写和队列仍走生产实现
class _GateCache extends ThumbnailCache {
  _GateCache(Directory root, {this.failFirst = false, this.holdSecond = false})
    : super(
        directoryProvider: () async => Directory('${root.path}/thumbnails'),
      );
  final bool failFirst;
  final bool holdSecond;
  final entered = Completer<void>(),
      resume = Completer<void>(),
      slots = Completer<void>();
  final secondEntered = Completer<void>(), secondResume = Completer<void>();
  ui.Image? secondImage;
  bool first = true;
  int reads = 0, getCalls = 0, slotCount = 0;
  @override
  Future<CachedThumbnail> get(ImageMedia media) {
    getCalls++;
    return super.get(media);
  }

  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    if (path.contains('slot-') && edge == ThumbnailCache.previewEdge) {
      slotCount++;
      await slots.future;
      return super.decodeFile(path, edge);
    }
    final image = await super.decodeFile(path, edge);
    reads++;
    if (holdSecond && reads == 2) {
      secondImage = image;
      secondEntered.complete();
      await secondResume.future;
    }
    if (first) {
      first = false;
      entered.complete();
      await resume.future;
      if (failFirst) {
        image.dispose();
        throw const ImageImportException('测试旧任务解码失败', code: 'decode_failed');
      }
    }
    return image;
  }
}

/// 队列前提必须实际达成，不能靠固定等待时间掩盖未进入目标状态
Future<void> waitFor(bool Function() ready) async {
  for (var i = 0; i < 500 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ready(), isTrue);
}

Future<void> _closeFixture(E02Fixture f, _GateCache cache) async {
  if (!cache.resume.isCompleted) cache.resume.complete();
  if (!cache.slots.isCompleted) cache.slots.complete();
  if (!cache.secondResume.isCompleted) cache.secondResume.complete();
  await f.dispose();
}
