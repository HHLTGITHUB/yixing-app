import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';

import 'support/e03_fixture.dart';

// 本轮恢复才复制素材，使用隔离 SQLite 和单元测试元数据，不代表手机启动故障实测
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture fixture;
  setUp(() async => fixture = await E03Fixture.open());
  tearDown(() async => fixture.base.dispose());
  const operation = 'e0300000-0000-4000-8000-000000000014';
  const otherOperation = 'e0300000-0000-4000-8000-000000000015';
  final invalid = throwsA(
    isA<VideoImportException>().having((e) => e.code, 'code', 'target_invalid'),
  );

  // 为保存层新建副本前的两种恢复起点写入原日志
  Future<String> prepare(bool recordedSource) async {
    await fixture.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: recordedSource ? fixture.source.path : null,
      ),
    );
    fixture.picker.recovered = () async => XFile(fixture.source.path);
    return fixture.store.videoPath(operation);
  }

  // 在真实持久副本复核阶段删除原目标，使错误发生在新日志写入之后
  void invalidateAfterCopy(String destination, void Function() copied) {
    fixture.platform.inspectAction = (path) async {
      if (path == destination) {
        final journal = await fixture.store.readJournal();
        expect(journal?.localPath, destination);
        expect(journal?.byteSize, await fixture.source.length());
        copied();
        await fixture.base.database.connection.update(
          'place_event',
          {'deleted_at': 1791936000000},
          where: 'id = ?',
          whereArgs: ['event-0'],
        );
      }
      return fixture.platform.metadata;
    };
  }

  VideoImportService service(
    MediaRepository repository, {
    LocalVideoStore? store,
  }) => VideoImportService(
    repository: repository,
    picker: fixture.picker,
    store: store ?? fixture.store,
    platform: fixture.platform,
    recoverEnabled: true,
  );

  for (final recordedSource in [true, false]) {
    for (final fault in ['none', 'reference', 'delete']) {
      test(
        '恢复${recordedSource ? '已选源' : 'lost-data'}中新建副本，${{'none': '正常结算', 'reference': '引用未知保留新日志', 'delete': '删除失败保留新日志'}[fault]}',
        () async {
          final destination = await prepare(recordedSource);
          var copied = false;
          invalidateAfterCopy(destination, () => copied = true);
          final importer = service(
            fault == 'reference'
                ? _CleanupHookRepository(
                    fixture.base.database.connection,
                    () async {},
                  )
                : fixture.base.media,
          );
          if (fault == 'delete') {
            // 只替换副本删除边界，实际复制、长度、文件读取和 SQLite 仍使用真实实现
            final files = {
              fixture.store.journalPath: File(fixture.store.journalPath),
              '${fixture.store.journalPath}.tmp': File(
                '${fixture.store.journalPath}.tmp',
              ),
              fixture.source.path: fixture.source,
              destination: _DeleteFailureFile(File(destination)),
            };
            await IOOverrides.runZoned(() async {
              await expectLater(importer.recoverLostImport(), invalid);
            }, createFile: (path) => files[path]!);
          } else {
            await expectLater(importer.recoverLostImport(), invalid);
          }
          expect(copied, isTrue);
          expect(importer.busy, isFalse);
          final retained = fault != 'none';
          expect(await File(destination).exists(), retained);
          final journal = await fixture.store.readJournal();
          expect(journal?.id, retained ? operation : null);
          expect(journal?.localPath, retained ? destination : null);
          expect(
            journal?.byteSize,
            retained ? await fixture.source.length() : null,
          );
          expect(
            await fixture.base.database.connection.query('media'),
            isEmpty,
          );
          expect(fixture.picker.calls, 0);
          expect(fixture.picker.recoverCalls, recordedSource ? 0 : 1);
          expect(await fixture.source.exists(), isTrue);
          if (retained) {
            await expectLater(fixture.service().recoverLostImport(), invalid);
            expect(await File(destination).exists(), isFalse);
            expect(await fixture.store.readJournal(), isNull);
          }
          expect(await fixture.service().recoverLostImport(), isNull);
        },
      );
    }
  }

  for (final guard in ['unreadable', 'other-operation', 'other-target']) {
    test('恢复失败时最新日志 $guard，不用旧快照清理或覆盖原错误', () async {
      final destination = await prepare(true);
      var copied = false;
      invalidateAfterCopy(destination, () => copied = true);
      final unavailable = _LatestReadUnavailableStore(fixture.store);
      VideoImportJournal? replacement;
      final repository = _CleanupHookRepository(
        fixture.base.database.connection,
        () async {
          if (guard == 'unreadable') {
            unavailable.failReads = true;
          } else {
            final id = guard == 'other-operation' ? otherOperation : operation;
            final path = await fixture.store.videoPath(id);
            if (path != destination) await fixture.source.copy(path);
            replacement = VideoImportJournal(
              id: id,
              tripId: 'trip-a',
              eventId: 'event-1',
              source: fixture.source.path,
              localPath: path,
              byteSize: await fixture.source.length(),
            );
            await fixture.store.writeJournal(replacement!);
          }
        },
      );
      final importer = service(
        repository,
        store: guard == 'unreadable' ? unavailable : null,
      );
      await expectLater(importer.recoverLostImport(), invalid);
      expect(copied, isTrue);
      expect(repository.referenceQueries, 1);
      expect(await File(destination).exists(), isTrue);
      final journal = await fixture.store.readJournal();
      if (replacement != null) {
        expect(journal?.toJson(), replacement!.toJson());
        expect(await File(replacement!.localPath!).exists(), isTrue);
      } else {
        expect(unavailable.failedReads, 1);
        expect(journal?.id, operation);
        expect(journal?.localPath, destination);
        await expectLater(fixture.service().recoverLostImport(), invalid);
        expect(await File(destination).exists(), isFalse);
        expect(await fixture.store.readJournal(), isNull);
      }
      expect(importer.busy, isFalse);
      expect(await fixture.base.database.connection.query('media'), isEmpty);
      expect(fixture.picker.calls, 0);
      expect(fixture.picker.recoverCalls, 0);
    });
  }
}

class _CleanupHookRepository extends MediaRepository {
  _CleanupHookRepository(super.database, this.beforeFailure);
  final Future<void> Function() beforeFailure;
  int referenceQueries = 0;
  @override
  Future<bool> isPathReferenced(String localPath) async {
    referenceQueries++;
    if (referenceQueries == 1) await beforeFailure();
    throw StateError('隔离测试：清理引用查询暂时失败');
  }
}

class _LatestReadUnavailableStore extends LocalVideoStore {
  _LatestReadUnavailableStore(LocalVideoStore original)
    : super(
        directoryProvider: original.directoryProvider,
        journalPath: original.journalPath,
      );
  bool failReads = false;
  int failedReads = 0;
  @override
  Future<VideoImportJournal?> readJournal() async {
    if (failReads) {
      failedReads++;
      throw const VideoImportException('隔离测试：最新日志暂不可读', code: 'journal_failed');
    }
    return super.readJournal();
  }
}

class _DeleteFailureFile implements File {
  _DeleteFailureFile(this.actual);
  final File actual;
  @override
  Future<bool> exists() => actual.exists();
  @override
  Future<int> length() => actual.length();
  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      actual.create(recursive: recursive, exclusive: exclusive);
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      actual.open(mode: mode);
  @override
  Future<File> delete({bool recursive = false}) async =>
      throw const FileSystemException('隔离测试：副本删除暂时失败');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
