// 独立复审：通过真实历史页的刷新回调覆盖缺失与恢复两个方向
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_selection.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import '../../../../app/test/support/e02_fixture.dart';
import '../../../../app/test/e02_page_test.dart' show settle;
import 'projection_test.dart' show GatedCache;

void main() {
  setUpAll(sqfliteFfiInit);
  for (final missing in [true, false]) {
    testWidgets('真实历史页刷新，进行中任务不能复用旧状态：目标缺失=$missing', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final f = (await tester.runAsync(E02Fixture.open))!;
      final photo = (await tester.runAsync(() => f.add('history-inflight')))!;
      final repository = TripRepository(f.database.connection);
      await repository.history.setCover('trip-a', photo.id);
      await tester.runAsync(() => f.cache.get(photo));
      if (!missing) await tester.runAsync(() => File(photo.localPath).delete());
      final cache = GatedCache(f.root);
      final selection = TripSelection();
      addTearDown(() async {
        if (!cache.release.isCompleted) cache.release.complete();
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        selection.dispose();
        await tester.runAsync(f.dispose);
        tester.view.reset();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyListPage(
            repository: repository,
            selection: selection,
            thumbnailCache: cache,
          ),
        ),
      );
      await settle(tester, allowBusy: true);
      expect(cache.gated, true);
      final cover = find.byWidgetPredicate(
        (w) => w is JourneyCover && w.item?.trip.id == 'trip-a',
      );
      final initial = tester.widget<JourneyCover>(cover).item;
      expect(cache.requests.length, 1);
      // 同投影普通重建不能增加需求，即使旧请求仍在等待
      tester.element(cover).markNeedsBuild();
      await tester.pump();
      expect(cache.requests.length, 1);
      await tester.runAsync(() async {
        if (missing) {
          await File(photo.localPath).delete();
        } else {
          await f.source.copy(photo.localPath);
        }
      });
      final refresh = tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh;
      await tester.runAsync(refresh);
      await tester.pump();
      expect(
        identical(initial, tester.widget<JourneyCover>(cover).item),
        false,
      );
      expect(cache.requests.length, 2);
      expect(cache.requests.first.active, false);
      expect(cache.requests.last.active, true);
      final shared = identical(
        cache.requests.first.future,
        cache.requests.last.future,
      );
      cache.release.complete();
      await settle(tester);
      final first = find.text('原图缺失').evaluate().length;
      await tester.runAsync(refresh);
      await settle(tester);
      final control = find.text('原图缺失').evaluate().length;
      expect(control, missing ? 1 : 0);
      expect(
        (await repository.history.summaries(['trip-a']))['trip-a']!.coverId,
        photo.id,
      );
      print(
        '真实历史页：目标缺失=$missing 新投影=true 旧需求释放=true 共用Future=$shared 首次提示=$first 再刷新对照=$control',
      );
      expect(first, missing ? 1 : 0, reason: '新投影的明确刷新结果不能沿用刷新前的文件状态');
    });
  }
}
