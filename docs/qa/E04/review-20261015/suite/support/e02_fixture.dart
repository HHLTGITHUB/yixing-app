import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';

/// 全部记录和素材位于新建隔离目录，不读取用户库
class E02Fixture {
  E02Fixture(this.root, this.database, this.source);
  final Directory root;
  AppDatabase database;
  final File source;
  MediaRepository get media => MediaRepository(database.connection);
  late final cache = ThumbnailCache(
    directoryProvider: () async => Directory('${root.path}/thumbnails'),
  );
  static Future<E02Fixture> open({int eventCount = 3}) async {
    final root = await Directory.systemTemp.createTemp('yixing-e02-test-');
    final database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${root.path}/test.sqlite',
    );
    for (final id in ['trip-a', 'trip-b']) {
      await database.connection.insert('trip', {
        'id': id,
        'title': '测试数据 · 湖畔漫步 $id',
        'status': 'ENDED',
        'time_zone': 'Asia/Shanghai',
        'started_at': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
        'ended_at': DateTime.utc(2026, 5, 5).millisecondsSinceEpoch,
        'updated_at': DateTime.utc(2026, 5, 5).millisecondsSinceEpoch,
      });
    }
    for (var i = 0; i < eventCount; i++) {
      await database.connection.insert('place_event', {
        'id': 'event-$i',
        'trip_id': i == 2 ? 'trip-b' : 'trip-a',
        'place_name': '测试数据 · 湖畔第$i站',
        'category': i % 2 == 0 ? 'SIGHT' : 'FOOD',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': DateTime.utc(
          2026,
          5,
          i == 1 ? 2 : 1,
          9,
          i,
        ).millisecondsSinceEpoch,
        'departed_at': DateTime.utc(
          2026,
          5,
          i == 1 ? 2 : 1,
          10,
          i,
        ).millisecondsSinceEpoch,
        'memo': i.isEven ? '测试数据：沿着湖边走了一会儿，记录这一路的风景与感受。' * 8 : null,
        'updated_at': DateTime.utc(2026, 5, 5).millisecondsSinceEpoch,
      });
    }
    final source = await File(
      '../docs/qa/E01/fixtures/e01-landscape.png',
    ).copy('${root.path}/source.png');
    return E02Fixture(root, database, source);
  }

  Future<ImageMedia> add(
    String id, {
    String tripId = 'trip-a',
    String eventId = 'event-0',
  }) async {
    final file = await source.copy('${root.path}/$id.png');
    return media.commitImage(
      operationId: id,
      tripId: tripId,
      eventId: eventId,
      localPath: file.path,
      byteSize: await file.length(),
      contentType: 'image/png',
    );
  }

  ImageImportService importer() => ImageImportService(
    repository: media,
    picker: E02Picker(XFile(source.path)),
    store: LocalImageStore(
      directoryProvider: () async => Directory('${root.path}/images'),
      journalPath: '${root.path}/pending.json',
    ),
  );
  Future<void> reopen() async {
    await database.close();
    database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${root.path}/test.sqlite',
    );
  }

  Future<void> dispose() async {
    await database.close();
    await root.delete(recursive: true);
  }
}

class E02Picker implements ImagePickerAdapter {
  E02Picker(this.file);
  final XFile? file;
  @override
  Future<XFile?> pickImage() async => file;
  @override
  Future<XFile?> recoverLostImage() async => null;
}
