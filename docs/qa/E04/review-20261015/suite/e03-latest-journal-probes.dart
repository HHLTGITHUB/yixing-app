import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';

import 'support/e03_fixture.dart';

// 独立探针：启动时只有选择日志，恢复本轮才创建副本；数据全部来自隔离夹具
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture fixture;
  setUp(() async => fixture = await E03Fixture.open());
  tearDown(() async => fixture.base.dispose());
  const operation = 'a0300000-0000-4000-8000-000000000014';

  for (final recordedSource in [true, false]) {
    for (final unknownReference in [false, true]) {
      test(
        '恢复${recordedSource ? '已选源' : '系统丢失结果'}后新建副本，提交前目标删除且引用${unknownReference ? '未知' : '可查'}',
        () async {
          await fixture.store.writeJournal(
            VideoImportJournal(
              id: operation,
              tripId: 'trip-a',
              eventId: 'event-0',
              source: recordedSource ? fixture.source.path : null,
            ),
          );
          fixture.picker.recovered = () async => XFile(fixture.source.path);
          final destination = await fixture.store.videoPath(operation);
          var persistedNewPath = false;
          fixture.platform.inspectAction = (path) async {
            if (path == destination) {
              // 复制完成后，检查真实日志已经记录新路径，再软删除原地点
              persistedNewPath =
                  (await fixture.store.readJournal())?.localPath == destination;
              await fixture.base.database.connection.update(
                'place_event',
                {'deleted_at': 1791936000000},
                where: 'id = ?',
                whereArgs: ['event-0'],
              );
            }
            return fixture.platform.metadata;
          };
          final service = VideoImportService(
            repository: unknownReference
                ? _UnknownReference(fixture.base.database.connection)
                : fixture.base.media,
            picker: fixture.picker,
            store: fixture.store,
            platform: fixture.platform,
            recoverEnabled: true,
          );
          await expectLater(
            service.recoverLostImport(),
            throwsA(
              isA<VideoImportException>().having(
                (e) => e.code,
                'code',
                'target_invalid',
              ),
            ),
          );
          final journal = await fixture.store.readJournal();
          final fileExists = await File(destination).exists();
          final rows = await fixture.base.database.connection.query('media');
          print(
            'recordedSource=$recordedSource unknownReference=$unknownReference persistedNewPath=$persistedNewPath fileExists=$fileExists journalPath=${journal?.localPath} mediaRows=${rows.length} lostCalls=${fixture.picker.recoverCalls}',
          );
          expect(persistedNewPath, isTrue);
          expect(fileExists, unknownReference);
          expect(rows, isEmpty);
          expect(fixture.picker.calls, 0);
          expect(fixture.picker.recoverCalls, recordedSource ? 0 : 1);
          expect(await fixture.source.exists(), isTrue);
          expect(
            journal?.localPath,
            unknownReference ? destination : null,
            reason: '清理未确认时应保留本轮已持久化的新副本日志，不能使用恢复入口的旧快照判定已清理',
          );
          if (unknownReference) {
            // 引用查询恢复后应能继续清理原副本，不依赖全目录扫描
            await expectLater(
              fixture.service().recoverLostImport(),
              throwsA(isA<VideoImportException>()),
            );
            expect(await File(destination).exists(), isFalse);
            expect(await fixture.store.readJournal(), isNull);
          }
        },
      );
    }
  }
}

class _UnknownReference extends MediaRepository {
  _UnknownReference(super.database);
  @override
  Future<bool> isPathReferenced(String localPath) async =>
      throw StateError('独立探针：清理阶段引用查询暂时失败');
}
