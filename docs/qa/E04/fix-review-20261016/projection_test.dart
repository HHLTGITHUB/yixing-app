// 独立复审：真实 SQL 投影和缓存，仅延迟真实解码完成的交付时刻
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip_history.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import '../../../../app/test/support/e02_fixture.dart';
import '../../../../app/test/e02_page_test.dart' show settle;

void main() {
  setUpAll(sqfliteFfiInit);
  for (final missingAfterRefresh in [true, false]) {
    testWidgets('新投影不复用刷新前文件状态：刷新后缺失=$missingAfterRefresh', (tester) async {
      final f = (await tester.runAsync(E02Fixture.open))!;
      final photo = (await tester.runAsync(() => f.add('projection-race')))!;
      final repo = TripRepository(f.database.connection).history;
      await repo.setCover('trip-a', photo.id);
      // 预先生成真实缓存，避免测试把无缓存解码失败和状态过期混为一谈
      await tester.runAsync(() => f.cache.get(photo));
      if (!missingAfterRefresh)
        await tester.runAsync(() => File(photo.localPath).delete());
      final cache = GatedCache(f.root);
      addTearDown(() async {
        if (!cache.release.isCompleted) cache.release.complete();
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        await tester.runAsync(f.dispose);
      });
      Future<TripHistoryItem> read() async =>
          (await repo.summaries(['trip-a']))['trip-a']!;
      Widget page(TripHistoryItem item) => MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              height: 160,
              child: JourneyCover(item: item, cache: cache),
            ),
          ),
        ),
      );
      final oldItem = await read();
      await tester.pumpWidget(page(oldItem));
      // 文件 I/O 与 Flutter fake-async 交替推进，进度条故意保持运行
      await settle(tester, allowBusy: true);
      expect(cache.entered.isCompleted, true);
      expect(cache.requests.length, 1);
      // 同一投影普通重建仍应复用，不能用无条件重建达到刷新目的
      await tester.pumpWidget(page(oldItem));
      await tester.pump();
      expect(cache.requests.length, 1);
      await tester.runAsync(() async {
        if (missingAfterRefresh) {
          await File(photo.localPath).delete();
        } else {
          await f.source.copy(photo.localPath);
        }
      });
      final freshItem = await read();
      expect(identical(oldItem, freshItem), false);
      await tester.pumpWidget(page(freshItem));
      await tester.pump();
      expect(cache.requests.length, 2);
      expect(cache.requests.first.active, false);
      expect(cache.requests.last.active, true);
      final sharedFuture = identical(
        cache.requests.first.future,
        cache.requests.last.future,
      );
      cache.release.complete();
      await settle(tester);
      final staleCount = find.text('原图缺失').evaluate().length;
      expect(
        find.byWidgetPredicate((w) => w is RawImage && w.image != null),
        findsOneWidget,
      );
      // 后续再刷新作为同数据对照，证明文件状态与夹具变更有效
      await tester.pumpWidget(page(await read()));
      await settle(tester);
      final controlCount = find.text('原图缺失').evaluate().length;
      expect(controlCount, missingAfterRefresh ? 1 : 0);
      expect((await read()).coverId, photo.id);
      print(
        '缺失目标=$missingAfterRefresh 新投影首轮提示=$staleCount 后续刷新提示=$controlCount 请求数=${cache.requests.length} 旧需求已释放=${!cache.requests.first.active} 跨代共用Future=$sharedFuture',
      );
      expect(
        staleCount,
        missingAfterRefresh ? 1 : 0,
        reason: '新投影取得后，刷新前已读取的文件状态不能成为新投影的最终结果',
      );
    });
  }
}

class GatedCache extends ThumbnailCache {
  GatedCache(Directory root)
    : super(
        directoryProvider: () async => Directory('${root.path}/thumbnails'),
      );
  final entered = Completer<void>();
  final release = Completer<void>();
  final requests = <ThumbnailRequest>[];
  bool gated = false;
  @override
  ThumbnailRequest requestThumbnail(ImageMedia media) {
    final request = super.requestThumbnail(media);
    requests.add(request);
    return request;
  }

  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    final pixels = await super.decodeFile(path, edge);
    if (!gated) {
      gated = true;
      entered.complete();
      await release.future;
    }
    return pixels;
  }
}
