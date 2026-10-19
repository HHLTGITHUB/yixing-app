import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/local_media_cleanup.dart';
import 'package:yixing_app/features/media/data/media_file_access.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_import_exception.dart';

import 'e04_history_repository_test.dart' show addHistoryTrip, addHistoryEvent;

/// 全部破坏性验证仅使用本文件创建的临时目录、SQLite 和自制字节
class CleanupFixture {
  late Directory root;
  late AppDatabase db;
  final gate = MediaPickerGate();
  Future<void> Function(File)? remove;
  LocalMediaCleanup service() => LocalMediaCleanup(
    database: db.connection,
    databasePath: db.path,
    pickerGate: gate,
    supportDirectory: () async => root,
    cacheDirectory: () async => Directory(p.join(root.path, 'cache')),
    deleteFile: remove,
  );
  Future<void> open() async {
    root = await Directory.systemTemp.createTemp('yixing-e05-isolated-test-');
    db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(root.path, 'test.sqlite'),
    );
    for (final id in ['a', 'b']) {
      await addHistoryTrip(db, id);
      await addHistoryEvent(db, 'e$id', id);
    }
  }

  Future<File> add(
    String id, {
    String trip = 'a',
    String? path,
    bool video = false,
  }) async {
    final file = File(
      path ??
          p.join(
            root.path,
            'media',
            video ? 'videos' : 'images',
            '$id.${video ? 'mp4' : 'png'}',
          ),
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes([1, 2, 3, 4]);
    await db.connection.insert('media', {
      'id': id,
      'trip_id': trip,
      'event_id': 'e$trip',
      'local_path': file.path,
      'media_type': video ? 'VIDEO' : 'IMAGE',
      'byte_size': 4,
      'content_type': video ? 'video/mp4' : 'image/png',
      'updated_at': 1000,
    });
    return file;
  }

  Future<void> close() async {
    await db.close();
    final resolved = await root.resolveSymbolicLinks();
    if (!p.isWithin(
          await Directory.systemTemp.resolveSymbolicLinks(),
          resolved,
        ) ||
        !p.basename(resolved).startsWith('yixing-e05-isolated-test-')) {
      throw StateError('拒绝清理隔离范围外目录');
    }
    await Directory(resolved).delete(recursive: true);
  }
}

const first = '00000000-0000-4000-8000-000000000001';
const second = '00000000-0000-4000-8000-000000000002';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late CleanupFixture f;
  setUp(() async {
    f = CleanupFixture();
    await f.open();
  });
  tearDown(() => f.close());

  test('事件提交后清理原图派生，保留媒体和稳定封面行，统计排除失效父事件', () async {
    final file = await f.add(first);
    final name = base64Url.encode(utf8.encode(first)).replaceAll('=', '');
    final derived = File(
      p.join(
        f.root.path,
        'cache',
        'yixing-media-thumbnails',
        ThumbnailCache.specification,
        '$name.png',
      ),
    );
    await derived.parent.create(recursive: true);
    for (final suffix in ['', '.json', '.part', '.json.part']) {
      await File('${derived.path}$suffix').writeAsString('测试派生');
    }
    await f.db.connection.insert('trip_cover', {
      'trip_id': 'a',
      'media_id': first,
    });
    final service = f.service();
    await PlaceEventRepository(
      f.db.connection,
      cleanup: service,
    ).delete('a', 'ea');
    expect(await file.exists(), isFalse);
    expect(await derived.exists(), isFalse);
    expect(service.lastResult!.removed, 5);
    expect((await f.db.connection.query('media')).single['deleted_at'], isNull);
    expect(
      (await f.db.connection.query('trip_cover')).single['media_id'],
      first,
    );
    expect((await MediaRepository(f.db.connection).tripCounts('a')).images, 0);
    expect(await f.db.connection.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    await PlaceEventRepository(
      f.db.connection,
      cleanup: service,
    ).delete('a', 'ea');
    expect(service.lastResult!.pending, 0);
  });

  test('共享路径与有效封面保留，最后有效旅程删除后清理，业务行不物理删除', () async {
    final file = await f.add(first);
    await f.add(second, trip: 'b', path: file.path);
    await f.db.connection.insert('trip_cover', {
      'trip_id': 'b',
      'media_id': second,
    });
    final service = f.service();
    final trips = TripRepository(f.db.connection, cleanup: service);
    await trips.deleteEnded('a');
    expect(await file.exists(), isTrue);
    expect(service.lastResult!.retained, 1);
    await trips.deleteEnded('b');
    expect(await file.exists(), isFalse);
    expect((await f.db.connection.query('media')).length, 2);
    expect(
      (await f.db.connection.query(
        'place_event',
      )).every((r) => r['deleted_at'] == null),
      isTrue,
    );
  });

  test('ACTIVE PAUSED 禁删和时间回拨、SQLite 更新失败均不碰文件', () async {
    final file = await f.add(first);
    final trips = TripRepository(f.db.connection, cleanup: f.service());
    for (final status in ['ACTIVE', 'PAUSED']) {
      await f.db.connection.update('trip', {
        'status': status,
        'ended_at': null,
      }, where: "id = 'a'");
      await expectLater(
        trips.deleteEnded('a'),
        throwsA(isA<TripDeletionNotAllowedException>()),
      );
      expect(await file.exists(), isTrue);
    }
    await f.db.connection.update('trip', {
      'status': 'ENDED',
      'ended_at': 3601000,
    }, where: "id = 'a'");
    await expectLater(
      TripRepository(
        f.db.connection,
        cleanup: f.service(),
        clock: () => DateTime.fromMillisecondsSinceEpoch(0),
      ).deleteEnded('a'),
      throwsA(isA<DeviceTimeRollbackException>()),
    );
    await f.db.connection.execute(
      "CREATE TRIGGER fail_delete BEFORE UPDATE ON trip BEGIN SELECT RAISE(ABORT, 'E05 测试故障'); END",
    );
    await expectLater(
      trips.deleteEnded('a'),
      throwsA(isA<TripStorageException>()),
    );
    expect(await file.exists(), isTrue);
  });

  test('文件删除失败部分完成，重建服务后重试幂等，视频封面也清理', () async {
    final file = await f.add(first, video: true);
    final name = base64Url.encode(utf8.encode(first)).replaceAll('=', '');
    final cover = File(
      p.join(f.root.path, 'cache', 'yixing-video-covers', '$name-4-v1.png'),
    );
    await cover.parent.create(recursive: true);
    await cover.writeAsString('测试封面');
    f.remove = (value) async {
      if (value.path == file.path) throw const FileSystemException('测试占用');
      await value.delete();
    };
    final service = f.service();
    await TripRepository(f.db.connection, cleanup: service).deleteEnded('a');
    expect(await file.exists(), isTrue);
    expect(await cover.exists(), isFalse);
    expect(service.lastResult!.pending, 1);
    await f.db.close();
    f.db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(f.root.path, 'test.sqlite'),
    );
    f.remove = null;
    expect((await f.service().run()).pending, 0);
    expect(await file.exists(), isFalse);
    expect((await f.service().run()).removed, 0);
  });

  for (final suffix in [
    'image-import',
    'image-import.tmp',
    'video-import',
    'video-import.tmp',
  ]) {
    test('未完成或损坏日志 $suffix 保护，结算后可重试', () async {
      final file = await f.add(first);
      final journal = File('${f.db.path}.$suffix');
      await journal.writeAsString('测试：不可解析也须保留');
      final service = f.service();
      await TripRepository(f.db.connection, cleanup: service).deleteEnded('a');
      expect(await file.exists(), isTrue);
      expect(service.lastResult!.pending, 1);
      await journal.delete();
      await service.run();
      expect(await file.exists(), isFalse);
    });
  }

  test('占用期间延后，派生任务迟到释放后才能重试，互斥期间不能新增读取', () async {
    final file = await f.add(first);
    final release = MediaFileAccess.use(file.path);
    final service = f.service();
    await TripRepository(f.db.connection, cleanup: service).deleteEnded('a');
    expect(await file.exists(), isTrue);
    expect(service.lastResult!.pending, 1);
    release();
    release();
    final started = Completer<void>();
    final finish = Completer<void>();
    f.remove = (value) async {
      started.complete();
      await finish.future;
      await value.delete();
    };
    final next = f.service();
    final running = next.run();
    await started.future;
    expect(() => MediaFileAccess.use(file.path), throwsStateError);
    final again = next.run();
    finish.complete();
    await Future.wait([running, again]);
    expect(await file.exists(), isFalse);
  });

  test('提交后尚未清理即退出可恢复，分批轮转在重启后继续', () async {
    final a = await f.add(first);
    final b = await f.add(second);
    await TripRepository(f.db.connection).deleteEnded('a');
    expect(await a.exists(), isTrue);
    expect((await f.service().run(limit: 1)).more, isTrue);
    expect(await a.exists(), isFalse);
    expect(await b.exists(), isTrue);
    expect((await f.service().run(limit: 1)).more, isFalse);
    expect(await b.exists(), isFalse);
  });

  test('相对、越界、目录和未知命名保留，缺失文件幂等', () async {
    for (final path in [
      p.join(f.root.path, 'outside', '$first.png'),
      p.join(f.root.path, 'media', 'images', 'unknown.png'),
    ]) {
      final file = await f.add(first, path: path);
      await TripRepository(f.db.connection).deleteEnded('a');
      final result = await f.service().run();
      expect(result.retained, 1);
      expect(await file.exists(), isTrue);
      await f.db.connection.delete('media');
    }
    final file = await f.add(first);
    await f.db.connection.update('media', {'local_path': 'relative.png'});
    expect((await f.service().run()).retained, 1);
    await f.db.connection.update('media', {'local_path': file.path});
    await file.delete();
    await Directory(file.path).create();
    expect((await f.service().run()).retained, 1);
    await Directory(file.path).delete();
    expect((await f.service().run()).pending, 0);
  });

  test('引用无法确认或查询失败保留，不能当作无引用', () async {
    final file = await f.add(first);
    await f.add(second, trip: 'b');
    await f.db.connection.update(
      'media',
      {'local_path': 'unknown-relative.png'},
      where: 'id = ?',
      whereArgs: [second],
    );
    await TripRepository(f.db.connection).deleteEnded('a');
    expect((await f.service().run()).pending, 1);
    expect(await file.exists(), isTrue);
    final service = f.service();
    await f.db.close();
    expect((await service.run()).pending, 1);
    expect(await file.exists(), isTrue);
    f.db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(f.root.path, 'test.sqlite'),
    );
  });

  test('导入互斥时不删除，随后显式重试', () async {
    final file = await f.add(first);
    f.gate.acquire();
    final service = f.service();
    await TripRepository(f.db.connection, cleanup: service).deleteEnded('a');
    expect(await file.exists(), isTrue);
    f.gate.release();
    await service.run();
    expect(await file.exists(), isFalse);
  });

  test('派生文件被其他有效媒体引用时只清理无引用原件', () async {
    final file = await f.add(first);
    final name = base64Url.encode(utf8.encode(first)).replaceAll('=', '');
    final derived = p.join(
      f.root.path,
      'cache',
      'yixing-media-thumbnails',
      ThumbnailCache.specification,
      '$name.png',
    );
    await f.add(second, trip: 'b', path: derived);
    await TripRepository(
      f.db.connection,
      cleanup: f.service(),
    ).deleteEnded('a');
    expect(await file.exists(), isFalse);
    expect(await File(derived).exists(), isTrue);
  });

  test('跨批次记住先前失败，不将最后一批成功报告为全部完成', () async {
    final a = await f.add(first);
    await f.add(second);
    await TripRepository(f.db.connection).deleteEnded('a');
    f.remove = (file) async {
      if (file.path == a.path) throw const FileSystemException('E05 首批故障');
      await file.delete();
    };
    expect((await f.service().run(limit: 1)).pending, 1);
    f.remove = null;
    final lastBatch = await f.service().run(limit: 1);
    expect(lastBatch.more, isFalse);
    expect(lastBatch.pending, 1);
    expect(lastBatch.message, contains('待重试'));
    expect(await a.exists(), isTrue);
    expect((await f.service().run()).pending, 0);
    expect(await a.exists(), isFalse);
  });

  test('可信平台目录别名可解析，但其中共享有效引用仍保留', () async {
    if (!Platform.isWindows) return;
    final target = await Directory(
      p.join(f.root.path, 'system-support'),
    ).create();
    final alias = p.join(f.root.path, 'platform-alias');
    final created = await Process.run('cmd.exe', [
      '/c',
      'mklink',
      '/J',
      alias,
      target.path,
    ]);
    expect(created.exitCode, 0);
    try {
      final file = await f.add(
        first,
        path: p.join(alias, 'media', 'images', '$first.png'),
      );
      await f.add(
        second,
        trip: 'b',
        path: p.join(target.path, 'media', 'images', '$first.png'),
      );
      final cleanup = LocalMediaCleanup(
        database: f.db.connection,
        databasePath: f.db.path,
        pickerGate: f.gate,
        supportDirectory: () async => Directory(alias),
        cacheDirectory: () async => Directory(p.join(f.root.path, 'cache')),
      );
      await TripRepository(f.db.connection, cleanup: cleanup).deleteEnded('a');
      expect(await file.exists(), isTrue);
      expect(cleanup.lastResult!.retained, 1);
      await TripRepository(f.db.connection).deleteEnded('b');
      await cleanup.run(tripId: 'a');
      expect(await file.exists(), isFalse);
    } finally {
      await Link(alias).delete();
    }
  });

  test('目录联接范围外目标和其文件保持，不递归删除父目录', () async {
    if (!Platform.isWindows) return;
    final file = await f.add(first);
    final folder = file.parent;
    final target = p.join(f.root.path, 'junction-target');
    await folder.rename(target);
    final created = await Process.run('cmd.exe', [
      '/c',
      'mklink',
      '/J',
      folder.path,
      target,
    ]);
    expect(created.exitCode, 0, reason: '${created.stderr}');
    try {
      await TripRepository(
        f.db.connection,
        cleanup: f.service(),
      ).deleteEnded('a');
      expect(await file.exists(), isTrue);
      expect(
        await File(p.join(target, p.basename(file.path))).exists(),
        isTrue,
      );
    } finally {
      await Link(folder.path).delete();
    }
  });

  test('真实缩略图生成未结束时延后，释放需求及任务后重试无迟到重建', () async {
    final file = await f.add(first);
    await File('../docs/qa/E01/fixtures/e01-landscape.png').copy(file.path);
    final media = (await MediaRepository(
      f.db.connection,
    ).listImages('a', 'ea')).single;
    final cache = _DelayedCache(
      Directory(p.join(f.root.path, 'cache', 'yixing-media-thumbnails')),
    );
    final request = cache.requestThumbnail(media);
    final settled = request.future.catchError(
      (Object _) => const CachedThumbnail('', originalMissing: true),
    );
    await cache.entered.future;
    final service = f.service();
    await TripRepository(f.db.connection, cleanup: service).deleteEnded('a');
    request.release();
    await service.run();
    expect(await file.exists(), isTrue);
    cache.finish.complete();
    await settled;
    await service.run();
    expect(await file.exists(), isFalse);
    expect(service.lastResult!.pending, 0);
  });

  test('清理占用期间媒体提交和新页面需求安全失败，不产生有效悬空引用', () async {
    final file = await f.add(first);
    final media = (await MediaRepository(
      f.db.connection,
    ).listImages('a', 'ea')).single;
    await TripRepository(f.db.connection).deleteEnded('a');
    final entered = Completer<void>(), finish = Completer<void>();
    f.remove = (value) async {
      entered.complete();
      await finish.future;
      await value.delete();
    };
    final run = f.service().run();
    await entered.future;
    await expectLater(
      MediaRepository(f.db.connection).commitImage(
        operationId: second,
        tripId: 'b',
        eventId: 'eb',
        localPath: file.path,
        byteSize: 4,
        contentType: 'image/png',
      ),
      throwsA(isA<ImageImportException>()),
    );
    final cache = ThumbnailCache(
      directoryProvider: () async =>
          Directory(p.join(f.root.path, 'cache', 'yixing-media-thumbnails')),
    );
    final request = cache.requestThumbnail(media);
    await expectLater(request.future, throwsA(isA<ImageImportException>()));
    request.release();
    finish.complete();
    await run;
    expect((await f.db.connection.query('media')).length, 1);
  });
}

class _DelayedCache extends ThumbnailCache {
  _DelayedCache(Directory directory)
    : super(directoryProvider: () async => directory);
  final entered = Completer<void>(), finish = Completer<void>();
  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    entered.complete();
    await finish.future;
    return super.decodeFile(path, edge);
  }
}
