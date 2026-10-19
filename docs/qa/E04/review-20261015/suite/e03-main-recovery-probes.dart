import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';

import 'support/e03_fixture.dart';

// 独立审查探针使用隔离 SQLite 与明确标记的素材，不读写用户数据
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture fixture;
  setUp(() async => fixture = await E03Fixture.open());
  tearDown(() async => fixture.base.dispose());
  const operation = 'a0300000-0000-4000-8000-000000000001';

  test('启动恢复失效目标，引用无法确认时保留副本及原日志', () async {
    final path = await fixture.store.videoPath(operation);
    await fixture.source.copy(path);
    await fixture.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: fixture.source.path,
        localPath: path,
        byteSize: await fixture.source.length(),
      ),
    );
    // 模拟已有未提交副本后，原地点被软删除，再进入下次启动恢复
    await fixture.base.database.connection.update(
      'place_event',
      {'deleted_at': 1791850000000},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    final service = VideoImportService(
      repository: _UnknownReference(fixture.base.database.connection),
      picker: fixture.picker,
      store: fixture.store,
      platform: fixture.platform,
      recoverEnabled: true,
    );
    await expectLater(
      service.recoverLostImport(),
      throwsA(isA<VideoImportException>()),
    );
    final journal = await fixture.store.readJournal();
    final exists = await File(path).exists();
    print(
      'invalid-target-recovery: fileExists=$exists, journalId=${journal?.id}, pickerCalls=${fixture.picker.calls}',
    );
    expect(exists, isTrue);
    expect(fixture.picker.calls, 0);
    expect(journal?.id, operation, reason: '清理未确认之前不能失去原副本的恢复日志');
  });

  test('启动恢复失效目标，引用可确认时清理本次副本及日志', () async {
    final path = await fixture.store.videoPath(operation);
    await fixture.source.copy(path);
    await fixture.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: fixture.source.path,
        localPath: path,
        byteSize: await fixture.source.length(),
      ),
    );
    await fixture.base.database.connection.update(
      'place_event',
      {'deleted_at': 1791850000000},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    await expectLater(
      fixture.service().recoverLostImport(),
      throwsA(isA<VideoImportException>()),
    );
    expect(await File(path).exists(), isFalse);
    expect(await fixture.store.readJournal(), isNull);
  });

  test('封面目录 IO 期间释放最后需求，不进入原生生成', () async {
    final media = (await fixture.service().importVideo('trip-a', 'event-0'))!;
    final directory = Completer<Directory>();
    final started = Completer<void>();
    final cache = VideoCoverCache(
      platform: fixture.platform,
      directoryProvider: () {
        started.complete();
        return directory.future;
      },
    );
    final request = cache.request(media);
    final failed = expectLater(
      request.future,
      throwsA(
        isA<VideoImportException>().having(
          (e) => e.code,
          'code',
          'request_cancelled',
        ),
      ),
    );
    await started.future;
    request.release();
    directory.complete(fixture.base.root);
    await failed;
    expect(fixture.platform.covers, 0);
    expect(await File(media.localPath).exists(), isTrue);
  });

  test('取消一个共享封面需求，不影响另一个仍有效需求', () async {
    final media = (await fixture.service().importVideo('trip-a', 'event-0'))!;
    final directory = Completer<Directory>();
    final started = Completer<void>();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff008577), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final bitmap = await picture.toImage(16, 9);
    final data = (await bitmap.toByteData(format: ui.ImageByteFormat.png))!;
    bitmap.dispose();
    picture.dispose();
    fixture.platform.coverAction = (_, _) async => data.buffer.asUint8List();
    final cache = VideoCoverCache(
      platform: fixture.platform,
      directoryProvider: () {
        started.complete();
        return directory.future;
      },
    );
    final first = cache.request(media);
    final second = cache.request(media);
    await started.future;
    first.release();
    directory.complete(fixture.base.root);
    expect(await File(await second.future).exists(), isTrue);
    second.release();
    expect(fixture.platform.covers, 1);
  });
}

class _UnknownReference extends MediaRepository {
  _UnknownReference(super.database);
  @override
  Future<bool> isPathReferenced(String localPath) async =>
      throw StateError('独立探针：引用查询暂时失败');
}
