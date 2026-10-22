// Astra 独立边界探针，全部输入和文件均为自制隔离测试数据
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

import '../../../../app/test/e06_backup_test.dart' show E06Fixture;

final evidence = Directory('../docs/qa/E06/review-20261019-astra/probe-artifacts');

// 独立重写元数据并重算所有相关哈希，确保探测到内层业务边界
Future<File> mutate(BackupArtifact original, String name,
    void Function(List<Map<String, dynamic>>, Map<String, dynamic>) change) async {
  final bytes = await original.file.readAsBytes();
  final first = bytes.indexOf(10);
  final second = bytes.indexOf(10, first + 1);
  final third = bytes.indexOf(10, second + 1);
  final header = jsonDecode(utf8.decode(bytes.sublist(second + 1, third)))
      as Map<String, dynamic>;
  final entry = (header['entries'] as List).first as Map<String, dynamic>;
  final oldSize = entry['size'] as int;
  final rows = const LineSplitter()
      .convert(utf8.decode(bytes.sublist(third + 1, third + 1 + oldSize)))
      .map((line) => jsonDecode(line) as Map<String, dynamic>).toList();
  change(rows, header);
  final metadata = utf8.encode('${rows.map(jsonEncode).join('\n')}\n');
  entry['size'] = metadata.length;
  entry['sha256'] = sha256.convert(metadata).toString();
  header['payloadBytes'] = (header['payloadBytes'] as int) - oldSize + metadata.length;
  final encoded = utf8.encode(jsonEncode(header));
  final output = File(p.join(evidence.path, '$name.yxb'));
  await output.writeAsBytes([
    ...utf8.encode('${BackupContainer.magic}\n${sha256.convert(encoded)}\n'),
    ...encoded, 10, ...metadata, ...bytes.sublist(third + 1 + oldSize),
  ], flush: true);
  await BackupContainer.read(output);
  return output;
}

Future<void> observe(String name, Map<String, Object?> observation) async {
  print('$name: ${jsonEncode(observation)}');
  await File(p.join(evidence.path, '$name.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(observation), flush: true);
}

// 仅在真实源文件第一次 open 前建立可控竞态，读取仍由原 File 完成
class OpenBarrierFile implements File {
  OpenBarrierFile(this.inner, this.beforeFirstOpen);
  final File inner;
  final Future<void> Function() beforeFirstOpen;
  bool opened = false;
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    if (!opened) {
      opened = true;
      await beforeFirstOpen();
    }
    return inner.open(mode: mode);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async { sqfliteFfiInit(); await evidence.create(recursive: true); });
  late E06Fixture f;
  setUp(() async { f = E06Fixture(); await f.open(); });
  tearDown(() => f.close());

  final malformed = <String, (String, String, Object?)>{
    'trip-time-text': ('trip', 'started_at', 'not-a-time'),
    'trip-time-fraction': ('trip', 'updated_at', 1000.5),
    'trip-time-out-of-range': ('trip', 'started_at', 8640000000000001),
    'media-null-id': ('media', 'id', null),
  };
  for (final scenario in malformed.entries) {
    test('内层字段 ${scenario.key} 必须拒绝且不能写 complete', () async {
      final archive = await mutate(await f.create(), scenario.key, (rows, header) {
        final row = rows.firstWhere((r) => r['table'] == scenario.value.$1)['row'] as Map;
        row[scenario.value.$2] = scenario.value.$3;
        // 无效主键探针移除关联封面，避免先被外键拒绝而掩盖字段类型遗漏
        if (scenario.key == 'media-null-id') {
          final cover = rows.firstWhere((r) => r['table'] == 'trip_cover')['row'] as Map;
          final media = rows.where((r) => r['table'] == 'media').map((r) => r['row'] as Map).toList();
          // 首行是照片；删除封面需要同步记录数，保持其他关系均合法
          if (media.first['media_type'] == 'IMAGE') {
            rows.removeWhere((r) => r['table'] == 'trip_cover');
            header['recordCount'] = (header['recordCount'] as int) - 1;
          } else {
            expect(cover['media_id'], isNotNull);
          }
        }
      });
      AppDatabase? restored;
      Object? rejection, readError;
      final target = f.target(scenario.key);
      try { restored = await f.restorer.restore(archive, target); } catch (error) { rejection = error; }
      if (restored != null) {
        try {
          await TripRepository(restored.connection).listEnded();
          await MediaRepository(restored.connection).listImages('trip-a', 'event-0');
        } catch (error) { readError = error; }
        await restored.close();
      }
      final journal = File(p.join(target.path, 'restore-operation.json'));
      final state = await journal.exists() ? jsonDecode(await journal.readAsString())['state'] : null;
      await observe(scenario.key, {'restoreReturned': restored != null, 'rejection': rejection?.toString(), 'journalState': state, 'repositoryReadError': readError?.toString()});
      expect(rejection, isA<BackupException>(), reason: '非法字段必须在报告成功前拒绝');
      expect(state, isNot('complete'));
    });
  }

  test('初次检查后出现的目标目录必须拒绝且保全未知标记', () async {
    final artifact = await f.create();
    final target = f.target('appeared-during-validation');
    final marker = File(p.join(target.path, 'restore-operation.json'));
    final guarded = OpenBarrierFile(artifact.file, () async {
      await target.create();
      await marker.writeAsString('existing-owner-marker');
      await File(p.join(target.path, 'unknown.txt')).writeAsString('keep');
    });
    Object? rejection;
    AppDatabase? restored;
    try { restored = await f.restorer.restore(guarded, target); } catch (error) { rejection = error; }
    await restored?.close();
    final after = await marker.readAsString();
    await observe('target-appeared', {'restoreReturned': restored != null, 'rejection': rejection?.toString(), 'existingMarkerAfter': after, 'createdDatabase': await File(p.join(target.path, 'yixing.db')).exists(), 'unknownAfter': await File(p.join(target.path, 'unknown.txt')).readAsString()});
    expect(after, 'existing-owner-marker', reason: '预检不授予后续出现目录的写入权');
    expect(rejection, isA<BackupException>());
  });

  test('源原件哈希后同长度变化必须拒绝且释放占用', () async {
    final before = await f.photo.readAsBytes();
    var changed = false;
    await expectLater(f.service.create(
      BackupSelection({'trip-a'}, photos: true, videos: true),
      progress: (message) {
        if (!changed && message.startsWith('正在打包 media/')) {
          changed = true;
          f.photo.writeAsBytesSync([before[0] ^ 1, ...before.skip(1)], flush: true);
        }
      },
    ), throwsA(isA<BackupException>()));
    expect(changed, true);
    await f.photo.writeAsBytes(before, flush: true);
    final retry = await f.create();
    await BackupContainer.read(retry.file);
    await observe('same-length-change', {'changed': changed, 'rejected': true, 'retryValid': true});
  });

  test('文件落盘后取消保留 failed 现场并可用全新目录恢复', () async {
    final artifact = await f.create();
    final cancel = BackupCancellation();
    final target = f.target('cancel-after-files');
    await expectLater(f.restorer.restore(artifact.file, target,
      cancellation: cancel,
      checkpoint: (stage) async { if (stage == 'files') cancel.cancelled = true; },
    ), throwsA(isA<BackupException>()));
    final journal = jsonDecode(await File(p.join(target.path, 'restore-operation.json')).readAsString());
    expect(journal['state'], 'failed');
    final reopen = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: p.join(target.path, 'yixing.db'));
    expect(await reopen.connection.query('trip'), isEmpty);
    await reopen.close();
    final retry = await f.restorer.restore(artifact.file, f.target('cancel-retry'));
    expect((await TripRepository(retry.connection).listEnded()).length, 1);
    await retry.close();
    await observe('cancel-after-files', {'state': journal['state'], 'rolledBackTrips': 0, 'retryTrips': 1});
  });

  test('两个服务实例同时恢复同一目标只允许第一个认领', () async {
    final artifact = await f.create();
    final entered = Completer<void>(), release = Completer<void>();
    final target = f.target('same-target');
    final first = f.restorer.restore(OpenBarrierFile(artifact.file, () async {
      entered.complete(); await release.future;
    }), target);
    await entered.future;
    try {
      await expectLater(f.restorer.restore(artifact.file, target), throwsA(isA<BackupException>()));
    } finally { release.complete(); }
    final db = await first;
    expect((await TripRepository(db.connection).listEnded()).length, 1);
    await db.close();
    await observe('same-target', {'secondRejected': true, 'firstTrips': 1});
  });

  test('记录数声明不符必须回滚且保留失败标记', () async {
    final archive = await mutate(await f.create(), 'wrong-count', (_, header) {
      header['recordCount'] = (header['recordCount'] as int) - 1;
    });
    final target = f.target('wrong-count');
    await expectLater(f.restorer.restore(archive, target), throwsA(isA<BackupException>()));
    final db = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: p.join(target.path, 'yixing.db'));
    expect(await db.connection.query('trip'), isEmpty);
    await db.close();
    await observe('wrong-count', {'rejected': true, 'rolledBackTrips': 0});
  });

  test('哈希正确的超长单条记录必须在提交前拒绝', () async {
    final archive = await mutate(await f.create(), 'oversize-line', (rows, _) {
      final event = rows.firstWhere((r) => r['table'] == 'place_event')['row'] as Map;
      event['memo'] = 'x' * (BackupContainer.maxLine + 1);
    });
    final target = f.target('oversize-line');
    await expectLater(f.restorer.restore(archive, target), throwsA(isA<BackupException>()));
    expect(jsonDecode(await File(p.join(target.path, 'restore-operation.json')).readAsString())['state'], 'failed');
    await observe('oversize-line', {'rejected': true, 'journalState': 'failed'});
  });
}
