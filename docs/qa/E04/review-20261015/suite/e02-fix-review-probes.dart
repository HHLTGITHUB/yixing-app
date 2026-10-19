import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:go_router/go_router.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'support/e02_fixture.dart';
import 'e02_page_test.dart' show settle;

// 独立复审探针：全部使用隔离测试库、自制图片及真实生产组件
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
      print(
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
    print(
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
}
