// E06 所有数据、自制照片/视频和故障仅在临时隔离目录中使用
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/backup_saver.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/local_media_cleanup.dart';
import 'package:yixing_app/features/media/data/media_file_access.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/tracking/data/tracking_repository.dart';

import 'support/e02_fixture.dart';

const photoId = '00000000-0000-4000-8000-000000000061';
const videoId = '00000000-0000-4000-8000-000000000062';

class E06Fixture {
  late E02Fixture source;
  final gate = MediaPickerGate();
  late File photo, video;
  AppDatabase get db => source.database;
  Directory get root => source.root;
  LocalBackupService get service => LocalBackupService(
    database: db.connection,
    pickerGate: gate,
    workspaceDirectory: () async => Directory(p.join(root.path, 'operations')),
  );
  IsolatedBackupRestore get restorer =>
      IsolatedBackupRestore(factory: databaseFactoryFfiNoIsolate);
  Directory target(String name) => Directory(p.join(root.path, name));
  Future<void> open() async {
    source = await E02Fixture.open();
    await source.add(photoId);
    photo = File(p.join(root.path, 'media', 'images', '$photoId.png'));
    await photo.parent.create(recursive: true);
    await source.source.copy(photo.path);
    await db.connection.update(
      'media',
      {'local_path': photo.path, 'sort_order': 7, 'captured_at': 12345},
      where: 'id = ?',
      whereArgs: [photoId],
    );
    video = File(p.join(root.path, 'media', 'videos', '$videoId.mp4'));
    await video.parent.create(recursive: true);
    await File(
      '../docs/qa/E03/fixtures/self-made-landscape.mp4',
    ).copy(video.path);
    await db.connection.insert('media', {
      'id': videoId,
      'trip_id': 'trip-a',
      'event_id': 'event-0',
      'media_type': 'VIDEO',
      'local_path': video.path,
      'byte_size': await video.length(),
      'content_type': 'video/mp4',
      'updated_at': 1000,
      'sort_order': 3,
      'duration_ms': 2000,
      'video_width': 320,
      'video_height': 180,
      'video_rotation': 0,
      'video_codec': 'h264',
    });
    await db.connection.insert('trip_cover', {
      'trip_id': 'trip-a',
      'media_id': photoId,
    });
    await db.connection.update(
      'trip',
      {'city_name': '隔离测试城'},
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await db.connection.insert('tracking_segment', {
      'id': 'segment-test',
      'trip_id': 'trip-a',
      'started_at': 100,
      'ended_at': 300,
      'end_reason': 'ENDED',
    });
    await db.connection.insert('track_point', {
      'id': 'point-test',
      'trip_id': 'trip-a',
      'recorded_at': 200,
      'latitude': 0.01,
      'longitude': 0.02,
      'accuracy_meters': 3,
      'segment_id': 'segment-test',
    });
    await db.connection.insert('tracking_session', {
      'trip_id': 'trip-a',
      'enabled': 1,
      'state': 'RECORDING',
      'current_segment_id': 'segment-test',
      'updated_at': 200,
    });
  }

  Future<BackupArtifact> create({bool photos = true, bool videos = true}) =>
      service.create(
        BackupSelection({'trip-a'}, photos: photos, videos: videos),
      );
  Future<void> close() => source.dispose();
}

/// 只用于构造恶意测试包，重算清单哈希避免仅测试外层校验
Future<File> rewrite(
  File source,
  File target, {
  void Function(Map<String, dynamic>)? headerChange,
  String Function(String)? recordChange,
}) async {
  final bytes = await source.readAsBytes();
  var cursor = 0;
  List<int> line() {
    final end = bytes.indexOf(10, cursor);
    final result = bytes.sublist(cursor, end);
    cursor = end + 1;
    return result;
  }

  line();
  line();
  final manifest = jsonDecode(utf8.decode(line())) as Map<String, dynamic>;
  List<int> payload = bytes.sublist(cursor);
  if (recordChange != null) {
    final entries = manifest['entries'] as List;
    final first = entries.first as Map;
    final size = first['size'] as int;
    final metadata = utf8.encode(
      recordChange(utf8.decode(payload.sublist(0, size))),
    );
    payload = [...metadata, ...payload.sublist(size)];
    manifest['payloadBytes'] =
        (manifest['payloadBytes'] as int) + metadata.length - size;
    first['size'] = metadata.length;
    first['sha256'] = sha256.convert(metadata).toString();
  }
  headerChange?.call(manifest);
  final header = utf8.encode(jsonEncode(manifest));
  return target.writeAsBytes([
    ...utf8.encode('${BackupContainer.magic}\n${sha256.convert(header)}\n'),
    ...header,
    10,
    ...payload,
  ]);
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

  test('照片视频完整闭环：实际取得产物、新库回读与实体字段/哈希逐项一致', () async {
    final artifact = await f.create();
    final path = await saveBackupToDirectory(artifact, f.root);
    expect(path, isNot(artifact.file.path));
    expect(await BackupContainer.hash(File(path)), artifact.sha256Hex);
    final restored = await f.restorer.restore(File(path), f.target('restored'));
    try {
      for (final table in [
        'trip',
        'place_event',
        'tracking_segment',
        'track_point',
        'media',
        'trip_cover',
      ]) {
        final key = table == 'trip' ? 'id' : 'trip_id';
        final original = await f.db.connection.query(
          table,
          where: '$key = ?',
          whereArgs: ['trip-a'],
        );
        final actual = await restored.connection.query(table);
        expect(actual.length, original.length, reason: table);
        for (var i = 0; i < actual.length; i++) {
          final expected = Map<String, Object?>.from(original[i]);
          final row = Map<String, Object?>.from(actual[i]);
          if (table == 'media') {
            expect(
              p.isWithin(
                f.target('restored').path,
                row['local_path'] as String,
              ),
              true,
            );
            expect(
              await BackupContainer.hash(File(row['local_path'] as String)),
              await BackupContainer.hash(
                File(expected['local_path'] as String),
              ),
            );
            expected.remove('local_path');
            row.remove('local_path');
          }
          expect(row, expected, reason: table);
        }
      }
      final trips = await TripRepository(restored.connection).listEnded();
      expect(trips.single.cityName, '隔离测试城');
      expect(trips.single.timeZone, 'Asia/Shanghai');
      final events = PlaceEventRepository(restored.connection);
      final dates = await events.listDates('trip-a');
      expect(dates.length, 2);
      expect(
        (await events.listByDate('trip-a', dates.first)).items,
        isNotEmpty,
      );
      final media = MediaRepository(restored.connection);
      expect((await media.listImages('trip-a', 'event-0')).single.sortOrder, 7);
      expect((await media.listVideos('trip-a', 'event-0')).single.sortOrder, 3);
      final summary = await TrackingRepository(
        restored.connection,
        restored.path,
      ).summary('trip-a');
      expect(summary.count, 1);
      expect(summary.segments, 1);
      expect(summary.enabled, false);
      expect(summary.running, false);
      expect(await restored.connection.query('tracking_session'), isEmpty);
      expect(
        jsonDecode(
          await File(
            p.join(f.target('restored').path, 'restore-operation.json'),
          ).readAsString(),
        )['state'],
        'complete',
      );
      final out = Platform.environment['E06_ARTIFACT_DIR'];
      if (out != null) {
        await Directory(out).create(recursive: true);
        await File(path).copy(p.join(out, 'synthetic-roundtrip.yxb'));
        await File(p.join(out, 'roundtrip.json')).writeAsString(
          jsonEncode({
            'synthetic': true,
            'sha256': artifact.sha256Hex,
            'bytes': await File(path).length(),
            'tables': 6,
            'repositories': 4,
            'runtimeRestored': false,
          }),
        );
      }
    } finally {
      await restored.close();
    }
  });

  for (final selection in [(false, false), (true, false), (false, true)]) {
    test('媒体选择 ${selection.$1}/${selection.$2} 与恢复范围一致', () async {
      final artifact = await f.create(
        photos: selection.$1,
        videos: selection.$2,
      );
      final db = await f.restorer.restore(artifact.file, f.target('selected'));
      try {
        final rows = await db.connection.query('media');
        expect(
          rows.where((r) => r['media_type'] == 'IMAGE').length,
          selection.$1 ? 1 : 0,
        );
        expect(
          rows.where((r) => r['media_type'] == 'VIDEO').length,
          selection.$2 ? 1 : 0,
        );
        expect(
          (await db.connection.query('trip_cover')).length,
          selection.$1 ? 1 : 0,
        );
      } finally {
        await db.close();
      }
    });
  }
  test('空选择、空数据和未结束旅程明确拒绝', () async {
    await expectLater(
      f.service.create(const BackupSelection({})),
      throwsA(isA<BackupException>()),
    );
    await f.db.connection.update(
      'trip',
      {'status': 'ACTIVE'},
      where: 'id = ?',
      whereArgs: ['trip-a'],
    );
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    await f.db.connection.update('trip', {'deleted_at': 1000});
    expect(await f.service.candidates(), isEmpty);
    await expectLater(f.create(), throwsA(isA<BackupException>()));
  });
  test('未选缺失媒体不访问，选中缺失/目录原件和记录大小不符均失败', () async {
    await f.photo.delete();
    await f.create(photos: false, videos: false);
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    await Directory(f.photo.path).create();
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    await Directory(f.photo.path).delete();
    await f.photo.writeAsBytes([1]);
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    expect(f.gate.busy, false);
  });
  test('取消、写入失败和保存失败不返回产物，可重试', () async {
    final cancel = BackupCancellation();
    await expectLater(
      f.service.create(
        BackupSelection({'trip-a'}),
        cancellation: cancel,
        progress: (_) => cancel.cancelled = true,
      ),
      throwsA(isA<BackupException>()),
    );
    final blocker = await File(
      p.join(f.root.path, 'blocked'),
    ).writeAsString('测试阻塞目录');
    final broken = LocalBackupService(
      database: f.db.connection,
      pickerGate: f.gate,
      workspaceDirectory: () async => Directory(blocker.path),
    );
    await expectLater(
      broken.create(BackupSelection({'trip-a'})),
      throwsA(isA<BackupException>()),
    );
    final artifact = await f.create();
    await expectLater(
      saveBackupToDirectory(artifact, f.target('missing')),
      throwsA(isA<BackupException>()),
    );
    expect(f.gate.busy, false);
    await f.create();
  });
  test('导入日志含 tmp、占用门禁均阻止快照，不将未提交副本打包', () async {
    for (final suffix in [
      'image-import',
      'image-import.tmp',
      'video-import',
      'video-import.tmp',
    ]) {
      final log = await File(
        '${f.db.path}.$suffix',
      ).writeAsString('故障注入：未结算日志');
      await expectLater(f.create(), throwsA(isA<BackupException>()));
      await log.delete();
    }
    f.gate.acquire();
    await expectLater(f.create(), throwsA(isA<BackupException>()));
    f.gate.release();
  });
  test('与预览占用、删除和 E05 清理并发，文件保留且快照不混入新修改', () async {
    final use = MediaFileAccess.use(f.photo.path);
    Future<void>? deleting;
    var checked = false;
    final cleanup = LocalMediaCleanup(
      database: f.db.connection,
      databasePath: f.db.path,
      pickerGate: f.gate,
      supportDirectory: () async => f.root,
      cacheDirectory: () async => f.target('cache'),
    );
    final artifact = await f.service.create(
      BackupSelection({'trip-a'}, photos: true),
      progress: (_) {
        if (checked) return;
        checked = true;
        expect(MediaFileAccess.reserve([f.photo.path]), isNull);
        deleting = () async {
          await f.db.connection.update(
            'place_event',
            {'deleted_at': 1000},
            where: 'id = ?',
            whereArgs: ['event-0'],
          );
          expect((await cleanup.run()).pending, greaterThan(0));
          expect(await f.photo.exists(), true);
        }();
      },
    );
    await deleting;
    use();
    final restored = await f.restorer.restore(
      artifact.file,
      f.target('concurrent'),
    );
    expect((await restored.connection.query('media')).length, 1);
    expect(
      (await restored.connection.query(
        'place_event',
        where: 'id = ?',
        whereArgs: ['event-0'],
      )).single['deleted_at'],
      isNull,
    );
    await restored.close();
    expect((await cleanup.run()).pending, 0);
    expect(await f.photo.exists(), false);
  });
  test('删除内容和失效封面不复活，旧运行会话不进入包', () async {
    await f.db.connection.update(
      'place_event',
      {'deleted_at': 1000},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    final artifact = await f.create();
    expect(artifact.manifest['excludedCovers'], 1);
    final db = await f.restorer.restore(artifact.file, f.target('deleted'));
    expect(await db.connection.query('media'), isEmpty);
    expect(await db.connection.query('trip_cover'), isEmpty);
    expect(await db.connection.query('tracking_session'), isEmpty);
    expect((await db.connection.query('place_event')).single['id'], 'event-1');
    await db.close();
  });

  test('无效视频封面排除并告知，跨旅程分段拒绝导出', () async {
    await f.db.connection.update('trip_cover', {'media_id': videoId});
    final artifact = await f.create();
    expect(artifact.manifest['excludedCovers'], 1);
    final restored = await f.restorer.restore(
      artifact.file,
      f.target('video-cover'),
    );
    expect(await restored.connection.query('trip_cover'), isEmpty);
    await restored.close();
    await f.db.connection.update('tracking_segment', {'trip_id': 'trip-b'});
    await expectLater(f.create(), throwsA(isA<BackupException>()));
  });
  test('准备文件在交接后释放，用户保存产物和未知文件保留', () async {
    final service = f.service;
    final artifact = await service.create(
      BackupSelection({'trip-a'}, photos: true),
    );
    final saved = await saveBackupToDirectory(artifact, f.root);
    final unknown = await File(
      p.join(artifact.file.parent.path, 'unknown.txt'),
    ).writeAsString('隔离未知文件');
    await service.discard(artifact);
    expect(await artifact.file.exists(), false);
    expect(await unknown.exists(), true);
    expect(await File(saved).exists(), true);
    await service.discard(artifact);
    expect(await f.photo.exists(), true);
  });

  final invalidHeaders = <String, void Function(Map<String, dynamic>)>{
    '未知版本': (m) => m['formatVersion'] = 99,
    '路径越界': (m) => (m['entries'] as List)[1]['name'] = '../outside.png',
    '绝对路径': (m) => (m['entries'] as List)[1]['name'] = 'C:/outside.png',
    '重复条目': (m) =>
        (m['entries'] as List)[2]['name'] = (m['entries'] as List)[1]['name'],
    '哈希不符': (m) => (m['entries'] as List)[1]['sha256'] = '0' * 64,
    '容量超限': (m) =>
        (m['entries'] as List)[1]['size'] = BackupContainer.maxBytes + 1,
    '条目超限': (m) =>
        m['entries'] = List.filled(10001, (m['entries'] as List).first),
    '记录超限': (m) => m['recordCount'] = 1000001,
    '负数大小': (m) => (m['entries'] as List)[0]['size'] = -1,
  };
  for (final entry in invalidHeaders.entries) {
    test('不可信输入：${entry.key} 不污染目标或原数据', () async {
      final artifact = await f.create();
      final bad = await rewrite(
        artifact.file,
        File(p.join(f.root.path, 'bad.yxb')),
        headerChange: entry.value,
      );
      await expectLater(
        f.restorer.restore(bad, f.target('invalid')),
        throwsA(isA<BackupException>()),
      );
      expect(await f.target('invalid').exists(), false);
      expect(await f.photo.exists(), true);
      expect((await f.db.connection.query('trip')).length, 2);
    });
  }
  test('损坏清单、截断、尾部垃圾和未知容器均拒绝', () async {
    final artifact = await f.create();
    final bytes = await artifact.file.readAsBytes();
    for (final badBytes in [
      bytes.sublist(0, bytes.length - 1),
      [...bytes, 0],
      [...bytes]..[20] ^= 1,
      utf8.encode('YIXING_BACKUP_99\n'),
    ]) {
      final file = await File(
        p.join(f.root.path, 'corrupt.yxb'),
      ).writeAsBytes(badBytes);
      await expectLater(
        BackupContainer.read(file),
        throwsA(isA<BackupException>()),
      );
    }
  });
  for (final kind in [
    'duplicate-id',
    'cross-trip',
    'runtime-table',
    'absolute-media',
    'deleted-row',
  ]) {
    test('业务输入 $kind 通过外层哈希仍不可提交', () async {
      final artifact = await f.create();
      final bad = await rewrite(
        artifact.file,
        File(p.join(f.root.path, 'bad.yxb')),
        recordChange: (text) {
          final rows = const LineSplitter()
              .convert(text)
              .map((l) => jsonDecode(l) as Map<String, dynamic>)
              .toList();
          final photo =
              rows.firstWhere((r) => r['table'] == 'media')['row'] as Map;
          switch (kind) {
            case 'duplicate-id':
              rows.insert(1, rows.first);
              break;
            case 'cross-trip':
              photo['trip_id'] = 'trip-b';
              break;
            case 'runtime-table':
              rows.add({
                'table': 'tracking_session',
                'row': <String, Object?>{},
              });
              break;
            case 'absolute-media':
              photo['local_path'] = f.photo.path;
              break;
            case 'deleted-row':
              photo['deleted_at'] = 999;
              break;
          }
          return '${rows.map(jsonEncode).join('\n')}\n';
        },
      );
      await expectLater(
        f.restorer.restore(bad, f.target('bad-business')),
        throwsA(isA<BackupException>()),
      );
      expect(await f.photo.exists(), true);
      final dbFile = File(p.join(f.target('bad-business').path, 'yixing.db'));
      if (await dbFile.exists()) {
        final db = await AppDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          path: dbFile.path,
        );
        expect(await db.connection.query('trip'), isEmpty);
        await db.close();
      }
    });
  }
  test('恢复中断各阶段有日志，重启新目录重试；重复恢复不覆盖既有文件', () async {
    final artifact = await f.create();
    for (final stage in ['files', 'beforeCommit', 'committed']) {
      final target = f.target('fail-$stage');
      await expectLater(
        f.restorer.restore(
          artifact.file,
          target,
          checkpoint: (s) async {
            if (s == stage) throw const FileSystemException('隔离注入：写入失败/进程中断');
          },
        ),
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
      await expectLater(
        f.restorer.restore(artifact.file, target),
        throwsA(isA<BackupException>()),
      );
    }
    final target = f.target('retry-new');
    final db = await IsolatedBackupRestore(
      factory: databaseFactoryFfiNoIsolate,
    ).restore(artifact.file, target);
    await db.close();
    final sentinel = await File(
      p.join(target.path, 'shared.txt'),
    ).writeAsString('测试共享文件保持');
    await expectLater(
      f.restorer.restore(artifact.file, target),
      throwsA(isA<BackupException>()),
    );
    expect(await sentinel.readAsString(), '测试共享文件保持');
    expect(await f.photo.exists(), true);
  });
  test('链接/联接恢复目标拒绝且不写外部目录', () async {
    final artifact = await f.create();
    final link = Link(p.join(f.root.path, 'link'));
    try {
      await link.create(f.root.path);
    } on FileSystemException {
      // Windows 无链接权限时使用 junction，目标仍为本次隔离目录
      final result = await Process.run('cmd', [
        '/c',
        'mklink',
        '/J',
        link.path,
        f.root.path,
      ]);
      expect(result.exitCode, 0);
    }
    try {
      await expectLater(
        f.restorer.restore(
          artifact.file,
          Directory(p.join(link.path, 'escaped')),
        ),
        throwsA(isA<BackupException>()),
      );
      expect(await f.target('escaped').exists(), false);
    } finally {
      await link.delete();
    }
  });
  test(
    '规模：12000 轨迹点与 16 MiB 自制视频，分批/流式恢复',
    () async {
      final batch = f.db.connection.batch();
      for (var i = 0; i < 12000; i++) {
        batch.insert('track_point', {
          'id': 'scale-${i.toString().padLeft(6, '0')}',
          'trip_id': 'trip-a',
          'recorded_at': 1000 + i,
          'latitude': 0.01,
          'longitude': 0.02,
          'accuracy_meters': 3,
          'segment_id': 'segment-test',
        });
      }
      await batch.commit(noResult: true);
      final output = await f.video.open(mode: FileMode.writeOnly);
      for (var i = 0; i < 256; i++) {
        await output.writeFrom(List.filled(65536, i));
      }
      await output.close();
      await f.db.connection.update(
        'media',
        {'byte_size': await f.video.length()},
        where: 'id = ?',
        whereArgs: [videoId],
      );
      final watch = Stopwatch()..start();
      final before = ProcessInfo.currentRss;
      final artifact = await f.create();
      final db = await f.restorer.restore(artifact.file, f.target('scale'));
      expect(
        Sqflite.firstIntValue(
          await db.connection.rawQuery('SELECT COUNT(*) FROM track_point'),
        ),
        12001,
      );
      expect(
        await BackupContainer.hash(
          File(
            (await db.connection.query(
                  'media',
                  where: 'id = ?',
                  whereArgs: [videoId],
                )).single['local_path']
                as String,
          ),
        ),
        await BackupContainer.hash(f.video),
      );
      await db.close();
      final metrics = {
        'synthetic': true,
        'trackPoints': 12001,
        'videoBytes': 16777216,
        'elapsedMs': watch.elapsedMilliseconds,
        'rssBefore': before,
        'rssAfter': ProcessInfo.currentRss,
        'processPeakRss': ProcessInfo.maxRss,
        'artifactBytes': await artifact.file.length(),
      };
      // 仅记录规模观测，不宣称独占内存峰值或移动端性能
      // ignore: avoid_print
      print('E06_SCALE ${jsonEncode(metrics)}');
      final out = Platform.environment['E06_ARTIFACT_DIR'];
      if (out != null) {
        await File(
          p.join(out, 'scale.json'),
        ).writeAsString(jsonEncode(metrics));
      }
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
