// 第三轮独立探针，只使用新建隔离库与自制素材
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/backup/data/backup_saver.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/local_media_cleanup.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import '../../../../app/test/e06_backup_test.dart' show E06Fixture, videoId;

final output=Directory('../docs/qa/E06/review-fix2-20261020-astra/probe-artifacts');
Future<void> record(String name,Map<String,Object?> value) async {
  print('$name ${jsonEncode(value)}');
  await File(p.join(output.path,'$name.json')).writeAsString(const JsonEncoder.withIndent('  ').convert(value),flush:true);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {sqfliteFfiInit();await output.create(recursive:true);});
  late E06Fixture f;
  setUp(() async {f=E06Fixture();await f.open();});
  tearDown(()=>f.close());

  test('signed rowid 两端、零值及多批反向 ID 无遗漏',() async {
    await f.db.connection.delete('track_point');
    final ids=[-9223372036854775808,...List.generate(511,(i)=>i-255),9223372036854775807];
    final batch=f.db.connection.batch();
    for(var i=0;i<ids.length;i++) {
      batch.insert('track_point',{'rowid':ids[i],'id':'reverse-${ids.length-i}','trip_id':'trip-a','recorded_at':1000+(i%7),'latitude':0.01,'longitude':0.02,'accuracy_meters':1,'segment_id':i.isEven?'segment-test':null});
    }
    await batch.commit(noResult:true);
    final expected=await f.db.connection.query('track_point',orderBy:'recorded_at,id');
    final artifact=await f.create();
    await artifact.file.copy(p.join(output.path,'rowid-extremes.yxb'));
    final db=await f.restorer.restore(artifact.file,f.target('extremes'));
    try {expect(await db.connection.query('track_point',orderBy:'recorded_at,id'),expected);} finally {await db.close();}
    final extracted=await f.target('metadata').create();
    await BackupContainer.read(artifact.file,extractTo:(name) async => File(p.join(extracted.path,p.basename(name))));
    final text=await File(p.join(extracted.path,'records.ndjson')).readAsString();
    expect(text.contains('__backup_rowid'),false);
    await record('rowid-extremes',{'rows':expected.length,'min':ids.first,'max':ids.last,'zeroIncluded':ids.contains(0),'sameFieldsAfterRestore':true,'internalCursorExcluded':true});
  });

  test('连续两批未选坏图片后仍导出末尾有效视频，不影响未选坏旅程',() async {
    final image=Map<String,Object?>.from((await f.db.connection.query('media',where:"media_type='IMAGE'")).single);
    final video=Map<String,Object?>.from((await f.db.connection.query('media',where:'id=?',whereArgs:[videoId])).single);
    final batch=f.db.connection.batch();
    for(var i=0;i<513;i++) {batch.insert('media',{...image,'id':null});}
    batch.insert('media',{...video,'id':'late-video','sort_order':-10});
    batch.insert('place_event',{'id':null,'trip_id':'trip-b','place_name':'未选坏记录','category':'OTHER','source':'MANUAL','confirmation':'CONFIRMED','arrived_at':1000,'updated_at':1000});
    await batch.commit(noResult:true);
    final artifact=await f.create(photos:false,videos:true);
    final db=await f.restorer.restore(artifact.file,f.target('skip-pages'));
    try {
      final videos=await MediaRepository(db.connection).listVideos('trip-a','event-0');
      expect(videos.map((m)=>m.id).toList(),['late-video',videoId]);
      expect(await db.connection.query('media',where:"media_type='IMAGE'"),isEmpty);
      expect((await TripRepository(db.connection).listEnded()).single.id,'trip-a');
    } finally {await db.close();}
    await record('skipped-pages',{'unselectedInvalidImages':513,'restoredVideos':2,'sortOrderPreserved':true,'unselectedTripExcluded':true});
  });

  test('记录快照完成后取消释放门禁和自有大文件，再次创建成功',() async {
    final cancellation=BackupCancellation();final service=f.service;var reached=false;
    await expectLater(service.create(BackupSelection({'trip-a'},photos:true,videos:true),cancellation:cancellation,progress:(message){
      if(!reached&&message.startsWith('正在校验')){reached=true;cancellation.cancelled=true;}
    }),throwsA(isA<BackupException>()));
    expect(reached,true);expect(f.gate.busy,false);
    final operations=f.target('operations');
    final files=await operations.list(recursive:true).toList();
    expect(files.where((e)=>p.basename(e.path)=='records.ndjson'||p.basename(e.path)=='backup.yxb'),isEmpty);
    final retry=await service.create(BackupSelection({'trip-a'},photos:true));
    await BackupContainer.read(retry.file);await service.discard(retry);
    await record('cancel-snapshot',{'cancelledAfterMetadata':true,'gateReleased':true,'preparedFilesReleased':true,'retryVerified':true});
  });

  test('长路径关闭重开、重新备份和 E05 清理真实闭环',() async {
    final parent=Directory(p.join(f.root.path,'长'*70,'径'*70,'复'*70));await parent.create(recursive:true);
    final target=Directory(p.join(parent.path,'恢复目录'));
    expect(target.path.length,greaterThan(260));
    final artifact=await f.create();var db=await f.restorer.restore(artifact.file,target);
    final nativeDbPath=db.path;await db.close();
    db=await AppDatabase.open(factory:databaseFactoryFfiNoIsolate,path:nativeDbPath);
    try {
      final media=await db.connection.query('media');
      for(final row in media){expect(p.isWithin(target.path,row['local_path'] as String),true);expect(await File(row['local_path'] as String).exists(),true);}
      final gate=MediaPickerGate();
      final exporter=LocalBackupService(database:db.connection,pickerGate:gate,workspaceDirectory:() async=>f.target('rebuilt-operations'));
      final second=await exporter.create(BackupSelection({'trip-a'},photos:true,videos:true));
      final saved=await saveBackupToDirectory(second,output);
      final next=await f.restorer.restore(File(saved),f.target('second-restore'));
      try {expect((await next.connection.query('media')).length,2);} finally {await next.close();}
      final cleanup=LocalMediaCleanup(database:db.connection,supportDirectory:() async=>target,cacheDirectory:() async=>f.target('cache'),databasePath:db.path,pickerGate:gate);
      await TripRepository(db.connection,cleanup:cleanup).deleteEnded('trip-a');
      expect(cleanup.lastResult!.pending,0);expect(cleanup.lastResult!.removed,2);
      for(final row in media){expect(await File(row['local_path'] as String).exists(),false);}
      expect((await db.connection.query('media')).length,2);
      expect(await f.photo.exists(),true);expect(await f.video.exists(),true);
      await record('long-path-lifecycle',{'targetLength':target.path.length,'reopenedTrips':1,'reexportedMedia':2,'secondRestoreMedia':2,'cleanedMedia':cleanup.lastResult!.removed,'metadataPreserved':2,'sourcePreserved':true});
    } finally {await db.close();}
  });

  test('长路径失败后的父锚点释放、未知数据库保全',() async {
    final parent=Directory(p.join(f.root.path,'边'*70,'界'*70,'验'*70));await parent.create(recursive:true);
    final target=Directory(p.join(parent.path,'冲突目标'));
    final archive=await f.create();
    final unknown=File(p.join(target.path,'yixing.db-wal'));
    await expectLater(f.restorer.restore(archive.file,target,checkpoint:(stage) async {
      if(stage=='files')await unknown.writeAsString('unknown-wal',flush:true);
    }),throwsA(isA<BackupException>()));
    expect(await unknown.readAsString(),'unknown-wal');
    expect(await File(p.join(target.path,'yixing.db')).exists(),false);
    final children=await parent.list().toList();expect(children.length,1);expect(children.single.path,target.path);
    expect(jsonDecode(await File(p.join(target.path,'restore-operation.json')).readAsString())['state'],'failed');
    await record('long-path-conflict',{'unknownPreserved':true,'databaseNotCreated':true,'anchorReleased':true,'journalState':'failed'});
  });
}
