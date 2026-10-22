// 第二轮新增独立探针，所有数据和故障都限制在自制临时库
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/backup/data/backup_saver.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import '../../../../app/test/e06_backup_test.dart' show E06Fixture, rewrite;

final output=Directory('../docs/qa/E06/review-fix-20261019-astra/probe-artifacts');
Future<void> record(String name, Map<String,Object?> value) async {
  print('$name ${jsonEncode(value)}');
  await File(p.join(output.path,'$name.json')).writeAsString(const JsonEncoder.withIndent('  ').convert(value),flush:true);
}
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {sqfliteFfiInit();await output.create(recursive:true);});
  late E06Fixture f;
  setUp(() async {f=E06Fixture();await f.open();});
  tearDown(()=>f.close());

  test('选中空 ID 历史旅程不能返回无法恢复的成功备份',() async {
    await f.db.connection.insert('trip',{'id':'','title':'空 ID 历史测试旅程','status':'ENDED','time_zone':'UTC','started_at':1,'ended_at':2,'updated_at':2});
    BackupArtifact? artifact;Object? error;String? saved;
    try {
      artifact=await f.service.create(BackupSelection({''}));
      await artifact.file.copy(p.join(output.path,'source-empty-trip.yxb'));
      saved=await saveBackupToDirectory(artifact,output);
      final db=await f.restorer.restore(artifact.file,f.target('empty-trip'));
      await db.close();
    } catch(e){error=e;}
    await record('source-empty-trip',{'exportReturned':artifact!=null,'recordCount':artifact?.manifest['recordCount'],'saveReturned':saved!=null,'restoreError':error?.toString()});
    expect(artifact,isNull,reason:'选择范围存在坏 ID 时须在导出前报错');
    expect(error,isA<BackupException>());
  });

  for (final table in ['place_event','track_point','media']) {
    test('源库 $table 空稳定 ID 不得被分页静默遗漏',() async {
      if(table=='media') await f.db.connection.delete('trip_cover');
      if(table=='place_event') {
        await f.db.connection.insert(table,{'id':'','trip_id':'trip-a','place_name':'坏 ID 测试记录','category':'OTHER','source':'MANUAL','confirmation':'CONFIRMED','arrived_at':1000,'updated_at':1000});
      } else {
        final rows=await f.db.connection.query(table,limit:1);
        await f.db.connection.update(table,{'id':null},where:'id = ?',whereArgs:[rows.single['id']]);
      }
      Object? error;BackupArtifact? artifact;AppDatabase? db;
      int? restoredCount;
      final sourceCount=(await f.db.connection.query(table,where:'trip_id = ?',whereArgs:['trip-a'])).length;
      try {
        artifact=await f.create();
        await artifact.file.copy(p.join(output.path,'source-$table.yxb'));
        db=await f.restorer.restore(artifact.file,f.target('source-$table'));
        restoredCount=(await db.connection.query(table)).length;
      } catch(e){error=e;} finally {await db?.close();}
      await record('source-$table',{'sourceCount':sourceCount,'exportReturned':artifact!=null,'restoredCount':restoredCount,'error':error?.toString()});
      expect(artifact,isNull,reason:'坏 ID 必须显式拒绝，不能报告已选择内容完整导出');
      expect(error,isA<BackupException>());
    });
  }

  test('重新签哈希的非有限 REAL 输入拒绝',() async {
    final good=await f.create();
    final bad=await rewrite(good.file,File(p.join(output.path,'nonfinite.yxb')),recordChange:(text){
      final rows=const LineSplitter().convert(text).map((s)=>jsonDecode(s) as Map<String,dynamic>).toList();
      (rows.firstWhere((r)=>r['table']=='track_point')['row'] as Map)['latitude']='NONFINITE';
      return '${rows.map(jsonEncode).join('\n')}\n'.replaceAll('"NONFINITE"','1e999');
    });
    await BackupContainer.read(bad);
    await expectLater(f.restorer.restore(bad,f.target('nonfinite')),throwsA(isA<BackupException>()));
    await record('nonfinite',{'rejected':true});
  });

  test('部分视频元数据不得产生不能回读的成功库',() async {
    final good=await f.create();
    final bad=await rewrite(good.file,File(p.join(output.path,'partial-video.yxb')),recordChange:(text){
      final rows=const LineSplitter().convert(text).map((s)=>jsonDecode(s) as Map<String,dynamic>).toList();
      final row=rows.firstWhere((r)=>r['table']=='media'&&(r['row'] as Map)['media_type']=='VIDEO')['row'] as Map;
      row['video_width']=null;
      return '${rows.map(jsonEncode).join('\n')}\n';
    });
    await expectLater(f.restorer.restore(bad,f.target('partial-video')),throwsA(isA<BackupException>()));
    await record('partial-video',{'rejected':true});
  });

  for(final suffix in ['-wal','-shm','-journal']) {
    test('未知 SQLite $suffix 文件拒绝且逐字保全',() async {
      final good=await f.create();final target=f.target('aux$suffix');
      final aux=File(p.join(target.path,'yixing.db$suffix'));
      await expectLater(f.restorer.restore(good.file,target,checkpoint:(stage) async {
        if(stage=='files') await aux.writeAsString('unknown$suffix',flush:true);
      }),throwsA(isA<BackupException>()));
      expect(await aux.readAsString(),'unknown$suffix');
      expect(await File(p.join(target.path,'yixing.db')).exists(),false);
      await record('aux$suffix',{'rejected':true,'unknownPreserved':true});
    });
  }

  for(final stage in ['beforeCommit','committed']) {
    test('$stage 失去根归属不覆盖日志且数据库遵循提交边界',() async {
      final good=await f.create();final target=f.target('lost-$stage');String? journalBefore;
      await expectLater(f.restorer.restore(good.file,target,checkpoint:(s) async {
        if(s!=stage)return;
        journalBefore=await File(p.join(target.path,'restore-operation.json')).readAsString();
        await File(p.join(target.path,'.restore-owner')).writeAsString('unknown-owner',flush:true);
      }),throwsA(isA<BackupException>()));
      expect(await File(p.join(target.path,'restore-operation.json')).readAsString(),journalBefore);
      final db=await AppDatabase.open(factory:databaseFactoryFfiNoIsolate,path:p.join(target.path,'yixing.db'));
      final trips=await db.connection.query('trip');await db.close();
      expect(trips.length,stage=='beforeCommit'?0:1);
      await record('lost-$stage',{'journalPreserved':true,'tripCount':trips.length});
    });
  }

  test('Unicode 长父路径实际系统 mkdir 和回读',() async {
    final parent=Directory(p.join(f.root.path,'中'*75,'文'*75,'路'*75));
    await parent.create(recursive:true);
    final target=Directory(p.join(parent.path,'恢复目标'));
    expect(target.path.length,greaterThan(260));
    final good=await f.create();final db=await f.restorer.restore(good.file,target);
    expect((await TripRepository(db.connection).listEnded()).length,1);await db.close();
    await record('unicode-long-path',{'pathLength':target.path.length,'readTrips':1});
  });
}
