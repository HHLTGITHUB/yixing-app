// E06 分页遗漏修复回归，全部使用自制隔离库、素材和异常数据
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';

import 'e06_backup_test.dart' show E06Fixture, photoId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E06Fixture f;
  setUp(() async {
    f = E06Fixture();
    await f.open();
  });
  tearDown(() => f.close());

  for (final id in ['', ' ']) {
    test('选中非法旅程 ID ${id.length} 不返回备份并保留源库', () async {
      await f.db.connection.insert('trip', {
        'id': id,
        'title': '自制异常 ID 测试',
        'status': 'ENDED',
        'time_zone': 'UTC',
        'started_at': 1,
        'ended_at': 2,
        'updated_at': 2,
      });
      await expectLater(
        f.service.create(BackupSelection({id})),
        throwsA(isA<BackupException>()),
      );
      expect(f.gate.busy, false);
      expect(
        (await f.db.connection.query(
          'trip',
          where: 'id = ?',
          whereArgs: [id],
        )).length,
        1,
      );
    });
  }

  for (final table in [
    'place_event',
    'tracking_segment',
    'track_point',
    'media',
  ]) {
    for (final id in [null, '']) {
      test('应包含的 $table ID=$id 必须显式拒绝，不静默漏行', () async {
        final row = Map<String, Object?>.from(
          (await f.db.connection.query(table, limit: 1)).single,
        );
        row['id'] = id;
        await f.db.connection.insert(table, row);
        final before = (await f.db.connection.query(table)).length;
        await expectLater(f.create(), throwsA(isA<BackupException>()));
        expect((await f.db.connection.query(table)).length, before);
        expect(await f.photo.exists(), true);
        expect(f.gate.busy, false);
      });
    }
  }

  test('超过一批未选 NULL 媒体后仍检查所选 NULL 视频', () async {
    final image = Map<String, Object?>.from(
      (await f.db.connection.query(
        'media',
        where: 'id = ?',
        whereArgs: [photoId],
      )).single,
    );
    final batch = f.db.connection.batch();
    for (var i = 0; i < 300; i++) {
      batch.insert('media', {...image, 'id': null});
    }
    final video = Map<String, Object?>.from(
      (await f.db.connection.query(
        'media',
        where: "media_type = 'VIDEO'",
      )).single,
    );
    batch.insert('media', {...video, 'id': null});
    await batch.commit(noResult: true);
    await expectLater(
      f.create(photos: false, videos: true),
      throwsA(isA<BackupException>()),
    );
    expect(f.gate.busy, false);
  });

  test('删除、未选类型和已删除事件的异常媒体按原范围排除', () async {
    final image = Map<String, Object?>.from(
      (await f.db.connection.query(
        'media',
        where: 'id = ?',
        whereArgs: [photoId],
      )).single,
    );
    await f.db.connection.insert('media', {...image, 'id': null});
    await f.db.connection.insert('media', {
      ...image,
      'id': '',
      'deleted_at': 5,
    });
    final event = Map<String, Object?>.from(
      (await f.db.connection.query('place_event', limit: 1)).single,
    );
    await f.db.connection.insert('place_event', {
      ...event,
      'id': 'deleted-test',
      'deleted_at': 5,
    });
    await f.db.connection.insert('place_event', {
      ...event,
      'id': '',
      'deleted_at': 5,
    });
    final video = Map<String, Object?>.from(
      (await f.db.connection.query(
        'media',
        where: "media_type = 'VIDEO'",
      )).single,
    );
    await f.db.connection.insert('media', {
      ...video,
      'id': null,
      'event_id': 'deleted-test',
    });
    final artifact = await f.create(photos: false, videos: true);
    final db = await f.restorer.restore(artifact.file, f.target('excluded'));
    try {
      final media = await db.connection.query('media');
      expect(media.length, 1);
      expect(media.single['media_type'], 'VIDEO');
      expect(
        await db.connection.query(
          'place_event',
          where: 'deleted_at IS NOT NULL',
        ),
        isEmpty,
      );
    } finally {
      await db.close();
    }
  });

  test('跨多批与负 rowid 全量保留业务 ID 和时间排序，内部游标不入包', () async {
    await f.db.connection.execute('UPDATE track_point SET rowid = -1000');
    final batch = f.db.connection.batch();
    for (var i = 0; i < 600; i++) {
      batch.insert('track_point', {
        'id': 'cursor-${(600 - i).toString().padLeft(4, '0')}',
        'trip_id': 'trip-a',
        'recorded_at': 1000 + i,
        'latitude': 0.01,
        'longitude': 0.02,
        'accuracy_meters': 3,
        'segment_id': 'segment-test',
      });
    }
    await batch.commit(noResult: true);
    final before = await f.db.connection.query(
      'track_point',
      orderBy: 'recorded_at, id',
    );
    final artifact = await f.create();
    final extracted = await f.target('extracted').create();
    await BackupContainer.read(
      artifact.file,
      extractTo: (name) async => File(p.join(extracted.path, p.basename(name))),
    );
    final text = await File(
      p.join(extracted.path, 'records.ndjson'),
    ).readAsString();
    for (final line in const LineSplitter().convert(text)) {
      expect(
        (jsonDecode(line) as Map)['row'].containsKey('__backup_rowid'),
        false,
      );
    }
    final db = await f.restorer.restore(artifact.file, f.target('pages'));
    try {
      expect(
        await db.connection.query('track_point', orderBy: 'recorded_at, id'),
        before,
      );
    } finally {
      await db.close();
    }
  });

  test('Unicode 长父路径完整恢复并拒绝同目标重试', () async {
    final parent = Directory(p.join(f.root.path, '中' * 75, '文' * 75, '路' * 75));
    await parent.create(recursive: true);
    final target = Directory(p.join(parent.path, '恢复目标'));
    expect(target.path.length, greaterThan(260));
    final artifact = await f.create();
    final db = await f.restorer.restore(artifact.file, target);
    try {
      expect((await TripRepository(db.connection).listEnded()).length, 1);
      expect((await db.connection.query('media')).length, 2);
    } finally {
      await db.close();
    }
    final reopened = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: db.path,
    );
    try {
      expect((await TripRepository(reopened.connection).listEnded()).length, 1);
    } finally {
      await reopened.close();
    }
    final journal = File(p.join(target.path, 'restore-operation.json'));
    final before = await journal.readAsString();
    await expectLater(
      f.restorer.restore(artifact.file, target),
      throwsA(isA<BackupException>()),
    );
    expect(await journal.readAsString(), before);
  });
}
