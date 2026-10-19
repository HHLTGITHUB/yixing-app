import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';

import 'support/e03_fixture.dart';

// 隔离 SQLite 中验证失败补偿，素材与原生元数据替身不作为视频解码证据
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture fixture;
  setUp(() async => fixture = await E03Fixture.open());
  tearDown(() async => fixture.base.dispose());
  const operation = 'e0300000-0000-4000-8000-000000000099';
  final invalid = throwsA(
    isA<VideoImportException>().having((e) => e.code, 'code', 'target_invalid'),
  );

  // 保存尚未提交的持久副本，原日志是后续清理的唯一操作归属
  Future<String> pendingCopy({bool sourceRecorded = true}) async {
    final path = await fixture.store.videoPath(operation);
    await fixture.source.copy(path);
    await fixture.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: sourceRecorded ? fixture.source.path : null,
        localPath: path,
        byteSize: await fixture.source.length(),
      ),
    );
    return path;
  }

  Future<void> deleteTarget(String table) =>
      fixture.base.database.connection.update(
        table,
        {'deleted_at': 1791850000000},
        where: 'id = ?',
        whereArgs: [table == 'trip' ? 'trip-a' : 'event-0'],
      );

  VideoImportService service({
    MediaRepository? repository,
    LocalVideoStore? store,
  }) => VideoImportService(
    repository: repository ?? fixture.base.media,
    picker: fixture.picker,
    store: store ?? fixture.store,
    platform: fixture.platform,
    recoverEnabled: true,
  );

  for (final target in ['place_event', 'trip']) {
    for (final unknown in [false, true]) {
      test('启动恢复 $target 软删除，引用${unknown ? '未知保留并可重试' : '确认后结算副本'}', () async {
        final path = await pendingCopy();
        await deleteTarget(target);
        final repository = unknown
            ? _UnknownReference(fixture.base.database.connection)
            : fixture.base.media;
        await expectLater(
          service(repository: repository).recoverLostImport(),
          invalid,
        );
        expect(await File(path).exists(), unknown);
        expect(
          (await fixture.store.readJournal())?.id,
          unknown ? operation : null,
        );
        if (unknown) {
          await expectLater(service().recoverLostImport(), invalid);
          expect(await File(path).exists(), isFalse);
          expect(await fixture.store.readJournal(), isNull);
        }
        expect(await service().recoverLostImport(), isNull);
        expect(fixture.picker.calls, 0);
        expect(fixture.picker.recoverCalls, 0);
        expect(fixture.platform.reads, 0);
        expect(await fixture.source.exists(), isTrue);
      });
    }
  }

  for (final type in ['IMAGE', 'VIDEO']) {
    for (final deleted in [false, true]) {
      test('失效目标恢复保留 $type ${deleted ? '软删除' : '有效'}记录引用的副本', () async {
        final path = await pendingCopy();
        final db = fixture.base.database.connection;
        // 这里只验证跨媒体引用保护，IMAGE 行不代表容器可被图片解码
        await db.insert('media', {
          'id': 'foreign-reference',
          'trip_id': 'trip-a',
          'event_id': 'event-1',
          'media_type': type,
          'content_type': type == 'IMAGE' ? 'image/png' : 'video/mp4',
          'local_path': path,
          'byte_size': await File(path).length(),
          'sort_order': 7,
          'updated_at': 1791850000000,
          'deleted_at': deleted ? 1791850000000 : null,
        });
        final before = await db.query('media');
        await deleteTarget('place_event');
        await expectLater(service().recoverLostImport(), invalid);
        expect(
          await File(path).readAsBytes(),
          await fixture.source.readAsBytes(),
        );
        expect(await fixture.store.readJournal(), isNull);
        expect(await db.query('media'), before);
      });
    }
  }

  test('失效原目标在消费系统丢失结果之前清理副本', () async {
    final path = await pendingCopy(sourceRecorded: false);
    await deleteTarget('place_event');
    await expectLater(service().recoverLostImport(), invalid);
    expect(fixture.picker.recoverCalls, 0);
    expect(await File(path).exists(), isFalse);
    expect(await fixture.store.readJournal(), isNull);
  });

  test('副本目录暂时不可访问，日志保留直到下一次确认清理', () async {
    final path = await pendingCopy();
    await deleteTarget('place_event');
    final unavailable = LocalVideoStore(
      directoryProvider: () async =>
          throw const FileSystemException('隔离测试：目录暂不可访问'),
      journalPath: fixture.store.journalPath,
    );
    await expectLater(service(store: unavailable).recoverLostImport(), invalid);
    expect(await File(path).exists(), isTrue);
    expect((await fixture.store.readJournal())?.id, operation);
    await expectLater(service().recoverLostImport(), invalid);
    expect(await File(path).exists(), isFalse);
    expect(await fixture.store.readJournal(), isNull);
  });

  test('副本删除失败保留原日志，下一次恢复仍能继续清理', () async {
    final path = await pendingCopy();
    await deleteTarget('place_event');
    final files = {
      fixture.store.journalPath: File(fixture.store.journalPath),
      '${fixture.store.journalPath}.tmp': File(
        '${fixture.store.journalPath}.tmp',
      ),
      path: _DeleteFailureFile(File(path)),
    };
    // 只注入文件删除失败，目录与引用查询、SQLite 软删除仍使用真实实现
    await IOOverrides.runZoned(() async {
      await expectLater(service().recoverLostImport(), invalid);
    }, createFile: (name) => files[name]!);
    expect(await File(path).exists(), isTrue);
    expect((await fixture.store.readJournal())?.id, operation);
    await expectLater(service().recoverLostImport(), invalid);
    expect(await File(path).exists(), isFalse);
    expect(await fixture.store.readJournal(), isNull);
  });

  for (final unknown in [false, true]) {
    test('恢复首轮校验后目标失效，保存 Future 异步错误仍遵守引用${unknown ? '未知' : '正常'}补偿', () async {
      final path = await pendingCopy();
      final repository = _DeletedDuringRecovery(
        fixture.base.database.connection,
        unknown,
      );
      await expectLater(
        service(repository: repository).recoverLostImport(),
        invalid,
      );
      expect(repository.validations, 2);
      expect(await File(path).exists(), unknown);
      expect(
        (await fixture.store.readJournal())?.id,
        unknown ? operation : null,
      );
      expect(fixture.platform.reads, 0);
      if (unknown) {
        await expectLater(service().recoverLostImport(), invalid);
        expect(await File(path).exists(), isFalse);
        expect(await fixture.store.readJournal(), isNull);
      }
    });
  }
}

class _DeleteFailureFile implements File {
  _DeleteFailureFile(this.actual);
  final File actual;
  @override
  Future<bool> exists() => actual.exists();
  @override
  Future<File> delete({bool recursive = false}) async =>
      throw const FileSystemException('隔离测试：副本删除暂时失败');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnknownReference extends MediaRepository {
  _UnknownReference(super.database);
  @override
  Future<bool> isPathReferenced(String localPath) async =>
      throw StateError('隔离测试：引用查询暂时失败');
}

class _DeletedDuringRecovery extends MediaRepository {
  _DeletedDuringRecovery(this.database, this.unknown) : super(database);
  final Database database;
  final bool unknown;
  int validations = 0;
  @override
  Future<void> validateTarget(String tripId, String eventId) async {
    validations++;
    if (validations == 2) {
      await database.update(
        'place_event',
        {'deleted_at': 1791850000000},
        where: 'id = ?',
        whereArgs: [eventId],
      );
    }
    await super.validateTarget(tripId, eventId);
  }

  @override
  Future<bool> isPathReferenced(String localPath) async {
    if (unknown) throw StateError('隔离测试：引用查询暂时失败');
    return super.isPathReferenced(localPath);
  }
}
