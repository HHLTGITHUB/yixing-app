import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'e04_history_page_test.dart'
    show historyPosition, scrollTo, cityDropdown;
import 'e04_history_repository_test.dart' show addHistoryTrip, addHistoryEvent;
import 'e05_cleanup_test.dart' show CleanupFixture, first;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  testWidgets('真实清理返回保留搜索城市、第二页和滚动上下文，目标明确且统计重读', (tester) async {
    final f = CleanupFixture();
    late File media;
    await tester.runAsync(() async {
      await f.open();
      for (var i = 0; i < 68; i++) {
        final id = 'trip-${i.toString().padLeft(3, '0')}';
        await addHistoryTrip(f.db, id, title: '测试数据 行程 $id');
        await f.db.connection.update(
          'trip',
          {'city_name': '杭州'},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      await addHistoryEvent(f.db, 'etrip-045', 'trip-045');
      media = await f.add(first, trip: 'trip-045');
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.close);
    });
    final cleanup = f.service();
    await tester.pumpWidget(
      YixingApp(
        hasSeenOnboarding: true,
        repository: TripRepository(f.db.connection, cleanup: cleanup),
        eventRepository: PlaceEventRepository(
          f.db.connection,
          cleanup: cleanup,
        ),
        localRecordRepository: LocalRecordRepository(f.db.connection),
      ),
    );
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(NavigationBar))).go('/journey-list');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('history-search')), '行程');
    cityDropdown(tester).onChanged!((city: '杭州', unmarked: false));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('加载更多旅程'));
    await tester.tap(find.text('加载更多旅程'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('测试数据 行程 trip-045'));
    final before = historyPosition(tester).pixels;
    await tester.tap(find.text('测试数据 行程 trip-045'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('删除旅程')));
    await tester.pumpAndSettle();
    expect(find.textContaining('系统相册原件不受影响'), findsOneWidget);
    await tester.runAsync(
      () => tester.tap(find.widgetWithText(FilledButton, '删除旅程')),
    );
    for (var i = 0; i < 300; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
      if (cleanup.lastResult != null &&
          find.byKey(const Key('history-search')).evaluate().isNotEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
    expect(historyPosition(tester).pixels, closeTo(before, 1));
    expect(await tester.runAsync(media.exists), isFalse);
    expect(
      (await f.db.connection.query(
        'trip',
        where: "id = 'trip-045'",
      )).single['deleted_at'],
      isNotNull,
    );
    expect(
      (await f.db.connection.query(
        'trip',
        where: "id = 'trip-046'",
      )).single['deleted_at'],
      isNull,
    );
    expect(find.text('测试数据 行程 trip-045'), findsNothing);
    historyPosition(tester).jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('history-search')))
          .controller!
          .text,
      '行程',
    );
    expect(cityDropdown(tester).value, (city: '杭州', unmarked: false));
    expect(find.textContaining('共 67 段可查看旅程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
