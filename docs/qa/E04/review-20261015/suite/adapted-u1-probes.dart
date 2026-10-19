// E04 只收紧纵向列表选择器，保留原 2 项故障注入及位置断言
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

// 独立复审探针，只在内存 SQLite 中使用标记测试数据
void main() {
  setUpAll(sqfliteFfiInit);
  for (final target in ['timeline', 'tracks']) {
    testWidgets('图05从中部进入$target后慢速重读保持滚动位置', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      for (var i = 0; i < 25; i++) {
        final stamp = DateTime.utc(
          2026,
          9,
          28,
        ).subtract(Duration(days: i)).millisecondsSinceEpoch;
        await db.connection.insert('trip', {
          'id': 'review-$i',
          'title': '测试数据-第$i段旅程',
          'status': 'ENDED',
          'time_zone': 'Asia/Shanghai',
          'started_at': stamp,
          'ended_at': stamp + 3600000,
          'updated_at': stamp,
        });
      }
      final reads = _DelayedReads(db.connection);
      await tester.pumpWidget(
        YixingApp(hasSeenOnboarding: true,
          repository: TripRepository(reads),
          eventRepository: PlaceEventRepository(db.connection),
          localRecordRepository: LocalRecordRepository(db.connection),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, '旅程'));
      await tester.pumpAndSettle();
      final action = find.byKey(ValueKey('journey-review-10-$target'));
      final listScroll = find.descendant(
        of: find.byType(JourneyListPage),
        matching: find.byWidgetPredicate((widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down),
      );
      await tester.scrollUntilVisible(action, 350, scrollable: listScroll);
      await tester.pumpAndSettle();
      final before = tester.state<ScrollableState>(listScroll).position.pixels;
      expect(before, greaterThan(1000));
      await tester.tap(action);
      await tester.pumpAndSettle();
      // 保持一次正常读延迟跨过绘制帧，验证返回过程中真实的加载分支
      reads.pending = Completer<void>();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      reads.pending!.complete();
      reads.pending = null;
      await tester.pumpAndSettle();
      final after = tester.state<ScrollableState>(listScroll).position.pixels;
      debugPrint('独立审查 $target：返回前=$before，返回后=$after');
      expect(after, closeTo(before, 1), reason: '未删除任何数据时返回应保留原卡片位置');
      expect(tester.takeException(), isNull);
    });
  }
}

// 只延迟查询，不替换业务状态或查询结果
class _DelayedReads implements Database {
  _DelayedReads(this.database);
  @override
  final Database database;
  Completer<void>? pending;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    final gate = pending;
    if (gate != null) await gate.future;
    return database.query(
      table,
      distinct: distinct,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      groupBy: groupBy,
      having: having,
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) => database.rawQuery(sql, arguments);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
