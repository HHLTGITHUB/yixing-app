import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late _Fixture f;
  setUp(() async => f = await _Fixture.open());
  tearDown(() async {
    await f.database.close();
    await expectLater(
      f.repository.listImages('trip-a', 'event-a'),
      throwsA(_code('query_failed')),
    );
    await f.root.delete(recursive: true);
  });

  for (final entry in {
    'e01-landscape.png': 'image/png',
    'tiny.jpg': 'image/jpeg',
    'tiny.webp': 'image/webp',
  }.entries) {
    test('真实 ${entry.value} 导入记录内容、大小和持久副本', () async {
      final source = await f.source(entry.key);
      f.picker.next = () async => XFile(source.path);
      final saved = (await f.service().importImage('trip-a', 'event-a'))!;
      expect(saved.contentType, entry.value);
      expect(saved.byteSize, await source.length());
      expect(
        await File(saved.localPath).readAsBytes(),
        await source.readAsBytes(),
      );
      expect(saved.localPath, isNot(source.path));
      final row = (await f.database.connection.query('media')).single;
      expect(row['captured_at'], isNull);
      expect(row['object_key'], isNull);
      expect(await f.store.readJournal(), isNull);
      expect(await source.exists(), isTrue);
    });
  }

  test('不同操作重复选择同一照片各保留副本，顺序稳定且数据库关闭重开保留', () async {
    final source = await f.source('tiny.jpg');
    f.picker.next = () async => XFile(source.path);
    final importer = f.service();
    final first = (await importer.importImage('trip-a', 'event-a'))!;
    final second = (await importer.importImage('trip-a', 'event-a'))!;
    expect(first.id, isNot(second.id));
    expect(first.localPath, isNot(second.localPath));
    expect(first.sortOrder, 0);
    expect(second.sortOrder, 1);
    await f.database.close();
    f.database = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${f.root.path}/records.sqlite',
    );
    f.repository = MediaRepository(f.database.connection);
    expect(
      (await f.repository.listImages('trip-a', 'event-a')).map((i) => i.id),
      [first.id, second.id],
    );
    expect(
      await File(first.localPath).readAsBytes(),
      await source.readAsBytes(),
    );
  });

  test('多旅程多事件隔离及错误归属阻止打开选择器', () async {
    f.picker.next = () async => XFile((await f.source('tiny.jpg')).path);
    final importer = f.service();
    for (final target in [
      ('trip-a', 'event-a'),
      ('trip-a', 'event-b'),
      ('trip-b', 'event-c'),
    ]) {
      await importer.importImage(target.$1, target.$2);
    }
    for (final target in [
      ('trip-a', 'event-a'),
      ('trip-a', 'event-b'),
      ('trip-b', 'event-c'),
    ]) {
      final images = await f.repository.listImages(target.$1, target.$2);
      expect(images, hasLength(1));
      expect(images.single.eventId, target.$2);
    }
    await expectLater(
      importer.importImage('trip-b', 'event-a'),
      throwsA(_code('target_invalid')),
    );
    expect(f.picker.calls, 3);
  });

  test('取消不写数据库或文件且可再次选择', () async {
    final importer = f.service();
    expect(await importer.importImage('trip-a', 'event-a'), isNull);
    expect(await f.store.readJournal(), isNull);
    expect(await f.repository.listImages('trip-a', 'event-a'), isEmpty);
    f.picker.next = () async => XFile((await f.source('tiny.jpg')).path);
    expect(await importer.importImage('trip-a', 'event-a'), isNotNull);
  });

  for (final error in [
    'permission_denied',
    'picker_failed',
    'platform_unsupported',
  ]) {
    test('选择 $error 不写媒体且清除操作可重试', () async {
      f.picker.next = () async =>
          throw ImageImportException('隔离选择失败', code: error);
      await expectLater(
        f.service().importImage('trip-a', 'event-a'),
        throwsA(_code(error)),
      );
      expect(await f.store.readJournal(), isNull);
      expect(await f.repository.listImages('trip-a', 'event-a'), isEmpty);
    });
  }

  test('系统适配区分权限、选择器异常、不支持与取消，单次访问禁用完整元数据', () async {
    final picker = _NativePicker();
    final adapter = SystemImagePickerAdapter(picker: picker);
    expect(await adapter.pickImage(), isNull);
    expect(picker.metadata, isFalse);
    for (final entry in {
      'photo_access_denied': 'permission_denied',
      'unknown': 'picker_failed',
    }.entries) {
      picker.error = PlatformException(code: entry.key);
      await expectLater(adapter.pickImage(), throwsA(_code(entry.value)));
    }
    picker.error = MissingPluginException();
    await expectLater(
      adapter.pickImage(),
      throwsA(_code('platform_unsupported')),
    );
  });

  for (final kind in [
    'read',
    'unsupported',
    'corrupt',
    'bytes',
    'edge',
    'pixels',
  ]) {
    test('读取与格式大小限制 $kind 不留下有效媒体，已有照片不受影响', () async {
      final original = await f.source('tiny.jpg');
      f.picker.next = () async => XFile(original.path);
      final existing = (await f.service().importImage('trip-a', 'event-a'))!;
      File source;
      var limits = const ImageImportLimits();
      var code = 'image_invalid';
      switch (kind) {
        case 'read':
          source = File('${f.root.path}/missing.png');
          code = 'read_failed';
        case 'unsupported':
          source = await File(
            '${f.root.path}/fake.jpg',
          ).writeAsString('not a picture');
          code = 'format_unsupported';
        case 'corrupt':
          source = await File(
            '${f.root.path}/bad.png',
          ).writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10, 0, 0]);
        case 'bytes':
          source = original;
          limits = const ImageImportLimits(maxBytes: 8);
          code = 'file_too_large';
        case 'edge':
          source = original;
          limits = const ImageImportLimits(maxEdge: 16);
          code = 'dimensions_too_large';
        default:
          source = original;
          limits = const ImageImportLimits(maxPixels: 100);
          code = 'dimensions_too_large';
      }
      f.picker.next = () async => XFile(source.path);
      await expectLater(
        f.service(limits: limits).importImage('trip-a', 'event-a'),
        throwsA(_code(code)),
      );
      expect(
        (await f.repository.listImages('trip-a', 'event-a')).single.id,
        existing.id,
      );
      expect(
        await File(existing.localPath).readAsBytes(),
        await original.readAsBytes(),
      );
      expect(await f.store.readJournal(), isNull);
    });
  }

  test('有效内容不依赖源扩展名，PNG伪装成JPEG仍记录真实PNG', () async {
    final source = await f.source('e01-landscape.png');
    final renamed = await source.copy('${f.root.path}/misleading.jpg');
    f.picker.next = () async => XFile(renamed.path);
    expect(
      (await f.service().importImage('trip-a', 'event-a'))!.contentType,
      'image/png',
    );
  });

  for (final entry in {
    'animated.webp': 'format_unsupported',
    'edge-too-large.png': 'dimensions_too_large',
    'pixels-too-large.png': 'dimensions_too_large',
  }.entries) {
    test('默认规则拒绝真实 ${entry.key}', () async {
      final source = await f.source(entry.key);
      f.picker.next = () async => XFile(source.path);
      await expectLater(
        f.service().importImage('trip-a', 'event-a'),
        throwsA(_code(entry.value)),
      );
      expect(await f.database.connection.query('media'), isEmpty);
    });
  }

  test('默认20MiB限制在读取解码前拒绝真实超限文件', () async {
    final source = File('${f.root.path}/over-limit.png');
    final output = await source.open(mode: FileMode.write);
    await output.truncate(20 * 1024 * 1024 + 1);
    await output.close();
    f.picker.next = () async => XFile(source.path);
    await expectLater(
      f.service().importImage('trip-a', 'event-a'),
      throwsA(_code('file_too_large')),
    );
    expect(await f.database.connection.query('media'), isEmpty);
  });

  test('同一服务与同日志不同服务重复点击只打开一次选择器', () async {
    final choice = Completer<XFile?>();
    f.picker.next = () => choice.future;
    final importer = f.service();
    final pending = importer.importImage('trip-a', 'event-a');
    await _until(() => f.picker.calls == 1);
    await expectLater(
      importer.importImage('trip-a', 'event-a'),
      throwsA(_code('busy')),
    );
    await expectLater(
      f.service().importImage('trip-a', 'event-b'),
      throwsA(_code('busy')),
    );
    choice.complete(null);
    expect(await pending, isNull);
    expect(importer.busy, isFalse);
  });

  test('数据库提交失败补偿新文件，同操作重试不重复并保留已有文件', () async {
    final source = await f.source('tiny.jpg');
    f.picker.next = () async => XFile(source.path);
    final existing = (await f.service().importImage('trip-a', 'event-a'))!;
    await f.database.connection.execute(
      "CREATE TRIGGER qa_fail BEFORE INSERT ON media BEGIN SELECT RAISE(ABORT,'QA failure'); END",
    );
    await expectLater(
      f.service().importImage('trip-a', 'event-a'),
      throwsA(_code('database_failed')),
    );
    final journal = (await f.store.readJournal())!;
    expect(await File(journal.localPath!).exists(), isFalse);
    expect(await File(existing.localPath).exists(), isTrue);
    await f.database.connection.execute('DROP TRIGGER qa_fail');
    final saved = (await f.service().retryPendingImport())!;
    expect(saved.id, journal.operationId);
    expect(f.picker.calls, 2);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(2));
    expect(await f.service().retryPendingImport(), isNull);
  });

  test('文件复制途中失败清理自己创建的文件而保留旧文件', () async {
    final old = await File('${f.root.path}/keep.png').writeAsString('旧文件');
    final target = '${f.root.path}/partial.png';
    await expectLater(
      f.store.copyImage(XFile('${f.root.path}/missing'), target, 100),
      throwsA(isA<FileSystemException>()),
    );
    expect(await File(target).exists(), isFalse);
    expect(await old.readAsString(), '旧文件');
    await expectLater(
      f.store.copyImage(XFile(old.path), old.path, 100),
      throwsA(isA<FileSystemException>()),
    );
    expect(await old.readAsString(), '旧文件');
  });

  test('导入复制失败保留原操作供重试，既有照片不受影响', () async {
    final source = await f.source('tiny.jpg');
    f.picker.next = () async => XFile(source.path);
    final existing = (await f.service().importImage('trip-a', 'event-a'))!;
    await expectLater(
      f.service(store: _FailCopyStore(f)).importImage('trip-a', 'event-a'),
      throwsA(_code('copy_failed')),
    );
    final pending = (await f.store.readJournal())!;
    expect(await File(pending.localPath!).exists(), isFalse);
    expect(await File(existing.localPath).exists(), isTrue);
    final retried = (await f.service().retryPendingImport())!;
    expect(retried.id, pending.operationId);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(2));
    expect(f.picker.calls, 2);
  });

  test('取消后的日志清理失败可再次点击重试，不误报媒体失败或重复提交', () async {
    final store = _TransientClearStore(f);
    final importer = f.service(store: store);
    expect(await importer.importImage('trip-a', 'event-a'), isNull);
    expect(await f.store.readJournal(), isNotNull);
    f.picker.next = () async => XFile((await f.source('tiny.jpg')).path);
    expect(await importer.importImage('trip-a', 'event-a'), isNotNull);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(1));
  });

  test('另事件不能接管原操作重试，已有引用文件不允许补偿删除', () async {
    final source = await f.source('tiny.jpg');
    f.picker.next = () async => XFile(source.path);
    await f.database.connection.execute(
      "CREATE TRIGGER qa_fail BEFORE INSERT ON media BEGIN SELECT RAISE(ABORT,'QA failure'); END",
    );
    await expectLater(
      f.service().importImage('trip-a', 'event-a'),
      throwsA(_code('database_failed')),
    );
    final pending = (await f.store.readJournal())!;
    await expectLater(
      f.service().importImage('trip-a', 'event-b'),
      throwsA(_code('pending_import')),
    );
    expect((await f.store.readJournal())!.eventId, 'event-a');
    await f.database.connection.execute('DROP TRIGGER qa_fail');
    await File(pending.localPath!).writeAsBytes(await source.readAsBytes());
    await f.database.connection.insert('media', {
      'id': 'other',
      'trip_id': 'trip-a',
      'event_id': 'event-b',
      'media_type': 'IMAGE',
      'local_path': pending.localPath,
      'byte_size': await source.length(),
      'content_type': 'image/jpeg',
      'updated_at': 1,
    });
    await f.database.connection.execute(
      "CREATE TRIGGER qa_fail BEFORE INSERT ON media BEGIN SELECT RAISE(ABORT,'QA failure'); END",
    );
    await expectLater(
      f.service().retryPendingImport(),
      throwsA(_code('database_failed')),
    );
    expect(await File(pending.localPath!).exists(), isTrue);
    expect(await f.repository.listImages('trip-a', 'event-b'), hasLength(1));
  });

  for (final parent in ['place_event', 'trip']) {
    test('选图时 $parent 删除，提交拒绝且不留下有效媒体', () async {
      f.picker.next = () async {
        await f.database.connection.update(
          parent,
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: [parent == 'trip' ? 'trip-a' : 'event-a'],
        );
        return XFile((await f.source('tiny.jpg')).path);
      };
      await expectLater(
        f.service().importImage('trip-a', 'event-a'),
        throwsA(_code('target_invalid')),
      );
      expect(await f.database.connection.query('media'), isEmpty);
    });
    test('复制完成后 $parent 删除，事务再次拒绝并补偿文件', () async {
      final source = await f.source('tiny.jpg');
      f.picker.next = () async => XFile(source.path);
      final store = _DeleteParentStore(f, parent);
      await expectLater(
        f.service(store: store).importImage('trip-a', 'event-a'),
        throwsA(_code('target_invalid')),
      );
      expect(await f.database.connection.query('media'), isEmpty);
      expect(await Directory('${f.root.path}/images').list().toList(), isEmpty);
    });
  }

  test('Android丢失结果按持久原事件恢复，不绑定到其他事件且恢复只提交一次', () async {
    final source = await f.source('tiny.jpg');
    await f.store.writeJournal(
      const ImageImportJournal(
        operationId: 'e0100000-0000-4000-8000-000000000004',
        tripId: 'trip-a',
        eventId: 'event-b',
      ),
    );
    f.picker.lost = XFile(source.path);
    final service = f.service(recovery: true);
    final saved = (await service.recoverLostImport())!;
    expect(saved.eventId, 'event-b');
    expect(f.picker.calls, 0);
    expect(await f.repository.listImages('trip-a', 'event-a'), isEmpty);
    expect(await service.recoverLostImport(), isNull);
    expect(await f.repository.listImages('trip-a', 'event-b'), hasLength(1));
  });

  test('无原目标的丢失选择被丢弃，非Android恢复不调用选择器', () async {
    f.picker.lost = XFile((await f.source('tiny.jpg')).path);
    expect(await f.service().recoverLostImport(), isNull);
    expect(f.picker.recoverCalls, 0);
    expect(await f.service(recovery: true).recoverLostImport(), isNull);
    expect(await f.database.connection.query('media'), isEmpty);
  });

  test('提交成功日志删除失败仍成功，重启恢复幂等不增加照片', () async {
    final store = _ClearFailedStore(f);
    f.picker.next = () async => XFile((await f.source('tiny.jpg')).path);
    final first = (await f
        .service(store: store)
        .importImage('trip-a', 'event-a'))!;
    expect(await store.readJournal(), isNotNull);
    final recovered = (await f.service(recovery: true).recoverLostImport())!;
    expect(recovered.id, first.id);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(1));
    expect(await f.store.readJournal(), isNull);
  });

  for (final recovery in [false, true]) {
    test('已提交但清日志失败后可向另一个事件导入，恢复配置=$recovery', () async {
      final source = await f.source('tiny.jpg');
      f.picker.next = () async => XFile(source.path);
      final importer = f.service(
        store: _TransientClearStore(f),
        recovery: recovery,
      );
      final first = (await importer.importImage('trip-a', 'event-a'))!;
      expect(await f.store.readJournal(), isNotNull);
      final second = (await importer.importImage('trip-a', 'event-b'))!;
      expect(second.id, isNot(first.id));
      expect(second.eventId, 'event-b');
      expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(1));
      expect(await f.repository.listImages('trip-a', 'event-b'), hasLength(1));
      expect(
        await File(first.localPath).readAsBytes(),
        await source.readAsBytes(),
      );
      expect(f.picker.calls, 2);
    });
    for (final parent in ['place_event', 'trip']) {
      test('提交失败后原 $parent 删除可导入新目标，恢复配置=$recovery', () async {
        final source = await f.source('tiny.jpg');
        f.picker.next = () async => XFile(source.path);
        await f.database.connection.execute(
          "CREATE TRIGGER qa_fail BEFORE INSERT ON media BEGIN SELECT RAISE(ABORT,'QA failure'); END",
        );
        final importer = f.service(recovery: recovery);
        await expectLater(
          importer.importImage('trip-a', 'event-a'),
          throwsA(_code('database_failed')),
        );
        final previous = (await f.store.readJournal())!;
        await f.database.connection.execute('DROP TRIGGER qa_fail');
        if (parent == 'place_event') {
          await PlaceEventRepository(
            f.database.connection,
          ).delete('trip-a', 'event-a');
        } else {
          await f.database.connection.update(
            'trip',
            {'deleted_at': 1},
            where: 'id = ?',
            whereArgs: ['trip-a'],
          );
        }
        final target = parent == 'trip'
            ? ('trip-b', 'event-c')
            : ('trip-a', 'event-b');
        final saved = (await importer.importImage(target.$1, target.$2))!;
        expect(saved.id, isNot(previous.operationId));
        expect(saved.tripId, target.$1);
        expect(saved.eventId, target.$2);
        expect(
          await f.database.connection.query(
            'media',
            where: 'id = ?',
            whereArgs: [previous.operationId],
          ),
          isEmpty,
        );
        expect(await source.exists(), isTrue);
        expect(f.picker.calls, 2);
      });
    }
  }

  test('旧操作查询失败不误判为失效，保留原日志且不打开新选择器', () async {
    final source = await f.source('tiny.jpg');
    await f.store.writeJournal(
      ImageImportJournal(
        operationId: _resumeId,
        tripId: 'trip-a',
        eventId: 'event-a',
        sourcePath: source.path,
      ),
    );
    await f.database.connection.execute('DROP TABLE media');
    await expectLater(
      f.service().importImage('trip-a', 'event-b'),
      throwsA(_code('import_failed')),
    );
    expect((await f.store.readJournal())!.eventId, 'event-a');
    expect(f.picker.calls, 0);
  });

  for (final state in ['empty', 'partial', 'complete']) {
    for (final entry in ['startup', 'retry', 'same-event']) {
      test('复制恢复 $state 通过 $entry 保持原ID、内容和幂等', () async {
        final source = await f.source('tiny.jpg');
        final bytes = await source.readAsBytes();
        final local = await f.store.imagePath(_resumeId, 'jpg');
        await File(local).writeAsBytes(switch (state) {
          'empty' => [],
          'partial' => bytes.take(32).toList(),
          _ => bytes,
        }, flush: true);
        await f.store.writeJournal(
          ImageImportJournal(
            operationId: _resumeId,
            tripId: 'trip-a',
            eventId: 'event-a',
            sourcePath: source.path,
            localPath: local,
          ),
        );
        if (state == 'complete') await source.delete();
        final importer = f.service(recovery: entry == 'startup');
        final saved = switch (entry) {
          'startup' => await importer.recoverLostImport(),
          'retry' => await importer.retryPendingImport(),
          _ => await importer.importImage('trip-a', 'event-a'),
        };
        expect(saved!.id, _resumeId);
        expect(saved.eventId, 'event-a');
        expect(saved.byteSize, bytes.length);
        expect(await File(saved.localPath).readAsBytes(), bytes);
        expect(
          await f.repository.listImages('trip-a', 'event-a'),
          hasLength(1),
        );
        expect(await f.repository.listImages('trip-a', 'event-b'), isEmpty);
        expect(await importer.retryPendingImport(), isNull);
        expect(await f.store.readJournal(), isNull);
        expect(f.picker.calls, 0);
        if (state != 'complete') expect(await source.readAsBytes(), bytes);
      });
    }
  }

  test('部分副本回退复制失败保留原日志，修复故障后重试恢复同一操作', () async {
    final source = await f.source('tiny.jpg');
    final bytes = await source.readAsBytes();
    final local = await f.store.imagePath(_resumeId, 'jpg');
    await File(local).writeAsBytes(bytes.take(32).toList());
    await f.store.writeJournal(
      ImageImportJournal(
        operationId: _resumeId,
        tripId: 'trip-a',
        eventId: 'event-a',
        sourcePath: source.path,
        localPath: local,
      ),
    );
    await expectLater(
      f.service(store: _FailCopyStore(f)).retryPendingImport(),
      throwsA(_code('copy_failed')),
    );
    expect((await f.store.readJournal())!.operationId, _resumeId);
    expect(await source.readAsBytes(), bytes);
    final saved = (await f.service().retryPendingImport())!;
    expect(saved.id, _resumeId);
    expect(await File(saved.localPath).readAsBytes(), bytes);
    expect(await f.repository.listImages('trip-a', 'event-a'), hasLength(1));
  });

  test('坏副本已被其他媒体引用时不替换，不损坏源缓存及既有记录', () async {
    final source = await f.source('tiny.jpg');
    final bytes = await source.readAsBytes();
    final partial = bytes.take(32).toList();
    final local = await f.store.imagePath(_resumeId, 'jpg');
    await File(local).writeAsBytes(partial);
    await f.database.connection.insert('media', {
      'id': 'referenced-partial',
      'trip_id': 'trip-a',
      'event_id': 'event-b',
      'media_type': 'IMAGE',
      'local_path': local,
      'byte_size': partial.length,
      'content_type': 'image/jpeg',
      'updated_at': 1,
    });
    await f.store.writeJournal(
      ImageImportJournal(
        operationId: _resumeId,
        tripId: 'trip-a',
        eventId: 'event-a',
        sourcePath: source.path,
        localPath: local,
      ),
    );
    await expectLater(
      f.service().retryPendingImport(),
      throwsA(_code('operation_conflict')),
    );
    expect(await File(local).readAsBytes(), partial);
    expect(await source.readAsBytes(), bytes);
    expect(await f.repository.listImages('trip-a', 'event-b'), hasLength(1));
    expect(await f.repository.listImages('trip-a', 'event-a'), isEmpty);
  });

  test('媒体/父软删除及VIDEO排除，文件缺失不冒充空数据', () async {
    f.picker.next = () async => XFile((await f.source('tiny.jpg')).path);
    final importer = f.service();
    final one = (await importer.importImage('trip-a', 'event-a'))!;
    final two = (await importer.importImage('trip-a', 'event-a'))!;
    await File(two.localPath).delete();
    await f.database.connection.update(
      'media',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: [one.id],
    );
    await f.database.connection.insert('media', {
      'id': 'video-filter-fixture',
      'trip_id': 'trip-a',
      'event_id': 'event-a',
      'media_type': 'VIDEO',
      'local_path': '${f.root.path}/test-only.mp4',
      'byte_size': 1,
      'content_type': 'video/mp4',
      'updated_at': 1,
    });
    expect(
      (await f.repository.listImages('trip-a', 'event-a')).single.id,
      two.id,
    );
    await f.database.connection.update(
      'place_event',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['event-a'],
    );
    await expectLater(
      f.repository.listImages('trip-a', 'event-a'),
      throwsA(_code('target_invalid')),
    );
  });
}

Matcher _code(String code) =>
    isA<ImageImportException>().having((e) => e.code, 'code', code);
const _resumeId = 'e0100000-0000-4000-8000-000000000004';
Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

// 测试只在本轮生成的临时目录和 SQLite 文件中操作
class _Fixture {
  _Fixture(this.root, this.database)
    : repository = MediaRepository(database.connection);
  final Directory root;
  AppDatabase database;
  MediaRepository repository;
  final picker = _Picker();
  late final store = LocalImageStore(
    directoryProvider: () async => Directory('${root.path}/images'),
    journalPath: '${root.path}/pending.json',
  );
  ImageImportService service({
    LocalImageStore? store,
    bool recovery = false,
    ImageImportLimits limits = const ImageImportLimits(),
  }) => ImageImportService(
    repository: repository,
    picker: picker,
    store: store ?? this.store,
    recoverLostDataEnabled: recovery,
    limits: limits,
  );
  Future<File> source(String name) =>
      File('../docs/qa/E01/fixtures/$name').copy('${root.path}/$name');
  static Future<_Fixture> open() async {
    final root = await Directory.systemTemp.createTemp('yixing-e01-core-');
    final db = await AppDatabase.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${root.path}/records.sqlite',
    );
    for (final id in ['trip-a', 'trip-b']) {
      await db.connection.insert('trip', {
        'id': id,
        'title': '隔离测试',
        'status': 'ENDED',
        'time_zone': 'UTC',
        'started_at': 1,
        'ended_at': 10000,
        'updated_at': 1,
      });
    }
    for (final target in [
      ('trip-a', 'event-a'),
      ('trip-a', 'event-b'),
      ('trip-b', 'event-c'),
    ]) {
      await db.connection.insert('place_event', {
        'id': target.$2,
        'trip_id': target.$1,
        'place_name': '测试地点',
        'category': 'OTHER',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': 2,
        'updated_at': 2,
      });
    }
    return _Fixture(root, db);
  }
}

class _Picker implements ImagePickerAdapter {
  int calls = 0, recoverCalls = 0;
  XFile? lost;
  Future<XFile?> Function() next = () async => null;
  @override
  Future<XFile?> pickImage() {
    calls++;
    return next();
  }

  @override
  Future<XFile?> recoverLostImage() async {
    recoverCalls++;
    final result = lost;
    lost = null;
    return result;
  }
}

class _NativePicker extends ImagePicker {
  Object? error;
  bool? metadata;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    metadata = requestFullMetadata;
    if (error != null) throw error!;
    return null;
  }
}

class _DeleteParentStore extends LocalImageStore {
  _DeleteParentStore(this.fixture, this.parent)
    : super(
        directoryProvider: () async => Directory('${fixture.root.path}/images'),
        journalPath: '${fixture.root.path}/pending.json',
      );
  final _Fixture fixture;
  final String parent;
  @override
  Future<void> copyImage(XFile source, String path, int limit) async {
    await super.copyImage(source, path, limit);
    await fixture.database.connection.update(
      parent,
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: [parent == 'trip' ? 'trip-a' : 'event-a'],
    );
  }
}

class _ClearFailedStore extends LocalImageStore {
  _ClearFailedStore(_Fixture fixture)
    : super(
        directoryProvider: () async => Directory('${fixture.root.path}/images'),
        journalPath: '${fixture.root.path}/pending.json',
      );
  @override
  Future<void> clearJournal() async =>
      throw const FileSystemException('隔离删除失败');
}

class _FailCopyStore extends LocalImageStore {
  _FailCopyStore(_Fixture fixture)
    : super(
        directoryProvider: () async => Directory('${fixture.root.path}/images'),
        journalPath: '${fixture.root.path}/pending.json',
      );
  @override
  Future<void> copyImage(XFile source, String path, int limit) =>
      super.copyImage(XFile('$path.missing'), path, limit);
}

class _TransientClearStore extends LocalImageStore {
  _TransientClearStore(_Fixture fixture)
    : super(
        directoryProvider: () async => Directory('${fixture.root.path}/images'),
        journalPath: '${fixture.root.path}/pending.json',
      );
  bool fail = true;
  @override
  Future<void> clearJournal() async {
    if (fail) {
      fail = false;
      throw const FileSystemException('隔离清理失败');
    }
    await super.clearJournal();
  }
}
