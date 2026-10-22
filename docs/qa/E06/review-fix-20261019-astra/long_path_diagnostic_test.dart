// 独立定位长路径首次失败，不改原探针或断言，分别检查目录认领与 SQLite 环境
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/restore_directory_claim.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  test('长路径目录认领与同路径 SQLite 基础能力分列诊断',() async {
    final root=await Directory.systemTemp.createTemp('yixing-e06-review-longpath-');
    final values=<Map<String,Object?>>[];
    try {
      for(final long in [false,true]) {
        final parent=Directory(p.join(root.path,long?'中'*75:'短','文'*75,long?'路'*75:'路'));
        await parent.create(recursive:true);
        final target=Directory(p.join(parent.path,'恢复目标'));
        RestoreDirectoryClaim? claim;AppDatabase? db;String stage='prepare';Object? error;
        try {
          claim=await RestoreDirectoryClaim.prepare(target);
          stage='acquire';claim.acquire();
          stage='journal';claim.writeJournal('preparing');
          stage='media';claim.mediaDirectory(false);claim.mediaDirectory(true);
          stage='sqlite';db=await AppDatabase.open(factory:databaseFactoryFfiNoIsolate,path:p.join(target.path,'yixing.db'));
          stage='complete';claim.writeJournal('complete');
        } catch(e) {error=e;}
        await db?.close();claim?.release();
        values.add({'long':long,'targetLength':target.path.length,'stage':stage,'error':error?.toString(),'targetExists':await target.exists()});
      }
      final file=File('../docs/qa/E06/review-fix-20261019-astra/long-path-diagnostic.json');
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(values),flush:true);
      print(jsonEncode(values));
      expect(values.first['stage'],'complete');
    } finally {await root.delete(recursive:true);}
  });
}
