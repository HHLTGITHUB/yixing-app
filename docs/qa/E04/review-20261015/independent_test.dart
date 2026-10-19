// 主 Agent 独立复审，所有记录均为隔离测试数据
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip_history.dart';
import 'package:yixing_app/features/journeys/domain/journey_time.dart';
import 'package:yixing_app/features/journeys/presentation/journey_list_page.dart';
import 'package:yixing_app/features/journeys/presentation/trip_selection.dart';
import 'package:yixing_app/features/journeys/presentation/cover_selection_page.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import '../../../../app/test/support/e02_fixture.dart';
import 'baseline_v5_database.dart' as old;

Future<void> trip(
  Database db,
  String id,
  int stamp, {
  String zone = 'UTC',
  String? city,
  bool deleted = false,
}) async {
  await db.insert('trip', {
    'id': id,
    'title': '测试数据 $id',
    'status': 'ENDED',
    'time_zone': zone,
    'started_at': stamp,
    'ended_at': stamp + 1,
    'updated_at': stamp + 1,
    'city_name': city,
    'deleted_at': deleted ? 1 : null,
  });
}

void main() {
  setUpAll(sqfliteFfiInit);
  test('独立日历 oracle：跨年闰日/时区/同时间游标与组合统计', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final rows = <Map<String, Object?>>[];
    var serial = 0;
    for (final center in [
      DateTime.utc(2024, 2, 29),
      DateTime.utc(2026, 1, 1),
      DateTime.utc(2026, 10, 1),
    ]) {
      for (final hours in [
        -169,
        -145,
        -24,
        -8,
        -1,
        0,
        15,
        16,
        23,
        24,
        31,
        32,
        48,
      ]) {
        for (final zone in ['UTC', 'Asia/Shanghai', 'America/New_York', '']) {
          for (final delta in [-1, 0, 1]) {
            final id = 'review-${(serial++).toString().padLeft(4, '0')}';
            final stamp = center
                .add(Duration(hours: hours, milliseconds: delta))
                .millisecondsSinceEpoch;
            final city = serial % 3 == 0
                ? null
                : serial % 3 == 1
                ? '杭州'
                : '未标注城市';
            final deleted = serial % 11 == 0;
            await trip(
              db.connection,
              id,
              stamp,
              zone: zone,
              city: city,
              deleted: deleted,
            );
            rows.add({
              'id': id,
              'stamp': stamp,
              'zone': zone,
              'city': city,
              'deleted': deleted,
            });
          }
        }
      }
    }
    final filters = <TripHistoryFilter>[
      const TripHistoryFilter(),
      const TripHistoryFilter(
        startDate: JourneyDate(2024, 2, 29),
        endDate: JourneyDate(2024, 2, 29),
      ),
      const TripHistoryFilter(endDate: JourneyDate(2026, 1, 1)),
      const TripHistoryFilter(
        startDate: JourneyDate(2026, 1, 1),
        cityName: '杭州',
      ),
      const TripHistoryFilter(unmarkedCity: true),
      const TripHistoryFilter(cityName: '未标注城市'),
      for (final time in [
        DateTime.utc(2026, 1, 1),
        DateTime.utc(2026, 9, 30, 16),
      ])
        for (final period in [
          TripHistoryPeriod.week,
          TripHistoryPeriod.month,
          TripHistoryPeriod.year,
        ])
          TripHistoryFilter(period: period, referenceTime: time),
    ];
    for (final filter in filters) {
      final expected =
          rows.where((r) {
            if (r['deleted'] == true) return false;
            if (filter.unmarkedCity && r['city'] != null) return false;
            if (filter.cityName != null && r['city'] != filter.cityName)
              return false;
            final offset = r['zone'] == 'Asia/Shanghai'
                ? const Duration(hours: 8)
                : Duration.zero;
            final wall = DateTime.fromMillisecondsSinceEpoch(
              r['stamp'] as int,
              isUtc: true,
            ).add(offset);
            final date = DateTime.utc(wall.year, wall.month, wall.day);
            DateTime? start = filter.startDate == null
                ? null
                : DateTime.utc(
                    filter.startDate!.year,
                    filter.startDate!.month,
                    filter.startDate!.day,
                  );
            DateTime? end = filter.endDate == null
                ? null
                : DateTime.utc(
                    filter.endDate!.year,
                    filter.endDate!.month,
                    filter.endDate!.day,
                  );
            if (filter.period != TripHistoryPeriod.all) {
              final now = filter.referenceTime!.add(offset);
              end = DateTime.utc(now.year, now.month, now.day);
              start = switch (filter.period) {
                TripHistoryPeriod.week => end.subtract(const Duration(days: 6)),
                TripHistoryPeriod.month => DateTime.utc(now.year, now.month),
                TripHistoryPeriod.year => DateTime.utc(now.year),
                _ => null,
              };
            }
            return (start == null || !date.isBefore(start)) &&
                (end == null || !date.isAfter(end));
          }).toList()..sort((a, b) {
            final time = (b['stamp'] as int).compareTo(a['stamp'] as int);
            return time != 0
                ? time
                : (a['id'] as String).compareTo(b['id'] as String);
          });
      final repo = TripRepository(db.connection).history;
      for (final limit in [1, 7, 30, 100]) {
        final actual = <String>[];
        TripHistoryCursor? cursor;
        do {
          final page = await repo.list(
            filter: filter,
            after: cursor,
            limit: limit,
          );
          actual.addAll(page.items.map((e) => e.trip.id));
          cursor = page.nextCursor;
          expect(actual.length, lessThanOrEqualTo(rows.length));
        } while (cursor != null);
        expect(
          actual,
          expected.map((r) => r['id']).toList(),
          reason: '${filter.period}/$limit',
        );
      }
      final stats = await repo.statistics(filter);
      expect(stats.trips, expected.length);
      expect(
        stats.cities,
        expected.map((r) => r['city']).whereType<String>().toSet().length,
      );
    }
    print('独立 oracle：${rows.length} 行，${filters.length} 条件 × 4 页长全部核对');
  });

  for (final version in [5, 6]) {
    test('真实开工 v5 建库再从 v$version 升级，非当前库删列伪造', () async {
      final dir = await Directory.systemTemp.createTemp(
        'e04-main-review-migration-',
      );
      final path = '${dir.path}/review.db';
      final original = await old.AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
      );
      final c = original.connection;
      await c.insert('trip', {
        'id': 't',
        'owner_id': '测试用户',
        'title': '测试数据迁移',
        'status': 'ENDED',
        'time_zone': 'UTC',
        'started_at': 10,
        'ended_at': 20,
        'updated_at': 30,
        'version': 4,
        'sync_state': 'PENDING',
      });
      await c.insert('place_event', {
        'id': 'e',
        'trip_id': 't',
        'place_name': '测试地点',
        'category': 'FOOD',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': 11,
        'updated_at': 31,
        'version': 3,
        'memo': '测试备忘',
      });
      await c.insert('tracking_segment', {
        'id': 's',
        'trip_id': 't',
        'started_at': 10,
        'ended_at': 19,
        'end_reason': '测试结束',
      });
      await c.insert('track_point', {
        'id': 'p',
        'trip_id': 't',
        'recorded_at': 12,
        'latitude': 30.1,
        'longitude': 120.1,
        'accuracy_meters': 5.0,
        'segment_id': 's',
      });
      await c.insert('tracking_session', {
        'trip_id': 't',
        'enabled': 0,
        'state': 'ENDED',
        'current_segment_id': null,
        'updated_at': 30,
        'error': '测试错误',
      });
      await c.insert('media', {
        'id': 'm',
        'trip_id': 't',
        'event_id': 'e',
        'media_type': 'IMAGE',
        'local_path': '测试路径',
        'byte_size': 7,
        'content_type': 'image/png',
        'sort_order': 9,
        'updated_at': 32,
        'version': 5,
      });
      if (version == 6) {
        // 已交付 v6 的固定 SQL，不引用当前迁移函数
        await c.execute(
          'CREATE UNIQUE INDEX idx_media_trip_identity ON media(id, trip_id)',
        );
        await c.execute(
          'CREATE TABLE trip_cover(trip_id TEXT PRIMARY KEY REFERENCES trip(id), media_id TEXT NOT NULL, FOREIGN KEY(media_id, trip_id) REFERENCES media(id, trip_id))',
        );
        await c.execute(
          'CREATE INDEX idx_trip_history ON trip(started_at DESC, id) WHERE deleted_at IS NULL',
        );
        await c.execute(
          'CREATE INDEX idx_event_history ON place_event(trip_id, category, id) WHERE deleted_at IS NULL',
        );
        await c.insert('trip_cover', {'trip_id': 't', 'media_id': 'm'});
        await c.setVersion(6);
      }
      final tables = [
        'trip',
        'place_event',
        'media',
        'tracking_segment',
        'track_point',
        'tracking_session',
        if (version == 6) 'trip_cover',
      ];
      final before = {for (final t in tables) t: await c.query(t)};
      await original.close();
      final upgraded = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
      );
      addTearDown(() async {
        await upgraded.close();
        await dir.delete(recursive: true);
      });
      expect(await upgraded.connection.getVersion(), 7);
      for (final t in tables) {
        final result = await upgraded.connection.query(t);
        final projected = [
          for (final row in result)
            {for (final key in before[t]!.first.keys) key: row[key]},
        ];
        expect(projected, before[t], reason: t);
      }
      expect(
        (await upgraded.connection.query('trip')).single['city_name'],
        isNull,
      );
      expect(
        await upgraded.connection.rawQuery('PRAGMA foreign_key_check'),
        isEmpty,
      );
      expect(
        (await upgraded.connection.rawQuery(
          'PRAGMA foreign_keys',
        )).single.values.single,
        1,
      );
      await expectLater(
        upgraded.connection.insert('trip_cover', {
          'trip_id': 'missing',
          'media_id': 'm',
        }),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        (await upgraded.connection.query('trip_cover')).length,
        version == 6 ? 1 : 0,
      );
    });
  }

  for (final stage in ['statistics', 'cities']) {
    testWidgets('慢 $stage 结果不能覆盖较新的搜索', (tester) async {
      final db = await AppDatabase.open(
        factory: databaseFactoryFfiNoIsolate,
        path: inMemoryDatabasePath,
      );
      final selection = TripSelection();
      final gated = ReviewDatabase(db.connection);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        selection.dispose();
        await db.close();
      });
      await trip(db.connection, 'old', 1, city: '旧城');
      await trip(db.connection, 'new', 2, city: '新城');
      await tester.pumpWidget(
        MaterialApp(
          home: JourneyListPage(
            repository: TripRepository(gated),
            selection: selection,
          ),
        ),
      );
      await tester.pumpAndSettle();
      gated.stage = stage;
      gated.gate = Completer<void>();
      await tester.enterText(find.byKey(const Key('history-search')), 'old');
      await tester.pump();
      expect(gated.captured, true);
      await tester.enterText(find.byKey(const Key('history-search')), 'new');
      await tester.pumpAndSettle();
      expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
      gated.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('测试数据 new'), findsOneWidget);
      expect(find.text('测试数据 old'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('保存校验期间退出封面页释放请求且不迟到写库', (tester) async {
    final f = (await tester.runAsync(E02Fixture.open))!;
    final photo = (await tester.runAsync(() => f.add('exit-cover')))!;
    final cache = ReviewCache(f.root);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: CoverSelectionPage(
          tripId: 'trip-a',
          repository: TripRepository(f.database.connection).history,
          cache: cache,
        ),
      ),
    );
    // 缓存被本探针故意阻塞，此时只等待候选查询，不等待旋转进度条停止
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(ValueKey('choose-cover-${photo.id}')));
    await tester.pump();
    expect(cache.requests.length, greaterThanOrEqualTo(2));
    final save = cache.requests.last;
    expect(save.active, true);
    await tester.pumpWidget(const SizedBox());
    expect(cache.requests.every((r) => !r.active), true);
    cache.result.complete(
      CachedThumbnail(f.source.path, originalMissing: false),
    );
    await tester.pumpAndSettle();
    expect(await f.database.connection.query('trip_cover'), isEmpty);
    expect(tester.takeException(), isNull);
  });
}

class ReviewDatabase implements Database {
  ReviewDatabase(this.database);
  @override
  final Database database;
  String? stage;
  Completer<void>? gate;
  bool captured = false;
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
  }) => database.query(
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
  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    final hold =
        !captured &&
        ((stage == 'statistics' && sql.contains('WITH filtered')) ||
            (stage == 'cities' && sql.contains('SELECT DISTINCT city_name')));
    final rows = await database.rawQuery(sql, arguments);
    if (hold) {
      captured = true;
      await gate!.future;
    }
    return rows;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ReviewCache extends ThumbnailCache {
  ReviewCache(Directory directory)
    : super(directoryProvider: () async => directory);
  final result = Completer<CachedThumbnail>();
  final requests = <ThumbnailRequest>[];
  @override
  Future<CachedThumbnail> get(ImageMedia media) => result.future;
  @override
  ThumbnailRequest requestThumbnail(ImageMedia media) {
    final request = super.requestThumbnail(media);
    requests.add(request);
    return request;
  }
}
