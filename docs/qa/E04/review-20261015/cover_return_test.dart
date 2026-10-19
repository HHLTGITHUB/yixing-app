// E04 独立探针：保留已渲染封面时，返回刷新能否重新反映文件状态
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_selection.dart';
import 'package:yixing_app/features/journeys/presentation/cover_selection_page.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import '../../../../app/test/support/e02_fixture.dart';
import '../../../../app/test/e02_page_test.dart' show settle;

void main() {
  setUpAll(sqfliteFfiInit);
  testWidgets('已显示封面原图在离页期间缺失，返回后提示原图缺失', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final f = (await tester.runAsync(E02Fixture.open))!;
    final photo = (await tester.runAsync(() => f.add('return-missing')))!;
    final repository = TripRepository(f.database.connection);
    await repository.history.setCover('trip-a', photo.id);
    final selection = TripSelection();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      selection.dispose();
      await tester.runAsync(f.dispose);
      tester.view.reset();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyListPage(
          repository: repository,
          selection: selection,
          thumbnailCache: f.cache,
        ),
      ),
    );
    await settle(tester);
    final scroll = find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(find.text('更换封面'), 400, scrollable: scroll);
    await settle(tester);
    expect(tester.binding.imageCache.pendingImageCount, 0);
    expect(find.byType(RawImage), findsWidgets);
    final coverState = tester.element(find.byType(JourneyCover).first);
    await tester.tap(find.text('更换封面'));
    await settle(tester);
    expect(find.byType(CoverSelectionPage), findsOneWidget);
    await tester.runAsync(() => File(photo.localPath).delete());
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.byType(CoverSelectionPage), findsNothing);
    expect(
      (await repository.history.summaries(['trip-a']))['trip-a']!.coverId,
      photo.id,
    );
    final refreshed = (await tester.runAsync(() => f.cache.get(photo)))!;
    expect(refreshed.originalMissing, true);
    print(
      '原图缺失=${refreshed.originalMissing}, 页面缺失提示=${find.text("原图缺失").evaluate().length}, 同封面组件=${identical(coverState, tester.element(find.byType(JourneyCover).first))}',
    );
    final returnedNotice = find.text('原图缺失').evaluate().length;
    // 对照：同一库和素材重新挂载页面可正确读出缺失标记，排除夹具未删除文件
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: JourneyListPage(
          repository: repository,
          selection: selection,
          thumbnailCache: f.cache,
        ),
      ),
    );
    await settle(tester);
    await tester.scrollUntilVisible(find.text('更换封面'), 400, scrollable: scroll);
    await settle(tester);
    expect(find.text('原图缺失'), findsOneWidget);
    print('同一数据库完整重挂载后的缺失提示=1；仅返回刷新提示=$returnedNotice');
    expect(returnedNotice, 1, reason: '返回刷新应重新反映原图缺失，不能只在整个页面重建后提示');
  });
}
