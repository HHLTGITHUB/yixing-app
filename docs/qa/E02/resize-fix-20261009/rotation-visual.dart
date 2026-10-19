// 旋转修复实际 Flutter 截图：隔离 SQLite、自制照片和正式路由
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'support/e02_fixture.dart';
import 'e02_page_test.dart' show settle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    sqfliteFfiInit();
    final font = FontLoader('Roboto');
    font.addFont(
      File(
        'C:/Windows/Fonts/msyh.ttc',
      ).readAsBytes().then(ByteData.sublistView),
    );
    await font.load();
  });
  for (final narrow in [false, true]) {
    testWidgets('实际路由旋转截图 narrow=$narrow', (tester) async {
      final width = narrow ? 360.0 : 390.0;
      final height = narrow ? 800.0 : 844.0;
      final scale = narrow ? 1.3 : 1.0;
      final suffix = narrow ? '360-1.3' : '390-1.0';
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final f = (await tester.runAsync(E02Fixture.open))!;
      await tester.runAsync(() async {
        for (var i = 0; i < 4; i++) {
          await f.add('rotation-photo-$i');
        }
        // 同一条自制测试记录减少长备注，便于同时看到照片网格
        await f.database.connection.update(
          'place_event',
          {'memo': '测试数据：旋转后检查原照片'},
          where: 'id = ?',
          whereArgs: ['event-0'],
        );
      });
      final boundaryKey = GlobalKey();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await settle(tester);
        tester.binding.imageCache.clear();
        tester.binding.imageCache.clearLiveImages();
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.runAsync(f.dispose);
      });
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: YixingApp(
            repository: TripRepository(f.database.connection),
            eventRepository: PlaceEventRepository(f.database.connection),
            localRecordRepository: LocalRecordRepository(f.database.connection),
            mediaRepository: f.media,
            thumbnailCache: f.cache,
            imageImportService: f.importer(),
            hasSeenOnboarding: true,
          ),
        ),
      );
      await settle(tester);
      final router =
          tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
              as GoRouter;
      router.go('/journeys/trip-a/events/event-0');
      await settle(tester);
      final first = find.byType(PhotoThumbnail).first;
      Future<void> capture(String name) async {
        await settle(tester);
        expect(find.text('缩略图无法读取，重试'), findsNothing);
        expect(tester.takeException(), isNull);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          'D:/yixing-app/docs/qa/E02/resize-fix-20261009/screenshots/$name-$suffix.png',
        );
        await tester.runAsync(() async {
          await file.writeAsBytes(png!.buffer.asUint8List());
        });
        print(
          'ROTATION_CAPTURE ${file.path} ${image.width}x${image.height} scale=$scale',
        );
        image.dispose();
      }

      await tester.ensureVisible(first);
      await capture('portrait-detail');
      await tester.tap(first);
      await settle(tester);
      expect(find.text('1 / 4'), findsOneWidget);
      await capture('portrait-preview');
      await tester.binding.handlePopRoute();
      await tester.ensureVisible(first);
      await capture('portrait-return');
      tester.view.physicalSize = Size(height, width);
      await settle(tester);
      await tester.ensureVisible(first);
      await capture('landscape-detail');
      await tester.tap(first);
      await settle(tester);
      expect(find.text('1 / 4'), findsOneWidget);
      await capture('landscape-preview');
      await tester.binding.handlePopRoute();
      await tester.ensureVisible(first);
      await capture('landscape-return');
      tester.view.physicalSize = Size(width, height);
      await settle(tester);
      await tester.ensureVisible(first);
      await capture('portrait-restored');
    });
  }
}
