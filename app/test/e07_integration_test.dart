// E07 正式入口集成验收：全部数据、媒体和保存目录均为本轮新建隔离临时目录
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/backup_saver.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/domain/trip.dart';
import 'package:yixing_app/features/journeys/presentation/journey_cover.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/local_media_cleanup.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/presentation/photo_preview_page.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import 'support/e02_fixture.dart' show E02Picker;
import 'support/e03_fixture.dart' show E03Picker, E03Platform;

/// 时间线、媒体和备份共用同一隔离目录，封面选择读取真实生成图片
class E07Fixture {
  E07Fixture(this.root, this.database);

  final Directory root;
  final AppDatabase database;
  final gate = MediaPickerGate();
  late final cleanup = LocalMediaCleanup(
    database: database.connection,
    databasePath: database.path,
    pickerGate: gate,
    supportDirectory: () async => root,
    cacheDirectory: () async => Directory(p.join(root.path, 'cache')),
  );
  late final media = MediaRepository(database.connection);
  late final trips = TripRepository(database.connection, cleanup: cleanup);
  late final events = PlaceEventRepository(
    database.connection,
    cleanup: cleanup,
  );
  late final records = LocalRecordRepository(database.connection);
  late final cache = ThumbnailCache(
    directoryProvider: () async => Directory(p.join(root.path, 'thumbs')),
  );
  late final videoPlatform = E03Platform()
    ..coverAction = (_, _) async =>
        File('../docs/qa/E01/fixtures/e01-landscape.png').readAsBytes();
  late final videoCache = VideoCoverCache(
    platform: videoPlatform,
    directoryProvider: () async => Directory(p.join(root.path, 'video-covers')),
  );
  late final images = ImageImportService(
    repository: media,
    picker: E02Picker(null),
    store: LocalImageStore(
      directoryProvider: () async => Directory(p.join(root.path, 'imports')),
      journalPath: p.join(root.path, 'image.json'),
    ),
  );
  late final videos = VideoImportService(
    repository: media,
    picker: E03Picker(),
    store: LocalVideoStore(
      directoryProvider: () async =>
          Directory(p.join(root.path, 'video-imports')),
      journalPath: p.join(root.path, 'video.json'),
    ),
    platform: videoPlatform,
    imageService: images,
    pickerGate: gate,
  );

  static Future<E07Fixture> open() async {
    final root = await Directory.systemTemp.createTemp(
      'yixing-e07-integration-',
    );
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(root.path, 'test.sqlite'),
    );
    return E07Fixture(root, database);
  }

  Future<void> trip(
    String id, {
    required TripStatus status,
    required String title,
    String? city,
    int startedAt = 1777597200000, // 2026-05-01 09:00 UTC
    int? endedAt = 1777770000000, // 2026-05-03 09:00 UTC
  }) => database.connection.insert('trip', {
    'id': id,
    'title': title,
    'status': switch (status) {
      TripStatus.active => 'ACTIVE',
      TripStatus.paused => 'PAUSED',
      TripStatus.ended => 'ENDED',
    },
    'time_zone': 'Asia/Shanghai',
    'city_name': city,
    'started_at': startedAt,
    'ended_at': status == TripStatus.ended ? endedAt : null,
    'updated_at': status == TripStatus.ended ? endedAt : startedAt,
  });

  Future<void> event(
    String id, {
    required String tripId,
    required String name,
    required int arrivedAt,
    int? departedAt,
    String? memo,
  }) => database.connection.insert('place_event', {
    'id': id,
    'trip_id': tripId,
    'place_name': name,
    'category': 'SIGHT',
    'source': 'MANUAL',
    'confirmation': 'CONFIRMED',
    'coordinate_system': 'WGS84',
    'arrived_at': arrivedAt,
    'departed_at': departedAt,
    'memo': memo,
    'updated_at': arrivedAt,
  });

  File sourceImage() => File('../docs/qa/E01/fixtures/e01-landscape.png');

  Future<File> image(
    String id, {
    required String tripId,
    required String eventId,
    int sortOrder = 0,
    File? shared,
  }) async {
    final file =
        shared ?? File(p.join(root.path, 'media', 'images', '$id.png'));
    if (shared == null) {
      await file.parent.create(recursive: true);
      await sourceImage().copy(file.path);
    }
    await database.connection.insert('media', {
      'id': id,
      'trip_id': tripId,
      'event_id': eventId,
      'media_type': 'IMAGE',
      'local_path': file.path,
      'byte_size': await file.length(),
      'content_type': 'image/png',
      'sort_order': sortOrder,
      'updated_at': 1000,
    });
    return file;
  }

  Future<File> video(
    String id, {
    required String tripId,
    required String eventId,
    int sortOrder = 0,
  }) async {
    final file = File(p.join(root.path, 'media', 'videos', '$id.mp4'));
    await file.parent.create(recursive: true);
    await File(
      '../docs/qa/E03/fixtures/self-made-landscape.mp4',
    ).copy(file.path);
    await database.connection.insert('media', {
      'id': id,
      'trip_id': tripId,
      'event_id': eventId,
      'media_type': 'VIDEO',
      'local_path': file.path,
      'byte_size': await file.length(),
      'content_type': 'video/mp4',
      'sort_order': sortOrder,
      'duration_ms': 2000,
      'video_width': 320,
      'video_height': 180,
      'video_rotation': 0,
      'video_codec': 'h264',
      'updated_at': 1000,
    });
    return file;
  }

  Future<void> cover(String tripId, String mediaId) => database.connection
      .insert('trip_cover', {'trip_id': tripId, 'media_id': mediaId});

  Future<void> dispose() async {
    await database.close();
    final resolved = await root.resolveSymbolicLinks();
    if (!p.basename(resolved).startsWith('yixing-e07-integration-')) {
      throw StateError('拒绝清理隔离范围外目录');
    }
    await Directory(resolved).delete(recursive: true);
  }
}

class E07Saver implements BackupSaver {
  E07Saver(this.directory);
  final Directory directory;
  bool cancelNext = false;
  String? savedPath;
  int attempts = 0;
  @override
  Future<String> destination() async => directory.path;
  @override
  Future<String?> save(BackupArtifact artifact) async {
    attempts++;
    if (cancelNext) {
      cancelNext = false;
      return null;
    }
    savedPath = await saveBackupToDirectory(artifact, directory);
    return savedPath;
  }
}

Widget app(
  E07Fixture f, {
  TripRepository? trips,
  LocalBackupService? backup,
  BackupSaver? saver,
}) => YixingApp(
  hasSeenOnboarding: true,
  repository: trips ?? f.trips,
  eventRepository: f.events,
  localRecordRepository: f.records,
  mediaRepository: f.media,
  imageImportService: f.images,
  videoImportService: f.videos,
  videoCoverCache: f.videoCache,
  thumbnailCache: f.cache,
  backupService: backup,
  backupSaver: saver,
);

GoRouter router(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
        as GoRouter;

// push 生成的是 pageless 路由，配置级 uri 停留在基础页面，取最后一层匹配位置
String route(WidgetTester tester) => router(tester).state.uri.toString();

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await tester.pump(const Duration(milliseconds: 16));
      if (i >= 12 &&
          !tester.binding.hasScheduledFrame &&
          tester.binding.imageCache.pendingImageCount == 0) {
        break;
      }
    }
  });
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await settle(tester);
}

Future<void> tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  // 卡片可能刚露出列表底部并被底栏遮住，滚动到视口上方再点击
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.25);
  // 缩略图仍在读取时圆形进度条不会自行停帧，先让真实 IO 收敛
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

/// 事件卡片内部含照片和视频按钮，统一点标题进入详情避免误触素材
Future<void> openJournalEvent(
  WidgetTester tester,
  String eventId,
  String title,
) async {
  final card = find.byKey(ValueKey('journal-event-$eventId'));
  expect(card, findsOneWidget);
  final titleFinder = find.text(title).last;
  // 整张事件卡可能高于可视区，按标题所在位置滚动才能避开列表裁剪
  await Scrollable.ensureVisible(tester.element(titleFinder), alignment: 0.25);
  await tester.pumpAndSettle();
  await tester.tap(titleFinder);
  await settle(tester);
}

Future<void> back(WidgetTester tester) async {
  // 事件详情使用自定义返回图标，其余页面为系统 BackButton
  final system = find.byType(BackButton);
  final finder = system.evaluate().isNotEmpty
      ? system.last
      : find.byTooltip('返回').last;
  await tester.tap(finder);
  await settle(tester);
}

/// 历史页使用懒加载列表，返回后先滚回顶部才能读取搜索框
Future<void> scrollHistoryTop(WidgetTester tester) async {
  final list = find.byKey(const PageStorageKey('journey-list'));
  for (var i = 0; i < 12; i++) {
    if (find.byKey(const Key('history-search')).evaluate().isNotEmpty) return;
    await tester.drag(list, const Offset(0, 400));
    await settle(tester);
  }
}

/// 触发真实异步导出的按钮不能用 pumpAndSettle 等待持续进度动画
Future<void> tapExport(WidgetTester tester) async {
  final finder = find.text('生成并保存备份');
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

/// 只对下一次读取注入等待或失败，其他调用仍落到真实隔离 SQLite
class E07ControlledDatabase implements Database {
  E07ControlledDatabase(this.database);
  @override
  final Database database;
  Completer<void>? nextGate;
  bool failNext = false;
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
    final gate = nextGate;
    nextGate = null;
    if (gate != null) await gate.future;
    if (failNext) {
      failNext = false;
      throw StateError('测试数据：本机旅程读取失败');
    }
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  for (final capabilities in [(false, false), (false, true), (true, true)]) {
    final (backupAvailable, cleanupAvailable) = capabilities;
    testWidgets('授权与隐私按实际能力说明备份和清理 $capabilities', (tester) async {
      final f = (await tester.runAsync(E07Fixture.open))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(f.dispose);
      });
      // 分别覆盖无能力、仅清理和清理加备份，不以平台名称猜测注入结果
      await tester.pumpWidget(
        YixingApp(
          hasSeenOnboarding: true,
          repository: TripRepository(
            f.database.connection,
            cleanup: cleanupAvailable ? f.cleanup : null,
          ),
          eventRepository: PlaceEventRepository(
            f.database.connection,
            cleanup: cleanupAvailable ? f.cleanup : null,
          ),
          localRecordRepository: f.records,
          mediaRepository: f.media,
          imageImportService: cleanupAvailable ? f.images : null,
          videoImportService: backupAvailable ? f.videos : null,
          thumbnailCache: f.cache,
          videoCoverCache: f.videoCache,
          backupService: backupAvailable
              ? LocalBackupService(
                  database: f.database.connection,
                  pickerGate: f.gate,
                  workspaceDirectory: () async =>
                      Directory(p.join(f.root.path, 'backup-work')),
                )
              : null,
        ),
      );
      await settle(tester);
      router(tester).go('/authorization');
      await settle(tester);
      await tester.scrollUntilVisible(find.text('本机保存与隐私'), 250);
      expect(find.textContaining('普通用户恢复入口尚未开放'), findsOneWidget);
      expect(
        find.textContaining('本机记录页已开放本地备份'),
        backupAvailable ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('本地备份导出尚未开放'),
        backupAvailable ? findsNothing : findsOneWidget,
      );

      router(tester).go('/privacy');
      await settle(tester);
      await tester.scrollUntilVisible(find.text('本地备份'), 250);
      expect(find.textContaining('普通用户恢复入口尚未开放'), findsOneWidget);
      expect(
        find.textContaining('本机记录页已开放本地备份'),
        backupAvailable ? findsOneWidget : findsNothing,
      );
      if (backupAvailable) {
        expect(find.textContaining('可选择已结束旅程'), findsOneWidget);
        expect(find.textContaining('备份文件未加密'), findsOneWidget);
      } else {
        expect(find.textContaining('本地备份导出尚未开放'), findsOneWidget);
      }
      await tester.scrollUntilVisible(find.text('删除与文件清理'), 250);
      expect(
        find.textContaining('按引用分批清理'),
        cleanupAvailable ? findsOneWidget : findsNothing,
      );
      if (cleanupAvailable) {
        expect(find.textContaining('共享文件、使用中文件'), findsOneWidget);
        expect(find.textContaining('失败或未能确认安全的文件'), findsOneWidget);
        expect(find.textContaining('重试文件清理'), findsOneWidget);
        expect(find.textContaining('系统相册原件不受影响'), findsOneWidget);
      }
      expect(find.textContaining('暂不会自动释放'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('三入口导航、创建/暂停/继续/结束、历史搜索与删除返回刷新', (tester) async {
    final f = (await tester.runAsync(E07Fixture.open))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    await tester.pumpWidget(app(f));
    await settle(tester);

    expect(find.text('准备记录新旅程'), findsOneWidget);
    expect(find.text('还没有已结束的旅程'), findsOneWidget);
    expect(find.text('开始旅程'), findsOneWidget);

    // 三个底部入口分别落在正式页面
    await tapText(tester, '旅程');
    expect(find.text('过往旅程'), findsOneWidget);
    expect(find.text('还没有旅程，请返回首页开始旅程'), findsOneWidget);
    await tapText(tester, '我的');
    expect(find.text('把回忆留给自己'), findsOneWidget);
    await tapText(tester, '首页');
    expect(find.text('准备记录新旅程'), findsOneWidget);

    await tapText(tester, '开始旅程');
    expect(find.text('这次，想去哪儿'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '测试数据 · E07 西湖一日');
    await tapText(tester, '创建旅程');
    expect(find.text('当前旅程'), findsOneWidget);
    expect(find.text('测试数据 · E07 西湖一日'), findsOneWidget);
    final created = (await tester.runAsync(f.trips.getCurrent))!;
    expect(created.status, TripStatus.active);
    expect(route(tester), '/journeys/${created.id}');

    await tapText(tester, '暂停旅程');
    expect(
      (await tester.runAsync(f.trips.getCurrent))!.status,
      TripStatus.paused,
    );
    expect(find.text('继续旅程'), findsOneWidget);

    await tapText(tester, '继续旅程');
    expect(
      (await tester.runAsync(f.trips.getCurrent))!.status,
      TripStatus.active,
    );

    await tapText(tester, '结束旅程');
    expect(find.text('结束这段旅程？'), findsOneWidget);
    await tapText(tester, '确认结束');
    expect(find.text('旅程摘要'), findsOneWidget);
    expect((await tester.runAsync(f.trips.getCurrent)), isNull);
    expect(
      (await tester.runAsync(f.trips.listEnded))!.single.status,
      TripStatus.ended,
    );

    await tester.tap(find.byTooltip('返回'));
    await settle(tester);
    expect(find.text('准备记录新旅程'), findsOneWidget);

    await tapText(tester, '旅程');
    expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('history-search')), '不存在的关键词');
    await settle(tester);
    expect(find.text('没有符合条件的旅程'), findsOneWidget);
    await tapText(tester, '清空条件');
    expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('history-search')), '西湖');
    await settle(tester);
    expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);
    await tapKey(tester, ValueKey('journey-${created.id}-timeline'));
    expect(find.text('旅记'), findsWidgets);
    expect(route(tester), '/journeys/${created.id}/journal');

    await back(tester);
    expect(route(tester), '/journey-list');
    await scrollHistoryTop(tester);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('history-search')))
          .controller!
          .text,
      '西湖',
    );
    expect(find.textContaining('共 1 段可查看旅程'), findsOneWidget);

    await tapText(tester, '测试数据 · E07 西湖一日');
    expect(route(tester), '/journeys/${created.id}');
    await tapText(tester, '删除旅程');
    expect(find.text('删除这段旅程？'), findsOneWidget);
    await tapText(tester, '删除旅程');
    await settle(tester);
    expect(route(tester), '/journey-list');
    await scrollHistoryTop(tester);
    expect(find.text('没有符合条件的旅程'), findsOneWidget);
    expect((await tester.runAsync(f.trips.listEnded))!, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空态、加载等待与读取失败重试均由正式首页呈现', (tester) async {
    final f = (await tester.runAsync(E07Fixture.open))!;
    final controlled = E07ControlledDatabase(f.database.connection);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });

    final gate = Completer<void>();
    controlled.nextGate = gate;
    await tester.pumpWidget(app(f, trips: TripRepository(controlled)));
    await tester.pump();
    expect(find.text('正在读取本机旅程…'), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.text('准备记录新旅程'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    controlled.failNext = true;
    await tester.pumpWidget(app(f, trips: TripRepository(controlled)));
    await settle(tester);
    expect(find.text('旅程暂时没有读取成功'), findsOneWidget);
    expect(find.text('统计暂不可用，记录不会因此被清空'), findsOneWidget);
    await tapText(tester, '重新读取');
    expect(find.text('准备记录新旅程'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('旧库多段未结束旅程按冲突状态列出并进入明确旅程', (tester) async {
    final f = (await tester.runAsync(E07Fixture.open))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    // 仅本轮隔离库构造旧版冲突数据，正式库仍有唯一索引与触发器
    await tester.runAsync(() async {
      final db = f.database.connection;
      await db.execute('DROP INDEX IF EXISTS idx_trip_single_open');
      await db.execute('DROP TRIGGER IF EXISTS trip_single_open_insert');
      await db.execute('DROP TRIGGER IF EXISTS trip_single_open_update');
      await f.trip(
        'legacy-active',
        status: TripStatus.active,
        title: '测试数据 · 旧库进行中旅程',
        startedAt: 1777597200000,
      );
      await f.trip(
        'legacy-paused',
        status: TripStatus.paused,
        title: '测试数据 · 旧库暂停旅程',
        startedAt: 1777683600000,
      );
    });
    await tester.pumpWidget(app(f));
    await settle(tester);
    expect(find.text('请确认当前旅程'), findsOneWidget);
    expect(find.text('检测到多段未结束旅程，请逐一确认并结束多余旅程'), findsOneWidget);
    expect(find.text('测试数据 · 旧库进行中旅程'), findsOneWidget);
    expect(find.text('测试数据 · 旧库暂停旅程'), findsOneWidget);

    await tapText(tester, '测试数据 · 旧库暂停旅程');
    expect(route(tester), '/journeys/legacy-paused');
    expect(find.text('当前旅程'), findsOneWidget);
    expect(find.text('测试数据 · 旧库暂停旅程'), findsOneWidget);
    expect(find.text('测试数据 · 旧库进行中旅程'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一 tripId 贯通记录/旅记/事件/照片/视频，计数、封面与排序跨页更新', (tester) async {
    const tripId = 'trip-e07-media';
    const otherTrip = 'trip-e07-other';
    const eventA = 'event-e07-a';
    const eventB = 'event-e07-b';
    const image1 = '00000000-0000-4000-8000-0000000000a1';
    const image2 = '00000000-0000-4000-8000-0000000000a2';
    const video1 = '00000000-0000-4000-8000-0000000000a3';
    final f = (await tester.runAsync(E07Fixture.open))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    await tester.runAsync(() async {
      await f.trip(
        tripId,
        status: TripStatus.ended,
        title: '测试数据 · E07 跨页旅程',
        city: '杭州',
      );
      await f.trip(
        otherTrip,
        status: TripStatus.ended,
        title: '测试数据 · E07 另一段旅程',
        startedAt: 1777000000000,
      );
      await f.event(
        eventA,
        tripId: tripId,
        name: '测试数据 · 湖畔第一站',
        // 两站放在同一旅程日，避免时间线默认只展示最后一天
        arrivedAt: 1777597200000,
        departedAt: 1777600800000,
        memo: '测试数据：同一旅程的备忘录',
      );
      await f.event(
        eventB,
        tripId: tripId,
        name: '测试数据 · 湖畔第二站',
        arrivedAt: 1777618800000,
      );
      await f.event(
        'event-e07-other',
        tripId: otherTrip,
        name: '测试数据 · 不应串入另一旅程',
        arrivedAt: 1777003600000,
      );
      await f.image(image1, tripId: tripId, eventId: eventA, sortOrder: 0);
      await f.image(image2, tripId: tripId, eventId: eventA, sortOrder: 1);
      await f.video(video1, tripId: tripId, eventId: eventA, sortOrder: 2);
      await f.cover(tripId, image1);
    });
    await tester.pumpWidget(app(f));
    await settle(tester);

    router(tester).go('/journey-list');
    await settle(tester);
    expect(find.text('测试数据 · E07 跨页旅程'), findsOneWidget);
    expect(find.text('更换封面'), findsOneWidget);
    // 同时核对页面投影与缩略图输入，仓储回读不能代替跨页刷新断言
    void expectPageCover(String mediaId) {
      final cover = find.byWidgetPredicate(
        (widget) => widget is JourneyCover && widget.item?.trip.id == tripId,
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

    // 先确认旧封面，后续分别验证历史与旅记实际切换到新媒体
    expectPageCover(image1);
    await tapKey(tester, ValueKey('journey-$tripId-timeline'));
    expect(route(tester), '/journeys/$tripId/journal');
    expect(find.text('共 2 张照片'), findsOneWidget);
    expect(find.text('共 1 段视频'), findsOneWidget);
    expect(find.text('测试数据 · 不应串入另一旅程'), findsNothing);

    await openJournalEvent(tester, eventA, '测试数据 · 湖畔第一站');
    expect(route(tester), '/journeys/$tripId/events/$eventA');
    await tester.ensureVisible(find.text('共 2 张'));
    expect(find.text('共 2 张'), findsOneWidget);
    expect(find.text('测试数据 · 不应串入另一旅程'), findsNothing);
    final first = tester.getTopLeft(
      find.byKey(const ValueKey('event-photo-$image1')),
    );
    final second = tester.getTopLeft(
      find.byKey(const ValueKey('event-photo-$image2')),
    );
    expect(first.dx, lessThan(second.dx));

    await tapKey(tester, ValueKey('event-photo-$image1'));
    // 照片预览走 Navigator 页面栈，GoRouter 配置仍停留在事件详情
    expect(find.byType(PhotoPreviewPage), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('photo-next')));
    await settle(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    await back(tester);

    // 仓储保存新顺序后，从预览返回会重读同一事件的真实排序
    await tester.runAsync(() async {
      final images = await f.media.listImages(tripId, eventA);
      await f.media.reorderImages(
        tripId: tripId,
        eventId: eventA,
        expected: images,
        orderedIds: [image2, image1],
      );
    });
    await tapKey(tester, ValueKey('event-photo-$image1'));
    await back(tester);
    final swappedFirst = tester.getTopLeft(
      find.byKey(const ValueKey('event-photo-$image2')),
    );
    final swappedSecond = tester.getTopLeft(
      find.byKey(const ValueKey('event-photo-$image1')),
    );
    expect(swappedFirst.dx, lessThan(swappedSecond.dx));

    // 视频段在地点详情下方，滚到其数量标题后再进入播放
    await tester.scrollUntilVisible(
      find.text('共 1 段'),
      200,
      scrollable: find.descendant(
        of: find.byKey(const Key('place-event-detail-scroll')),
        matching: find.byType(Scrollable),
      ),
      maxScrolls: 30,
    );
    expect(find.text('共 1 段'), findsOneWidget);
    await tapKey(tester, ValueKey('event-video-$video1'));
    expect(route(tester), '/journeys/$tripId/events/$eventA/videos/$video1');
    expect(find.text('当前平台暂不支持视频播放，请在 Android 或 iOS 上查看'), findsOneWidget);
    await back(tester);
    await back(tester);
    expect(route(tester), '/journeys/$tripId/journal');

    // 用页面返回结束列表发起的 push，确保列表 _opening 状态复位
    await back(tester);
    expect(route(tester), '/journey-list');
    await scrollHistoryTop(tester);
    // 旅记页也保留同名按钮，按目标卡片限定避免点到被覆盖的旧页面
    final coverAction = find.descendant(
      of: find.byKey(ValueKey('history-$tripId')),
      matching: find.text('更换封面'),
    );
    final coverButton = find
        .ancestor(of: coverAction.last, matching: find.byType(TextButton))
        .first;
    await Scrollable.ensureVisible(tester.element(coverButton), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(coverButton);
    // 封面页先查库再按需构建列表，等目标照片按钮出现
    await pumpUntil(tester, () => find.text('选择旅程封面').evaluate().isNotEmpty);
    await pumpUntil(
      tester,
      () => find.byKey(ValueKey('choose-cover-$image2')).evaluate().isNotEmpty,
    );
    await tapKey(tester, ValueKey('choose-cover-$image2'));
    await pumpUntil(tester, () => route(tester) == '/journey-list');
    final history = (await tester.runAsync(() => f.trips.history.list()))!;
    expect(
      history.items.singleWhere((e) => e.trip.id == tripId).coverId,
      image2,
    );
    expect(history.items.singleWhere((e) => e.trip.id == tripId).media, 3);
    expect(history.items.singleWhere((e) => e.trip.id == otherTrip).media, 0);
    expectPageCover(image2);

    await tapKey(tester, ValueKey('journey-$tripId-timeline'));
    expect(route(tester), '/journeys/$tripId/journal');
    expect(find.text('更换封面'), findsOneWidget);
    expectPageCover(image2);
    expect(find.text('测试数据 · 不应串入另一旅程'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('删除事件与旅程按共享引用清理，另一旅程文件不受影响', (tester) async {
    const tripId = 'trip-e07-delete';
    const otherTrip = 'trip-e07-keep';
    const sharedMediaA = '00000000-0000-4000-8000-0000000000b2';
    const sharedMediaB = '00000000-0000-4000-8000-0000000000b3';
    const uniqueId = '00000000-0000-4000-8000-0000000000b4';
    final f = (await tester.runAsync(E07Fixture.open))!;
    late File shared;
    late File unique;
    late File kept;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    await tester.runAsync(() async {
      await f.trip(tripId, status: TripStatus.ended, title: '测试数据 · E07 删除旅程');
      await f.trip(
        otherTrip,
        status: TripStatus.ended,
        title: '测试数据 · E07 保留旅程',
        startedAt: 1777100000000,
      );
      await f.event(
        'event-e07-share-a',
        tripId: tripId,
        name: '测试数据 · 共享照片第一站',
        arrivedAt: 1777597200000,
      );
      await f.event(
        'event-e07-share-b',
        tripId: tripId,
        name: '测试数据 · 共享照片第二站',
        arrivedAt: 1777618800000,
      );
      await f.event(
        'event-e07-unique',
        tripId: tripId,
        name: '测试数据 · 独有照片地点',
        arrivedAt: 1777629600000,
      );
      await f.event(
        'event-e07-keep',
        tripId: otherTrip,
        name: '测试数据 · 另一旅程地点',
        arrivedAt: 1777103600000,
      );
      shared = await f.image(
        sharedMediaA,
        tripId: tripId,
        eventId: 'event-e07-share-a',
      );
      await f.image(
        sharedMediaB,
        tripId: tripId,
        eventId: 'event-e07-share-b',
        shared: shared,
      );
      unique = await f.image(
        uniqueId,
        tripId: tripId,
        eventId: 'event-e07-unique',
      );
      kept = await f.image(
        '00000000-0000-4000-8000-0000000000b5',
        tripId: otherTrip,
        eventId: 'event-e07-keep',
      );
    });
    await tester.pumpWidget(app(f));
    await settle(tester);
    router(tester).go('/journeys/$tripId/journal');
    await settle(tester);

    await openJournalEvent(tester, 'event-e07-share-a', '测试数据 · 共享照片第一站');
    await tester.tap(find.byTooltip('删除地点记录'));
    await settle(tester);
    await tapText(tester, '确认删除');
    // 返回旅记页发生在真实清理完成后，先等路由回退再查文件
    await pumpUntil(tester, () => route(tester) == '/journeys/$tripId/journal');
    expect(await tester.runAsync(shared.exists), isTrue);
    // 媒体行保留为清理依据，另一事件仍引用同一文件所以原件不删
    final retired = (await tester.runAsync(
      () => f.database.connection.query(
        'media',
        where: 'id = ?',
        whereArgs: [sharedMediaA],
      ),
    ))!;
    expect(retired.single['local_path'], shared.path);
    final stillShared = (await tester.runAsync(
      () => f.database.connection.query(
        'media',
        where: 'id = ?',
        whereArgs: [sharedMediaB],
      ),
    ))!;
    expect(stillShared.single['deleted_at'], isNull);
    expect(stillShared.single['local_path'], shared.path);

    await openJournalEvent(tester, 'event-e07-share-b', '测试数据 · 共享照片第二站');
    await tester.tap(find.byTooltip('删除地点记录'));
    await settle(tester);
    await tapText(tester, '确认删除');
    await pumpUntil(tester, () => route(tester) == '/journeys/$tripId/journal');
    expect(await tester.runAsync(shared.exists), isFalse);
    expect(await tester.runAsync(unique.exists), isTrue);

    router(tester).go('/journeys/$tripId');
    await settle(tester);
    await tapText(tester, '删除旅程');
    expect(find.text('删除这段旅程？'), findsOneWidget);
    await tapText(tester, '删除旅程');
    // 旅程删除同样先完成媒体清理再返回历史列表
    await pumpUntil(tester, () => route(tester) == '/journey-list');
    expect(await tester.runAsync(unique.exists), isFalse);
    expect(await tester.runAsync(kept.exists), isTrue);
    final remaining = (await tester.runAsync(f.trips.listEnded))!;
    expect(remaining.map((e) => e.id), [otherTrip]);
    expect(
      (await tester.runAsync(
        () => f.events.getById(otherTrip, 'event-e07-keep'),
      ))!.placeName,
      '测试数据 · 另一旅程地点',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('备份选择、真实保存、隔离恢复回读与取消保存', (tester) async {
    const tripId = 'trip-e07-backup';
    const image1 = '00000000-0000-4000-8000-0000000000c1';
    const image2 = '00000000-0000-4000-8000-0000000000c2';
    const video1 = '00000000-0000-4000-8000-0000000000c3';
    final f = (await tester.runAsync(E07Fixture.open))!;
    late E07Saver realSaver;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(f.dispose);
    });
    await tester.runAsync(() async {
      final output = Directory(p.join(f.root.path, 'saved'));
      await output.create(recursive: true);
      realSaver = E07Saver(output);
      await f.trip(
        tripId,
        status: TripStatus.ended,
        title: '测试数据 · E07 备份旅程',
        city: '杭州',
      );
      await f.trip(
        'trip-e07-open',
        status: TripStatus.active,
        title: '测试数据 · E07 未结束旅程',
        startedAt: 1777800000000,
      );
      await f.event(
        'event-e07-backup',
        tripId: tripId,
        name: '测试数据 · 西湖边',
        arrivedAt: 1777611600000,
      );
      await f.image(
        image1,
        tripId: tripId,
        eventId: 'event-e07-backup',
        sortOrder: 0,
      );
      await f.image(
        image2,
        tripId: tripId,
        eventId: 'event-e07-backup',
        sortOrder: 1,
      );
      await f.video(
        video1,
        tripId: tripId,
        eventId: 'event-e07-backup',
        sortOrder: 2,
      );
      await f.cover(tripId, image1);
    });
    final service = LocalBackupService(
      database: f.database.connection,
      pickerGate: f.gate,
      workspaceDirectory: () async =>
          Directory(p.join(f.root.path, 'operations')),
    );
    await tester.pumpWidget(app(f, backup: service, saver: realSaver));
    await settle(tester);
    router(tester).go('/records');
    await settle(tester);
    await tapText(tester, '本地备份');
    expect(find.text('测试数据 · E07 备份旅程'), findsOneWidget);
    expect(find.text('未结束，暂不可备份'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.widgetWithText(CheckboxListTile, '测试数据 · E07 未结束旅程'),
          )
          .onChanged,
      isNull,
    );

    tester
        .widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, '测试数据 · E07 备份旅程'),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();
    tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '包含照片原件'))
        .onChanged!(true);
    await tester.pumpAndSettle();
    await tapExport(tester);
    await pumpUntil(tester, () {
      final notice = tester
          .widget<SelectableText>(find.byKey(const Key('backup-notice')))
          .data!;
      return notice.contains('已导出并校验');
    });
    final saved = File(realSaver.savedPath!);
    expect(await tester.runAsync(saved.exists), isTrue);
    final manifest = (await tester.runAsync(
      () => BackupContainer.read(saved),
    ))!;
    expect(manifest['photos'], isTrue);
    expect(manifest['videos'], isFalse);
    expect(
      (manifest['entries'] as List)
          .where((e) => (e as Map)['name'] != 'records.ndjson')
          .length,
      2,
    );

    // 恢复只接受不存在的新目录，父目录已存在
    final restoreRoot = Directory(p.join(f.root.path, 'restored'));
    final restored = (await tester.runAsync(
      () => IsolatedBackupRestore(
        factory: databaseFactoryFfiNoIsolate,
      ).restore(saved, restoreRoot),
    ))!;
    try {
      final readback = (await tester.runAsync(() async {
        final trips = await TripRepository(restored.connection).listEnded();
        final events = await PlaceEventRepository(
          restored.connection,
        ).overview(tripId);
        final media = await MediaRepository(
          restored.connection,
        ).listImages(tripId, 'event-e07-backup');
        final counts = await MediaRepository(
          restored.connection,
        ).tripCounts(tripId);
        final filesExist = <bool>[];
        for (final row in await restored.connection.query('media')) {
          filesExist.add(await File(row['local_path'] as String).exists());
        }
        return (
          trips: trips,
          events: events,
          media: media,
          counts: counts,
          filesExist: filesExist,
        );
      }))!;
      expect(readback.trips.single.title, '测试数据 · E07 备份旅程');
      expect(readback.trips.single.cityName, '杭州');
      expect(readback.events.total, 1);
      expect(readback.media.map((e) => e.id), [image1, image2]);
      expect(readback.counts.videos, 0);
      expect(readback.counts.images, 2);
      expect(readback.filesExist, everyElement(isTrue));
    } finally {
      await tester.runAsync(restored.close);
    }

    // 成功提示变长后按钮被列表懒加载回收，从列表上方拖动避开可选文本再操作取消
    final backupList = find.byType(ListView);
    final dragStart =
        tester.getRect(backupList).topCenter + const Offset(0, 24);
    for (var i = 0; i < 20 && find.text('生成并保存备份').evaluate().isEmpty; i++) {
      await tester.dragFrom(dragStart, const Offset(0, -300));
      await settle(tester);
    }
    expect(find.text('生成并保存备份'), findsOneWidget);
    await tester.ensureVisible(find.text('生成并保存备份'));
    await tester.pump();
    realSaver.cancelNext = true;
    await tapExport(tester);
    await pumpUntil(tester, () {
      final notice = tester
          .widget<SelectableText>(find.byKey(const Key('backup-notice')))
          .data!;
      return notice.contains('已取消保存，未导出备份');
    });
    expect(tester.takeException(), isNull);
  });
}

/// 真实文件/数据库任务在异步区运行后，按页面反馈收敛
Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 300; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    if (ready()) return;
  }
  throw StateError('等待页面反馈超时');
}
