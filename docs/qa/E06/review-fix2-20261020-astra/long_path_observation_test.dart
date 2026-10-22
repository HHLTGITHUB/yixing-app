// 原新增探针在普通长路径枚举处失败；本文件只做独立现场观察，不修改或取代原断言
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/backup/data/restore_directory_claim.dart';
import '../../../../app/test/e06_backup_test.dart' show E06Fixture;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();setUpAll(sqfliteFfiInit);
  test('扩展路径核对长路径成功与冲突的最终数据和保留锚点',()async{
    final f=E06Fixture();await f.open();
    final observations=<Map<String,Object?>>[];
    try{
      final artifact=await f.create();
      for(final conflict in [false,true]){
        final parent=Directory(p.join(f.root.path,conflict?'failure':'success','边'*70,'界'*70,'验'*70));await parent.create(recursive:true);
        final target=Directory(p.join(parent.path,'恢复目标'));
        final wal=File(p.join(target.path,'yixing.db-wal'));Object? restoreError;
        try{
          final db=await f.restorer.restore(artifact.file,target,checkpoint:(stage)async{
            if(conflict&&stage=='files')await wal.writeAsString('unknown-wal',flush:true);
          });
          expect((await db.connection.query('trip')).length,1);await db.close();
        }catch(e){restoreError=e;}
        final state=jsonDecode(await File(p.join(target.path,'restore-operation.json')).readAsString()) as Map;
        Object? normalListingError;
        try{await parent.list().toList();}catch(e){normalListingError=e;}
        final children=await Directory(RestoreDirectoryClaim.nativePath(parent.path)).list().toList();
        final anchors=children.where((e)=>p.basename(e.path).startsWith('.yixing-restore-claim-')).toList();
        final anchorContents=<List<String>>[];
        for(final anchor in anchors){
          final files=await Directory(anchor.path).list().toList();
          anchorContents.add(files.map((e)=>p.basename(e.path)).toList());
          expect(files.map((e)=>p.basename(e.path)).toList(),['.restore-owner']);
          expect(await File(p.join(anchor.path,'.restore-owner')).readAsString(),state['operationId']);
        }
        if(conflict){
          expect(restoreError,isA<BackupException>());expect(state['state'],'failed');
          expect(await wal.readAsString(),'unknown-wal');expect(await File(p.join(target.path,'yixing.db')).exists(),false);
        }else{expect(restoreError,isNull);expect(state['state'],'complete');}
        observations.add({'conflict':conflict,'targetLength':target.path.length,'restoreError':restoreError?.toString(),'journalState':state['state'],'normalListingError':normalListingError?.toString(),'extendedListingChildren':children.map((e)=>p.basename(e.path)).toList(),'retainedAnchorCount':anchors.length,'anchorContents':anchorContents,'unknownPreserved':conflict?await wal.readAsString()=='unknown-wal':null});
      }
      final out=File('../docs/qa/E06/review-fix2-20261020-astra/long-path-observation.json');
      await out.writeAsString(const JsonEncoder.withIndent('  ').convert(observations),flush:true);print(jsonEncode(observations));
    }finally{await f.close();}
  });
}
