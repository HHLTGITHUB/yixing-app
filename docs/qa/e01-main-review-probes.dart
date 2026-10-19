// E01 主 agent 独立审查探针，仅使用本轮临时目录和隔离 SQLite
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';

const operation = 'c5e2e10a-7923-4d0f-8b51-0eaf617c6808';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late ReviewFixture f;
  setUp(() async => f = await ReviewFixture.open());
  tearDown(() async {
    await f.database.close();
    await f.root.delete(recursive: true);
  });

  test('正常恢复完整副本时不需要原缓存，保留原目标且只提交一次', () async {
    final local = await f.localPath();
    await f.source.copy(local);
    await f.store.writeJournal(
      f.journal(
        sourcePath: '${f.root.path}/already-removed-cache.jpg',
        localPath: local,
      ),
    );
    final saved = await f.service(recover: true).recoverLostImport();
    expect(saved?.eventId, 'event-a');
    expect(saved?.id, operation);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(1));
    expect(await f.service(recover: true).recoverLostImport(), isNull);
    expect(f.picker.pickCalls, 0);
  });

  test('原地点在失败后被删除，不应阻止有效新地点启动选择', () async {
    // 真实数据库提交失败留下待重试日志，随后模拟用户删除原地点
    await f.database.connection.execute(
      "CREATE TRIGGER review_fail BEFORE INSERT ON media BEGIN SELECT RAISE(ABORT,'review failure'); END",
    );
    await expectLater(
      f.service().importImage('trip-a', 'event-a'),
      throwsA(
        isA<ImageImportException>().having(
          (e) => e.code,
          'code',
          'database_failed',
        ),
      ),
    );
    await f.database.connection.execute('DROP TRIGGER review_fail');
    await PlaceEventRepository(
      f.database.connection,
    ).delete('trip-a', 'event-a');
    final result = await attempt(
      () => f.service().importImage('trip-a', 'event-b'),
    );
    final pending = await f.store.readJournal();
    // 非 Android 的生产配置重启也不会处理导入日志
    await f.service().recoverLostImport();
    final restarted = await attempt(
      () => f.service().importImage('trip-a', 'event-b'),
    );
    print(
      '删除目标后：error=${result.error}，重建服务后=${restarted.error}，原日志目标=${pending?.eventId}，pickerCalls=${f.picker.pickCalls}',
    );
    expect(result.error, isNull, reason: '失效的原目标不能成为所有其他地点导入的永久阻塞');
    expect(restarted.error, isNull);
  });

  test('成功提交但清日志失败，不应阻止另一个地点新导入', () async {
    final store = FailFirstClearStore(f);
    final importer = f.service(store: store);
    final saved = await importer.importImage('trip-a', 'event-a');
    expect(saved, isNotNull);
    expect(await f.store.readJournal(), isNotNull);
    final result = await attempt(
      () => importer.importImage('trip-a', 'event-b'),
    );
    print(
      '已提交日志：A数量=${(await f.repository.listImages('trip-a', 'event-a')).length}，新目标错误=${result.error}，pickerCalls=${f.picker.pickCalls}',
    );
    expect(result.error, isNull, reason: '已经提交的操作应该先幂等结算，不能误报仍待保存');
    expect(await f.repository.listImages('trip-a', 'event-b'), hasLength(1));
  });

  test('中断复制留下部分文件时应使用仍完整的原缓存恢复', () async {
    final bytes = await f.source.readAsBytes();
    final local = await f.localPath();
    // 对应日志写入 localPath 后、文件复制完成前进程结束的真实磁盘状态
    await File(local).writeAsBytes(bytes.take(32).toList(), flush: true);
    await f.store.writeJournal(f.journal(localPath: local));
    final result = await attempt(
      () => f.service(recover: true).recoverLostImport(),
    );
    print(
      '部分副本恢复：error=${result.error}，原缓存完整=${await f.source.length() == bytes.length}，journal保留=${await f.store.readJournal() != null}，media数量=${(await f.repository.listImages('trip-a', 'event-a')).length}',
    );
    expect(result.error, isNull, reason: '只存在部分副本不能覆盖仍可读取的完整原缓存');
    expect(result.image?.id, operation);
    expect(await File(result.image!.localPath).readAsBytes(), bytes);
  });
}

Future<({ImageMedia? image, String? error})> attempt(
  Future<ImageMedia?> Function() action,
) async {
  try {
    return (image: await action(), error: null);
  } on ImageImportException catch (error) {
    return (image: null, error: error.code);
  }
}

class ReviewFixture {
  ReviewFixture(this.root, this.database, this.source)
    : repository = MediaRepository(database.connection);
  final Directory root;
  final AppDatabase database;
  final File source;
  final MediaRepository repository;
  late final picker = ReviewPicker(source.path);
  late final store = LocalImageStore(
    directoryProvider: () async => Directory('${root.path}/images'),
    journalPath: '${root.path}/pending.json',
  );
  ImageImportService service({LocalImageStore? store, bool recover = false}) =>
      ImageImportService(
        repository: repository,
        picker: picker,
        store: store ?? this.store,
        recoverLostDataEnabled: recover,
      );
  Future<String> localPath() => store.imagePath(operation, 'jpg');
  ImageImportJournal journal({String? sourcePath, String? localPath}) =>
      ImageImportJournal(
        operationId: operation,
        tripId: 'trip-a',
        eventId: 'event-a',
        sourcePath: sourcePath ?? source.path,
        localPath: localPath,
      );
  static Future<ReviewFixture> open() async {
    final root = await Directory.systemTemp.createTemp(
      'yixing-e01-main-review-',
    );
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${root.path}/review.sqlite',
    );
    await db.connection.insert('trip', {
      'id': 'trip-a',
      'title': '独立审查测试数据',
      'status': 'ENDED',
      'time_zone': 'UTC',
      'started_at': 1,
      'ended_at': 100,
      'updated_at': 1,
    });
    for (final id in ['event-a', 'event-b']) {
      await db.connection.insert('place_event', {
        'id': id,
        'trip_id': 'trip-a',
        'place_name': '独立审查地点',
        'category': 'OTHER',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': 2,
        'updated_at': 2,
      });
    }
    final source = await File(
      '../docs/qa/E01/fixtures/tiny.jpg',
    ).copy('${root.path}/source.jpg');
    return ReviewFixture(root, db, source);
  }
}

class ReviewPicker implements ImagePickerAdapter {
  ReviewPicker(this.path);
  final String path;
  int pickCalls = 0;
  @override
  Future<XFile?> pickImage() async {
    pickCalls++;
    return XFile(path);
  }

  @override
  Future<XFile?> recoverLostImage() async => null;
}

class FailFirstClearStore extends LocalImageStore {
  FailFirstClearStore(ReviewFixture f)
    : super(
        directoryProvider: () async => Directory('${f.root.path}/images'),
        journalPath: '${f.root.path}/pending.json',
      );
  bool first = true;
  @override
  Future<void> clearJournal() async {
    if (first) {
      first = false;
      throw const FileSystemException('独立探针：暂时清理失败');
    }
    await super.clearJournal();
  }
}
