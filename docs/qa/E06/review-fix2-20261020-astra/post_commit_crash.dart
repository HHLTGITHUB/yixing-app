// 独立验证提交之后、complete 标记之前真正退出进程，数据均为本轮测试包
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

const phase = String.fromEnvironment('REVIEW_PHASE');
final root = Directory(p.normalize('D:/yixing-app/.runtime/e06-review-fix2-20261020-astra/post-commit-crash'));
final archive = File('D:/yixing-app/docs/qa/E06/review-fix2-20261020-astra/e06-artifacts/synthetic-roundtrip.yxb');
final output = File('D:/yixing-app/docs/qa/E06/review-fix2-20261020-astra/post-commit-result.json');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final target = Directory(p.join(root.path, 'interrupted'));
  final marker = File(p.join(root.path, 'marker.json'));
  final restore = IsolatedBackupRestore(factory: databaseFactoryFfiNoIsolate);
  if (phase == 'crash') {
    if (await root.exists()) throw StateError('拒绝覆盖原中断现场');
    await root.create(recursive: true);
    await restore.restore(archive, target, checkpoint: (stage) async {
      if (stage == 'committed') {
        await marker.writeAsString(jsonEncode({'pid': pid, 'stage': stage, 'intendedExit': 76}), flush: true);
        exit(76);
      }
    });
    throw StateError('未到达实际进程退出');
  }
  if (phase != 'resume') throw StateError('须指定 crash 或 resume');
  final before = jsonDecode(await File(p.join(target.path, 'restore-operation.json')).readAsString()) as Map;
  bool rejected = false;
  try { await restore.restore(archive, target); } on BackupException { rejected = true; }
  final committed = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: p.join(target.path, 'yixing.db'));
  final oldTrips = await TripRepository(committed.connection).listEnded();
  await committed.close();
  final db = await restore.restore(archive, Directory(p.join(root.path, 'new-retry')));
  final trips = await TripRepository(db.connection).listEnded();
  final photos = await MediaRepository(db.connection).listImages('trip-a', 'event-0');
  final videos = await MediaRepository(db.connection).listVideos('trip-a', 'event-0');
  await db.close();
  final prior = jsonDecode(await marker.readAsString()) as Map;
  final result = {'synthetic': true, 'crashedPid': prior['pid'], 'resumedPid': pid, 'differentProcess': prior['pid'] != pid, 'checkpoint': prior['stage'], 'oldJournal': before, 'existingTargetRejected': rejected, 'committedTripsPreserved': oldTrips.length, 'freshRetryTrips': trips.length, 'freshPhotos': photos.length, 'freshVideos': videos.length};
  await output.writeAsString(const JsonEncoder.withIndent('  ').convert(result), flush: true);
  if (prior['pid'] == pid || prior['stage'] != 'committed' || before['state'] != 'preparing' || !rejected || oldTrips.length != 1 || trips.length != 1 || photos.length != 1 || videos.length != 1) exit(1);
  exit(0);
}
