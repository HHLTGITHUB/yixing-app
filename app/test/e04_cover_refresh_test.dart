import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'e02_page_test.dart' show settle;
import 'e04_history_repository_test.dart' show addHistoryTrip;
import 'support/e02_fixture.dart';

void main() {
  setUpAll(sqfliteFfiInit);
  for (final page in ['历史', '旅记', '首页']) {
    testWidgets('$page已显示封面离页缺失与恢复后均更新，关联保持不变', (tester) async {
      final f = await openFixture(tester);
      final photo = (await tester.runAsync(() => f.add('cover-return-$page')))!;
      final repository = TripRepository(f.database.connection);
      await repository.history.setCover('trip-a', photo.id);
      await mountApp(tester, f);
      final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
      router.go(switch (page) {
        '历史' => '/journey-list',
        '旅记' => '/journeys/trip-a/journal',
        _ => '/journeys',
      });
      await settle(tester);
      await showCover(tester);
      expect(coverText('原图缺失'), findsNothing);
      expect(coverPixels(), findsOneWidget);
      for (final missing in [true, false]) {
        // 从生产入口离页，在隔离文件变化后原路返回，不重建整个应用
        final action = find.text(page == '首页' ? '全部' : '更换封面');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await settle(tester);
        await tester.runAsync(() async {
          if (missing) {
            await File(photo.localPath).delete();
          } else {
            await f.source.copy(photo.localPath);
          }
        });
        if (page == '首页') {
          router.pop();
        } else {
          await tester.tap(find.byType(BackButton));
        }
        await settle(tester);
        await showCover(tester);
        expect(coverText('原图缺失'), missing ? findsOneWidget : findsNothing);
        expect(coverPixels(), findsOneWidget);
        expect(
          (await repository.history.summaries(['trip-a']))['trip-a']!.coverId,
          photo.id,
        );
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final cacheState in ['删除缓存', '损坏缓存']) {
    testWidgets('历史返回原图缺失且$cacheState时安全回退，恢复后可重试', (tester) async {
      final f = await openFixture(tester);
      final photo = (await tester.runAsync(() => f.add('cover-no-cache')))!;
      final repository = TripRepository(f.database.connection);
      await repository.history.setCover('trip-a', photo.id);
      await mountApp(tester, f);
      final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
      router.go('/journey-list');
      await settle(tester);
      await showCover(tester);
      expect(coverPixels(), findsOneWidget);
      final cached = (await tester.runAsync(() => f.cache.get(photo)))!;
      await tester.ensureVisible(find.text('更换封面'));
      await tester.tap(find.text('更换封面'));
      await settle(tester);
      await tester.runAsync(() async {
        await File(photo.localPath).delete();
        if (cacheState == '删除缓存') {
          await File(cached.path).delete();
        } else {
          await File(cached.path).writeAsBytes([1, 2, 3]);
        }
      });
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      await showCover(tester);
      expect(coverText('照片文件缺失'), findsOneWidget);
      expect(coverPixels(), findsNothing);
      expect(
        (await repository.history.summaries(['trip-a']))['trip-a']!.coverId,
        photo.id,
      );
      await tester.runAsync(() => f.source.copy(photo.localPath));
      await tester.tap(coverText('重试'));
      await settle(tester);
      expect(coverPixels(), findsOneWidget);
      expect(coverText('照片文件缺失'), findsNothing);
      expect(coverText('原图缺失'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('历史主动刷新更新文件状态，普通重建不新增缩略图请求', (tester) async {
    final f = await openFixture(tester);
    final photo = (await tester.runAsync(() => f.add('cover-refresh')))!;
    final repository = TripRepository(f.database.connection);
    await repository.history.setCover('trip-a', photo.id);
    final cache = _CountingCache(f.root);
    await mountApp(tester, f, cache: cache);
    final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
    router.go('/journey-list');
    await settle(tester);
    await showCover(tester);
    expect(coverPixels(), findsOneWidget);
    final before = cache.requests;
    // 普通组件重建没有读取新的查询投影，不应重复访问文件
    final coverElement = tester.element(tripCover()) as StatelessElement;
    coverElement.markNeedsBuild();
    await settle(tester);
    expect(cache.requests, before);
    await tester.runAsync(() => File(photo.localPath).delete());
    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await tester.runAsync(indicator.onRefresh);
    await settle(tester);
    await showCover(tester);
    expect(cache.requests, greaterThan(before));
    expect(coverText('原图缺失'), findsOneWidget);
    expect(coverPixels(), findsOneWidget);
    expect(
      (await repository.history.summaries(['trip-a']))['trip-a']!.coverId,
      photo.id,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('历史追加分页保留已显示封面投影与需求，不重新读取已有封面', (tester) async {
    final f = await openFixture(tester);
    final photo = (await tester.runAsync(() => f.add('cover-page')))!;
    final repository = TripRepository(f.database.connection);
    await repository.history.setCover('trip-a', photo.id);
    for (var i = 0; i < 29; i++) {
      await addHistoryTrip(f.database, 'page-$i', stamp: i);
    }
    final cache = _CountingCache(f.root);
    await mountApp(tester, f, cache: cache);
    final router = GoRouter.of(tester.element(find.byType(NavigationBar)));
    router.go('/journey-list');
    await settle(tester);
    final vertical = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    await tester.scrollUntilVisible(
      find.text('加载更多旅程'),
      500,
      scrollable: vertical,
    );
    final more = tester
        .widget<TextButton>(find.widgetWithText(TextButton, '加载更多旅程'))
        .onPressed!;
    final position = tester.state<ScrollableState>(vertical).position;
    position.jumpTo(0);
    await settle(tester);
    await showCover(tester);
    expect(coverPixels(), findsOneWidget);
    final item = tester.widget<JourneyCover>(tripCover()).item;
    final before = cache.requests;
    // 先回到已显示封面的范围，再触发已取得的真实“加载更多”回调
    more();
    await settle(tester);
    expect(
      identical(tester.widget<JourneyCover>(tripCover()).item, item),
      isTrue,
    );
    expect(cache.requests, before);
    expect(coverPixels(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

/// 隔离文件与数据库复用 E02 夹具，销毁组件后再释放本轮测试目录
Future<E02Fixture> openFixture(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  final f = (await tester.runAsync(E02Fixture.open))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    tester.binding.imageCache.clear();
    tester.binding.imageCache.clearLiveImages();
    await tester.runAsync(f.dispose);
    tester.view.reset();
  });
  return f;
}

/// 三个正式入口共用同一应用、数据库与缓存，避免重挂载掩盖返回问题
Future<void> mountApp(
  WidgetTester tester,
  E02Fixture fixture, {
  ThumbnailCache? cache,
}) async {
  await tester.pumpWidget(
    YixingApp(
      hasSeenOnboarding: true,
      repository: TripRepository(fixture.database.connection),
      eventRepository: PlaceEventRepository(fixture.database.connection),
      localRecordRepository: LocalRecordRepository(fixture.database.connection),
      mediaRepository: fixture.media,
      thumbnailCache: cache ?? fixture.cache,
    ),
  );
  await settle(tester);
}

Finder tripCover() => find.byWidgetPredicate(
  (widget) => widget is JourneyCover && widget.item?.trip.id == 'trip-a',
);
Finder coverText(String value) =>
    find.descendant(of: tripCover(), matching: find.text(value));
Finder coverPixels() => find.descendant(
  of: tripCover(),
  matching: find.byWidgetPredicate(
    (widget) => widget is RawImage && widget.image != null,
  ),
);
Future<void> showCover(WidgetTester tester) async {
  final vertical = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  await tester.scrollUntilVisible(tripCover(), 160, scrollable: vertical.first);
  await tester.ensureVisible(tripCover());
  await settle(tester);
}

/// 只计数真实缓存请求，普通重建不应重复访问原图或缓存文件
class _CountingCache extends ThumbnailCache {
  _CountingCache(Directory root)
    : super(
        directoryProvider: () async => Directory('${root.path}/counted-cache'),
      );
  int requests = 0;
  @override
  ThumbnailRequest requestThumbnail(ImageMedia media) {
    requests++;
    return super.requestThumbnail(media);
  }
}
