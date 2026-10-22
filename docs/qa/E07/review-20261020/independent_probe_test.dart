// E07 独立复审探针，使用独立临时数据库，不改正式测试及生产代码
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';

import '../../../../app/test/e07_integration_test.dart' as source;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  testWidgets('更换封面后历史与旅记的实际缩略图都绑定新媒体', (tester) async {
    final f = (await tester.runAsync(source.E07Fixture.open))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    const tripId = 'review-cover';
    const firstId = '00000000-0000-4000-8000-0000000000d1';
    const secondId = '00000000-0000-4000-8000-0000000000d2';
    await tester.runAsync(() async {
      await f.trip(tripId, status: TripStatus.ended, title: '测试数据 · 独立封面核验');
      await f.event(
        'review-event',
        tripId: tripId,
        name: '测试数据 · 地点',
        arrivedAt: 1777597200000,
      );
      await f.image(firstId, tripId: tripId, eventId: 'review-event');
      await f.image(
        secondId,
        tripId: tripId,
        eventId: 'review-event',
        sortOrder: 1,
      );
      await f.cover(tripId, firstId);
    });
    await tester.pumpWidget(source.app(f));
    await source.settle(tester);
    await source.tapText(tester, '旅程');

    // 断言页面投影和实际缩略图输入，不以仓储回读替代页面刷新
    void expectCover(String mediaId) {
      final cover = find.byWidgetPredicate(
        (w) => w is JourneyCover && w.item?.trip.id == tripId,
      );
      expect(cover, findsOneWidget);
      expect(tester.widget<JourneyCover>(cover).item!.coverId, mediaId);
      final thumbnail = find.descendant(
        of: cover,
        matching: find.byType(PhotoThumbnail),
      );
      expect(thumbnail, findsOneWidget);
      expect(tester.widget<PhotoThumbnail>(thumbnail).media.id, mediaId);
    }

    expectCover(firstId);
    await source.tapText(tester, '更换封面');
    await source.pumpUntil(
      tester,
      () => find
          .byKey(const ValueKey('choose-cover-$secondId'))
          .evaluate()
          .isNotEmpty,
    );
    await source.tapKey(tester, const ValueKey('choose-cover-$secondId'));
    await source.settle(tester);
    expectCover(secondId);
    await source.tapKey(tester, const ValueKey('journey-$tripId-timeline'));
    expectCover(secondId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('正式隐私路由呈现的数据删除说明与当前清理行为不一致', (tester) async {
    final f = (await tester.runAsync(source.E07Fixture.open))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    const tripId = 'review-delete';
    late String filePath;
    await tester.runAsync(() async {
      await f.trip(tripId, status: TripStatus.ended, title: '测试数据 · 删除说明核验');
      await f.event(
        'review-delete-event',
        tripId: tripId,
        name: '测试数据 · 独有照片',
        arrivedAt: 1777597200000,
      );
      final file = await f.image(
        '00000000-0000-4000-8000-0000000000e1',
        tripId: tripId,
        eventId: 'review-delete-event',
      );
      filePath = file.path;
    });
    await tester.pumpWidget(source.app(f));
    await source.settle(tester);
    source.router(tester).go('/privacy');
    await source.settle(tester);
    // 此探针是缺陷复现：通过表示矛盾确实存在，不是产品验收通过
    expect(find.textContaining('删除地点或旅程暂不会自动释放媒体占用的空间'), findsOneWidget);
    expect(find.textContaining('导出与恢复尚未开放'), findsOneWidget);
    source.router(tester).go('/journeys/$tripId');
    await source.settle(tester);
    await source.tapText(tester, '删除旅程');
    await source.tapText(tester, '删除旅程');
    await source.pumpUntil(
      tester,
      () => source.route(tester) == '/journey-list',
    );
    final exists = await tester.runAsync(() => File(filePath).exists());
    expect(exists, isFalse);
    expect(tester.takeException(), isNull);
  });
}
