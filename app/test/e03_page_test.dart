import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_detail_page.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'support/e03_fixture.dart';
import 'e03_playback_test.dart' show settleIo;

void main() {
  setUpAll(sqfliteFfiInit);
  late E03Fixture f;
  late VideoImportService service;
  Future<void> seed(WidgetTester tester) async {
    f = (await tester.runAsync(E03Fixture.open))!;
    service = f.service();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settleIo(tester);
      await tester.runAsync(f.base.dispose);
      tester.view.reset();
    });
  }

  Widget page(String event) => MaterialApp(
    home: PlaceEventDetailPage(
      key: const ValueKey('same-detail'),
      tripRepository: TripRepository(f.base.database.connection),
      eventRepository: PlaceEventRepository(f.base.database.connection),
      tripId: 'trip-a',
      eventId: event,
      mediaRepository: f.base.media,
      videoImportService: service,
      videoCoverCache: VideoCoverCache(
        platform: f.platform,
        directoryProvider: () async => f.base.root,
      ),
    ),
  );
  testWidgets('页面切换目标后迟到导入仍保存原事件，新页计数不被覆盖', (tester) async {
    await seed(tester);
    final selection = Completer<XFile?>();
    f.picker.next = () => selection.future;
    await tester.pumpWidget(page('event-0'));
    await settleIo(tester);
    expect(f.picker.calls, 0);
    await tester.ensureVisible(find.byKey(const Key('add-video')));
    await tester.tap(find.byKey(const Key('add-video')));
    await settleIo(tester);
    expect(f.picker.calls, 1);
    await tester.pumpWidget(page('event-1'));
    await settleIo(tester);
    selection.complete(XFile(f.source.path));
    // 等待实际导入结算，不能以一次固定帧数推断文件及事务已完成
    for (var attempt = 0; attempt < 50 && service.busy; attempt++) {
      await settleIo(tester);
    }
    expect(service.busy, isFalse);
    await settleIo(tester);
    expect(find.text('共 0 段'), findsOneWidget);
    expect(
      (await tester.runAsync(
        () => f.base.media.listVideos('trip-a', 'event-0'),
      ))!,
      hasLength(1),
    );
    expect(
      (await tester.runAsync(
        () => f.base.media.listVideos('trip-a', 'event-1'),
      ))!,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('添加入口只响应主动操作，重复点击一次，取消保持真实零段', (tester) async {
    await seed(tester);
    final selection = Completer<XFile?>();
    f.picker.next = () => selection.future;
    await tester.pumpWidget(page('event-0'));
    await settleIo(tester);
    expect(f.picker.calls, 0);
    await tester.ensureVisible(find.byKey(const Key('add-video')));
    await tester.tap(find.byKey(const Key('add-video')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('add-video')));
    await settleIo(tester);
    expect(f.picker.calls, 1);
    selection.complete(null);
    await settleIo(tester);
    expect(find.text('共 0 段'), findsOneWidget);
    expect(find.text('已取消选择视频'), findsOneWidget);
  });
}
