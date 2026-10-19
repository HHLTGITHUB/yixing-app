import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_platform.dart';
import 'package:yixing_app/features/media/domain/video_media.dart';

// 仅复用临时目录和种子数据构造，所有场景与断言由本轮独立定义
import '../../../../app/test/e05_cleanup_test.dart'
    show CleanupFixture, first, second;

String mediaId(int index) =>
    '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late CleanupFixture f;
  setUp(() async {
    f = CleanupFixture();
    await f.open();
  });
  tearDown(() => f.close());

  test('事件事务失败不清理，重试提交仅更新事件删除字段', () async {
    final file = await f.add(first);
    final mediaBefore = await f.db.connection.query('media');
    final tripBefore = await f.db.connection.query('trip');
    final eventBefore = (await f.db.connection.query(
      'place_event',
      where: "id = 'ea'",
    )).single;
    var deletionCalls = 0;
    // 删除回调内不访问被清理事务占用的连接，用文件计数确认调用
    f.remove = (file) async {
      deletionCalls++;
      await file.delete();
    };
    final cleanup = f.service();
    final repository = PlaceEventRepository(f.db.connection, cleanup: cleanup);
    await f.db.connection.execute(
      "CREATE TRIGGER e05_review_abort BEFORE UPDATE ON place_event BEGIN SELECT RAISE(ABORT, '隔离事件故障'); END",
    );
    await expectLater(
      repository.delete('a', 'ea'),
      throwsA(isA<PlaceEventStorageException>()),
    );
    expect(deletionCalls, 0);
    expect(await file.exists(), isTrue);
    expect(await f.db.connection.query('media'), mediaBefore);
    await f.db.connection.execute('DROP TRIGGER e05_review_abort');
    await repository.delete('a', 'ea');
    expect(await file.exists(), isFalse);
    expect(deletionCalls, 1);
    expect(await f.db.connection.query('media'), mediaBefore);
    expect(await f.db.connection.query('trip'), tripBefore);
    final eventAfter = Map<String, Object?>.of(
      (await f.db.connection.query('place_event', where: "id = 'ea'")).single,
    );
    expect(eventAfter['deleted_at'], isNotNull);
    eventAfter['deleted_at'] = eventBefore['deleted_at'];
    eventAfter['updated_at'] = eventBefore['updated_at'];
    expect(eventAfter, eventBefore);
  });

  test('105 条真实候选分批保留前批失败，游标前新候选在下一轮覆盖', () async {
    final files = <File>[];
    for (var i = 1; i <= 105; i++) {
      files.add(await f.add(mediaId(i)));
    }
    final insertedBeforeCursor = await f.add(mediaId(0), trip: 'b');
    await TripRepository(f.db.connection).deleteEnded('a');
    var failFirst = true;
    f.remove = (file) async {
      if (file.path == files.first.path && failFirst) {
        throw const FileSystemException('隔离首批失败');
      }
      await file.delete();
    };
    final firstBatch = await f.service().run();
    expect(firstBatch.more, isTrue);
    expect(firstBatch.pending, 1);
    expect(firstBatch.removed, 99);
    // 新删除的另一旅程位于当前游标之前，必须在下一轮重新纳入
    await TripRepository(f.db.connection).deleteEnded('b');
    failFirst = false;
    final secondBatch = await f.service().run();
    expect(secondBatch.more, isFalse);
    expect(secondBatch.pending, 1);
    expect(secondBatch.removed, 5);
    expect(secondBatch.message, contains('待重试'));
    expect(await files.first.exists(), isTrue);
    expect(await insertedBeforeCursor.exists(), isTrue);
    final thirdBatch = await f.service().run();
    expect(thirdBatch.removed, 2);
    expect(thirdBatch.more, isTrue);
    final fourthBatch = await f.service().run();
    expect(fourthBatch.more, isFalse);
    expect(fourthBatch.pending, 0);
    expect((await f.db.connection.query('media')).length, 106);
    for (final file in [...files, insertedBeforeCursor]) {
      expect(await file.exists(), isFalse);
    }
  });

  test('损坏游标不授予有效媒体删除权，重建后仅清理已删除候选', () async {
    final deleted = await f.add(first);
    final live = await f.add(second, trip: 'b');
    await TripRepository(f.db.connection).deleteEnded('a');
    await File('${f.db.path}.media-cleanup-cursor').writeAsString(
      jsonEncode({'after': '../../outside', 'pending': -20, 'retained': 0}),
    );
    final result = await f.service().run();
    expect(result.pending, 0);
    expect(await deleted.exists(), isFalse);
    expect(await live.exists(), isTrue);
    expect((await f.db.connection.query('media')).length, 2);
  });

  test('日志路径是目录时保留文件，目录移除后有限重试恢复', () async {
    final file = await f.add(first);
    final journal = Directory('${f.db.path}.image-import.tmp');
    await journal.create();
    final cleanup = f.service();
    await TripRepository(f.db.connection, cleanup: cleanup).deleteEnded('a');
    expect(cleanup.lastResult!.pending, greaterThan(0));
    expect(await file.exists(), isTrue);
    await journal.delete();
    expect((await cleanup.run()).pending, 0);
    expect(await file.exists(), isFalse);
  });

  test('预览取消后实际解码仍占用，完成后清理且迟到像素不交付', () async {
    final file = await f.add(first);
    await File('../docs/qa/E01/fixtures/e01-landscape.png').copy(file.path);
    final media = (await MediaRepository(
      f.db.connection,
    ).listImages('a', 'ea')).single;
    final cache = DelayedPreview(f.root);
    final request = cache.requestPreview(media);
    final failed = expectLater(request.future, throwsA(anything));
    await cache.entered.future;
    request.release();
    await TripRepository(f.db.connection).deleteEnded('a');
    final cleanup = f.service();
    expect((await cleanup.run()).pending, 1);
    expect(await file.exists(), isTrue);
    cache.finish.complete();
    await failed;
    expect((await cleanup.run()).pending, 0);
    expect(await file.exists(), isFalse);
  });

  test('视频封面取消后仍保护进行中任务，完成后清理原件和所有新派生文件', () async {
    final file = await f.add(first, video: true);
    final media = (await MediaRepository(
      f.db.connection,
    ).listVideos('a', 'ea')).single;
    final platform = DelayedVideoCover();
    final cache = VideoCoverCache(
      platform: platform,
      directoryProvider: () async =>
          Directory(p.join(f.root.path, 'cache', 'yixing-video-covers')),
    );
    final request = cache.request(media);
    await platform.entered.future;
    request.release();
    await TripRepository(f.db.connection).deleteEnded('a');
    final cleanup = f.service();
    expect((await cleanup.run()).pending, 1);
    expect(await file.exists(), isTrue);
    platform.finish.complete();
    final cover = File(await request.future);
    expect(await cover.exists(), isTrue);
    final result = await cleanup.run();
    expect(result.pending, 0);
    expect(result.removed, 3);
    expect(await file.exists(), isFalse);
    expect(await cover.exists(), isFalse);
    expect(await File('${cover.path}.source').exists(), isFalse);
  });

  test('并发两范围删除各自结算，暂停文件操作不抢占后续删除反馈', () async {
    final a = await f.add(first);
    final b = await f.add(second, trip: 'b');
    final entered = Completer<void>(), finish = Completer<void>();
    f.remove = (file) async {
      if (file.path == a.path) {
        entered.complete();
        await finish.future;
      }
      await file.delete();
    };
    final cleanup = f.service();
    final repository = TripRepository(f.db.connection, cleanup: cleanup);
    final firstDelete = repository.deleteEnded('a');
    await entered.future;
    final secondDelete = repository.deleteEnded('b');
    expect(await b.exists(), isTrue);
    finish.complete();
    await Future.wait([firstDelete, secondDelete]);
    expect(await a.exists(), isFalse);
    expect(await b.exists(), isFalse);
    expect(cleanup.lastResult!.pending, 0);
    expect(cleanup.lastResult!.removed, 1);
    expect(
      (await f.db.connection.query(
        'trip',
      )).every((row) => row['deleted_at'] != null),
      isTrue,
    );
  });
}

class DelayedPreview extends ThumbnailCache {
  DelayedPreview(Directory root)
    : super(
        directoryProvider: () async =>
            Directory(p.join(root.path, 'cache', 'yixing-media-thumbnails')),
      );
  final entered = Completer<void>(), finish = Completer<void>();
  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    entered.complete();
    await finish.future;
    return super.decodeFile(path, edge);
  }
}

class DelayedVideoCover implements VideoPlatform {
  final entered = Completer<void>(), finish = Completer<void>();
  @override
  bool get supported => true;
  @override
  Future<VideoMetadata> inspect(String path) =>
      throw UnimplementedError('独立探针不调用元数据读取');
  @override
  Future<Uint8List> cover(String path, int maxEdge) async {
    entered.complete();
    await finish.future;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff445566), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(8, 8);
    try {
      return (await image.toByteData(
        format: ui.ImageByteFormat.png,
      ))!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}
