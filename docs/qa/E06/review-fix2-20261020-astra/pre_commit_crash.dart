// 真正退出并重新启动 Flutter 进程，所有文件和数据库位于明确的 E06 隔离目录
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

const phase = String.fromEnvironment('E06_CRASH_PHASE');
const rootPath = 'D:/yixing-app/.runtime/e06-review-fix2-20261020-astra/pre-commit-crash';
const archivePath =
    'D:/yixing-app/docs/qa/E06/review-fix2-20261020-astra/e06-artifacts/synthetic-roundtrip.yxb';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  // Windows 恢复契约要求规范绝对路径，探针显式规范其固定测试路径
  final root = Directory(p.normalize(rootPath));
  await Future<void>.delayed(const Duration(seconds: 2));
  await root.create(recursive: true);
  final restore = IsolatedBackupRestore(factory: databaseFactoryFfiNoIsolate);
  final incomplete = Directory(p.join(root.path, 'interrupted'));
  if (phase == 'crash') {
    await restore.restore(
      File(archivePath),
      incomplete,
      checkpoint: (stage) async {
        if (stage == 'beforeCommit') {
          await File(p.join(root.path, 'crash-marker.json')).writeAsString(
            jsonEncode({
              'synthetic': true,
              'pid': pid,
              'stage': stage,
              'action': 'exit(75) without closing database',
            }),
            flush: true,
          );
          exit(75);
        }
      },
    );
    throw StateError('必须在提交前实际退出进程');
  }
  if (phase != 'resume') throw StateError('须指定 crash/resume');
  var oldRejected = false;
  try {
    await restore.restore(File(archivePath), incomplete);
  } on BackupException {
    oldRejected = true;
  }
  final old = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: p.join(incomplete.path, 'yixing.db'),
  );
  final rows = await old.connection.query('trip');
  await old.close();
  final db = await restore.restore(
    File(archivePath),
    Directory(p.join(root.path, 'fresh-retry')),
  );
  final media = MediaRepository(db.connection);
  final photos = await media.listImages('trip-a', 'event-0');
  final videos = await media.listVideos('trip-a', 'event-0');
  await db.close();
  final marker =
      jsonDecode(
            await File(p.join(root.path, 'crash-marker.json')).readAsString(),
          )
          as Map;
  final result = {
    'synthetic': true,
    'previousPid': marker['pid'],
    'resumedPid': pid,
    'differentProcess': marker['pid'] != pid,
    'incompleteTargetRejected': oldRejected,
    'rolledBackTripCount': rows.length,
    'photos': photos.length,
    'videos': videos.length,
    'oldJournal': jsonDecode(
      await File(
        p.join(incomplete.path, 'restore-operation.json'),
      ).readAsString(),
    ),
  };
  await File(
    'D:/yixing-app/docs/qa/E06/review-fix2-20261020-astra/pre-commit-result.json',
  ).writeAsString(jsonEncode(result), flush: true);
  if (!oldRejected ||
      rows.isNotEmpty ||
      photos.length != 1 ||
      videos.length != 1 ||
      marker['pid'] == pid)
    exit(1);
  exit(0);
}
