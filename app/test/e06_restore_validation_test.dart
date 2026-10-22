// E06 P2 修复回归，所有目录、竞态与输入均为自制隔离测试数据
import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

import 'e06_backup_test.dart' show E06Fixture, rewrite;

class RestoreBarrierFile implements File {
  RestoreBarrierFile(this.inner, this.beforeOpen);
  final File inner;
  final Future<void> Function(int count) beforeOpen;
  var count = 0;
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    await beforeOpen(++count);
    return inner.open(mode: mode);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E06Fixture f;
  setUp(() async {
    f = E06Fixture();
    await f.open();
  });
  tearDown(() => f.close());

  final invalid = <(String, String, Object?)>[
    ('trip', 'started_at', 'not-a-time'),
    ('trip', 'updated_at', 0.5),
    ('trip', 'started_at', 8640000000000001),
    ('trip', 'ended_at', -8640000000000001),
    ('trip', 'id', null),
    ('trip', 'id', ''),
    ('trip', 'time_zone', null),
    ('trip', 'title', 42),
    ('place_event', 'arrived_at', 0.5),
    ('place_event', 'departed_at', 'unknown'),
    ('place_event', 'memo', 123),
    ('place_event', 'latitude', '0.01'),
    ('tracking_segment', 'started_at', 0.5),
    ('tracking_segment', 'id', ''),
    ('track_point', 'recorded_at', '123'),
    ('track_point', 'accuracy_meters', '3'),
    ('media', 'id', null),
    ('media', 'id', ' '),
    ('media', 'sort_order', 0.5),
    ('media', 'captured_at', '123'),
    ('media', 'byte_size', '5'),
  ];
  for (var i = 0; i < invalid.length; i++) {
    final item = invalid[i];
    test('按列拒绝非法字段 $i ${item.$1}.${item.$2}', () async {
      final good = await f.create();
      final bad = await rewrite(
        good.file,
        File(p.join(f.root.path, 'bad.yxb')),
        recordChange: (text) {
          final rows = const LineSplitter()
              .convert(text)
              .map((l) => jsonDecode(l) as Map<String, dynamic>)
              .toList();
          (rows.firstWhere((r) => r['table'] == item.$1)['row']
                  as Map)[item.$2] =
              item.$3;
          return '${rows.map(jsonEncode).join('\n')}\n';
        },
      );
      final target = f.target('typed');
      await expectLater(
        f.restorer.restore(bad, target),
        throwsA(isA<BackupException>()),
      );
      expect(
        jsonDecode(
          await File(
            p.join(target.path, 'restore-operation.json'),
          ).readAsString(),
        )['state'],
        'failed',
      );
      expect(await f.photo.exists(), true);
    });
  }

  test('旧未知时区、可空时间、纯文本历史 ID 和未知视频元数据保持兼容', () async {
    await f.db.connection.update(
      'trip',
      {
        'time_zone': 'Legacy/Unknown',
        'ended_at': null,
        'city_name': null,
        'started_at': -8640000000000000,
      },
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await f.db.connection.update('media', {
      'duration_ms': null,
      'video_width': null,
      'video_height': null,
      'video_rotation': null,
      'video_codec': null,
    });
    final artifact = await f.create();
    final db = await f.restorer.restore(artifact.file, f.target('legacy'));
    try {
      final trip = (await TripRepository(db.connection).listEnded()).single;
      expect(trip.id, 'trip-a');
      expect(trip.timeZone, 'Legacy/Unknown');
      expect(trip.endedAt, isNull);
      expect(trip.startedAt.millisecondsSinceEpoch, -8640000000000000);
      expect(
        (await MediaRepository(
          db.connection,
        ).listVideos('trip-a', 'event-0')).single.metadata,
        isNull,
      );
    } finally {
      await db.close();
    }
  });

  test('源库已有不可回读字段不生成完整备份', () async {
    await f.db.connection.update(
      'trip',
      {'started_at': 'broken'},
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    expect(f.gate.busy, false);
  });

  test('目标在容器校验中出现时不认领、不改标记或未知文件', () async {
    final artifact = await f.create();
    final target = f.target('appeared');
    final source = RestoreBarrierFile(artifact.file, (count) async {
      if (count != 1) return;
      await target.create();
      await File(
        p.join(target.path, 'restore-operation.json'),
      ).writeAsString('other-owner');
      await File(p.join(target.path, 'unknown')).writeAsString('keep');
    });
    await expectLater(
      f.restorer.restore(source, target),
      throwsA(isA<BackupException>()),
    );
    expect(
      await File(p.join(target.path, 'restore-operation.json')).readAsString(),
      'other-owner',
    );
    expect(await File(p.join(target.path, 'unknown')).readAsString(), 'keep');
    expect(await File(p.join(target.path, 'yixing.db')).exists(), false);
  });

  test('父目录被同名新目录替换时不向新父目录写恢复内容', () async {
    final artifact = await f.create();
    final parent = await f.target('parent').create();
    final target = Directory(p.join(parent.path, 'target'));
    final source = RestoreBarrierFile(artifact.file, (count) async {
      if (count != 1) return;
      await parent.rename(p.join(f.root.path, 'moved-parent'));
      await parent.create();
      await File(p.join(parent.path, 'sentinel')).writeAsString('keep');
    });
    await expectLater(
      f.restorer.restore(source, target),
      throwsA(isA<BackupException>()),
    );
    expect(await target.exists(), false);
    expect(await File(p.join(parent.path, 'sentinel')).readAsString(), 'keep');
    expect((await parent.list().toList()).length, 1);
  });

  test('父目录在校验中被链接或联接替换时不越界写入', () async {
    final artifact = await f.create();
    final parent = await f.target('link-parent').create();
    final outside = await f.target('outside').create();
    await File(p.join(outside.path, 'sentinel')).writeAsString('keep');
    final link = Link(parent.path);
    var linked = false;
    final source = RestoreBarrierFile(artifact.file, (count) async {
      if (count != 1) return;
      await parent.rename(p.join(f.root.path, 'link-parent-moved'));
      try {
        await link.create(outside.path);
      } on FileSystemException {
        final result = await Process.run('cmd', [
          '/c',
          'mklink',
          '/J',
          link.path,
          outside.path,
        ]);
        expect(result.exitCode, 0);
      }
      linked = true;
    });
    try {
      await expectLater(
        f.restorer.restore(source, Directory(p.join(parent.path, 'target'))),
        throwsA(isA<BackupException>()),
      );
      expect(
        await File(p.join(outside.path, 'sentinel')).readAsString(),
        'keep',
      );
      expect((await outside.list().toList()).length, 1);
    } finally {
      if (linked) await link.delete();
    }
  });

  test('已认领目标在落盘后被替换时不写失败日志到未知目标', () async {
    final artifact = await f.create();
    final target = f.target('replaced'), moved = f.target('owned-moved');
    await expectLater(
      f.restorer.restore(
        artifact.file,
        target,
        checkpoint: (stage) async {
          if (stage != 'files') return;
          await target.rename(moved.path);
          await target.create();
          await File(
            p.join(target.path, 'restore-operation.json'),
          ).writeAsString('other-owner');
        },
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      await File(p.join(target.path, 'restore-operation.json')).readAsString(),
      'other-owner',
    );
    expect(await File(p.join(target.path, 'yixing.db')).exists(), false);
    expect(
      jsonDecode(
        await File(p.join(moved.path, 'restore-operation.json')).readAsString(),
      )['state'],
      'preparing',
    );
  });

  test('已认领日志被替换后不提交、不覆盖未知日志', () async {
    final artifact = await f.create();
    final target = f.target('journal-replaced');
    await expectLater(
      f.restorer.restore(
        artifact.file,
        target,
        checkpoint: (stage) async {
          if (stage == 'files') {
            await File(
              p.join(target.path, 'restore-operation.json'),
            ).writeAsString('other-owner');
          }
        },
      ),
      throwsA(isA<BackupException>()),
    );
    expect(
      await File(p.join(target.path, 'restore-operation.json')).readAsString(),
      'other-owner',
    );
    expect(await File(p.join(target.path, 'yixing.db')).exists(), false);
  });

  test('并发出现的媒体子树不能被复用或覆盖', () async {
    final artifact = await f.create();
    final target = f.target('media-appeared');
    final source = RestoreBarrierFile(artifact.file, (count) async {
      if (count != 2) return;
      final unknown = Directory(p.join(target.path, 'media', 'images'));
      await unknown.create(recursive: true);
      await File(p.join(unknown.path, 'sentinel')).writeAsString('keep');
    });
    await expectLater(
      f.restorer.restore(source, target),
      throwsA(isA<BackupException>()),
    );
    expect(
      await File(
        p.join(target.path, 'media', 'images', 'sentinel'),
      ).readAsString(),
      'keep',
    );
    expect(await File(p.join(target.path, 'yixing.db')).exists(), false);
  });

  test('并发出现的有效数据库不能被打开或写入', () async {
    final artifact = await f.create();
    final target = f.target('database-appeared');
    final file = File(p.join(target.path, 'yixing.db'));
    String? originalHash;
    AppDatabase? restored;
    var rejected = false;
    try {
      restored = await f.restorer.restore(
        artifact.file,
        target,
        checkpoint: (stage) async {
          if (stage != 'files') return;
          final unknown = await AppDatabase.open(
            factory: databaseFactoryFfiNoIsolate,
            path: file.path,
          );
          await unknown.close();
          originalHash = await BackupContainer.hash(file);
        },
      );
    } on BackupException {
      rejected = true;
    } finally {
      await restored?.close();
    }
    final afterHash = await BackupContainer.hash(file);
    debugPrint(
      'E06_DATABASE_CLAIM ${jsonEncode({'rejected': rejected, 'unknownDatabaseUnchanged': afterHash == originalHash})}',
    );
    expect(rejected, true);
    expect(originalHash, isNotNull);
    expect(afterHash, originalHash);
    expect(await f.photo.exists(), true);
  });
}
