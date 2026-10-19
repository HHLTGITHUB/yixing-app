import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/domain/journey_time.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

import 'support/e02_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E02Fixture f;
  setUp(() async => f = await E02Fixture.open());
  tearDown(() => f.dispose());

  test('旧照片按需生成真实派生文件，原图与媒体计数元数据不变', () async {
    final media = await f.add('a');
    final original = await File(media.localPath).readAsBytes();
    final thumbnail = await f.cache.get(media);
    expect(thumbnail.path, isNot(media.localPath));
    expect(thumbnail.path, contains(ThumbnailCache.specification));
    final image = await f.cache.decodeFile(thumbnail.path, 8192);
    expect(image.width, lessThanOrEqualTo(384));
    expect(image.height, lessThanOrEqualTo(384));
    image.dispose();
    expect(await File(media.localPath).readAsBytes(), original);
    expect((await f.media.listImages('trip-a', 'event-0')).length, 1);
    expect(
      (await f.database.connection.query('media')).single['byte_size'],
      original.length,
    );
  });
  test('新导入提交后可生成，缓存写失败不会撤销导入', () async {
    final media = (await f.importer().importImage('trip-a', 'event-0'))!;
    final blocker = File('${f.root.path}/blocker');
    await blocker.writeAsString('测试故障');
    final cache = ThumbnailCache(
      directoryProvider: () async => Directory(blocker.path),
    );
    await expectLater(cache.get(media), throwsA(isA<ImageImportException>()));
    expect((await f.media.listImages('trip-a', 'event-0')).single.id, media.id);
    expect(await File(media.localPath).exists(), isTrue);
    expect(await File((await f.cache.get(media)).path).exists(), isTrue);
  });
  test('重复请求去重，生成与预览共同最多两个解码任务', () async {
    final images = [for (var i = 0; i < 6; i++) await f.add('p$i')];
    final cache = _MeasuredCache(f.root);
    final first = cache.get(images.first);
    expect(identical(first, cache.get(images.first)), isTrue);
    final tasks = [first, ...images.skip(1).map(cache.get)];
    final preview = cache.loadPreview(images.first);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(cache.maximum, 2);
    cache.gate.complete();
    await Future.wait(tasks);
    (await preview).dispose();
    expect(cache.calls, 7);
    expect(cache.maximum, 2);
  });
  for (final damage in ['missing', 'corrupt', 'interrupted', 'stale-spec']) {
    test('缓存 $damage 可重建且不改变原图', () async {
      final media = await f.add('a');
      final first = await f.cache.get(media);
      final file = File(first.path);
      final original = await File(media.localPath).readAsBytes();
      if (damage == 'missing') await file.delete();
      if (damage == 'corrupt') await file.writeAsBytes([0, 1, 2]);
      if (damage == 'interrupted') {
        await File('${file.path}.json').delete();
        await File('${file.path}.part').writeAsBytes([0, 1]);
      }
      if (damage == 'stale-spec') {
        await File('${file.path}.json').writeAsString('{}');
      }
      final rebuilt = await f.cache.get(media);
      final image = await f.cache.decodeFile(rebuilt.path, 384);
      image.dispose();
      expect(await File(media.localPath).readAsBytes(), original);
      expect(await File('${file.path}.part').exists(), isFalse);
    });
  }
  test('排序不重新生成缩略图，原图缺失仍可显示带标记缓存但预览失败', () async {
    final a = await f.add('a');
    await f.add('b');
    final before = await f.cache.get(a);
    final modified = (await File(before.path).stat()).modified;
    await f.media.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: await f.media.listImages('trip-a', 'event-0'),
      orderedIds: ['b', 'a'],
    );
    expect((await File((await f.cache.get(a)).path).stat()).modified, modified);
    await File(a.localPath).delete();
    expect((await f.cache.get(a)).originalMissing, isTrue);
    await expectLater(
      f.cache.loadPreview(a),
      throwsA(_code('original_missing')),
    );
  });
  test('无缓存的缺失原图与解码失败区分，失败不无限重试', () async {
    final a = await f.add('a');
    await File(a.localPath).delete();
    await expectLater(f.cache.get(a), throwsA(_code('original_missing')));
    await File(a.localPath).writeAsBytes([0, 1, 2]);
    await expectLater(f.cache.get(a), throwsA(_code('decode_failed')));
    await f.source.copy(a.localPath);
    expect((await f.cache.get(a)).originalMissing, isFalse);
  });
  test('文件库重开持久顺序、稳定并列及重复提交后追加', () async {
    await f.add('b');
    await f.add('a');
    await f.add('c');
    await f.database.connection.update('media', {'sort_order': 0});
    final before = await f.media.listImages('trip-a', 'event-0');
    expect(before.map((i) => i.id), ['a', 'b', 'c']);
    for (var i = 0; i < 2; i++) {
      await f.media.reorderImages(
        tripId: 'trip-a',
        eventId: 'event-0',
        expected: before,
        orderedIds: ['c', 'a', 'b'],
      );
    }
    await f.reopen();
    expect((await f.media.listImages('trip-a', 'event-0')).map((i) => i.id), [
      'c',
      'a',
      'b',
    ]);
    await f.add('d');
    expect((await f.media.listImages('trip-a', 'event-0')).map((i) => i.id), [
      'c',
      'a',
      'b',
      'd',
    ]);
  });
  for (final ids in <List<String>>[
    ['a', 'a'],
    ['a'],
    ['a', 'foreign'],
  ]) {
    test('非法排序集合 $ids 不改变顺序', () async {
      await f.add('a');
      await f.add('b');
      await f.add('foreign', tripId: 'trip-b', eventId: 'event-2');
      final snapshot = await f.media.listImages('trip-a', 'event-0');
      await expectLater(
        f.media.reorderImages(
          tripId: 'trip-a',
          eventId: 'event-0',
          expected: snapshot,
          orderedIds: ids,
        ),
        throwsA(_code('sort_conflict')),
      );
      expect((await f.media.listImages('trip-a', 'event-0')).map((i) => i.id), [
        'a',
        'b',
      ]);
    });
  }
  for (final change in [
    'import',
    'media-delete',
    'event-delete',
    'trip-delete',
    'reorder',
  ]) {
    test('排序期间 $change 拒绝旧快照，不覆盖新数据', () async {
      await f.add('a');
      await f.add('b');
      await f.add('c');
      final before = await f.media.listImages('trip-a', 'event-0');
      if (change == 'import') await f.add('d');
      if (change == 'media-delete') {
        await f.database.connection.update(
          'media',
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: ['b'],
        );
      }
      if (change == 'event-delete') {
        await f.database.connection.update(
          'place_event',
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: ['event-0'],
        );
      }
      if (change == 'trip-delete') {
        await f.database.connection.update(
          'trip',
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: ['trip-a'],
        );
      }
      if (change == 'reorder') {
        await f.media.reorderImages(
          tripId: 'trip-a',
          eventId: 'event-0',
          expected: before,
          orderedIds: ['b', 'a', 'c'],
        );
      }
      await expectLater(
        f.media.reorderImages(
          tripId: 'trip-a',
          eventId: 'event-0',
          expected: before,
          orderedIds: ['c', 'b', 'a'],
        ),
        throwsA(isA<ImageImportException>()),
      );
    });
  }
  test('事务第二条写入失败全部回滚', () async {
    await f.add('a');
    await f.add('b');
    await f.database.connection.execute(
      "CREATE TRIGGER e02_fail BEFORE UPDATE ON media WHEN OLD.id = 'a' BEGIN SELECT RAISE(ABORT, '测试写入故障'); END",
    );
    await expectLater(
      f.media.reorderImages(
        tripId: 'trip-a',
        eventId: 'event-0',
        expected: await f.media.listImages('trip-a', 'event-0'),
        orderedIds: ['b', 'a'],
      ),
      throwsA(_code('sort_failed')),
    );
    expect((await f.media.listImages('trip-a', 'event-0')).map((i) => i.id), [
      'a',
      'b',
    ]);
  });

  test('同毫秒往返排序仍使旧快照失效，重复目标顺序保持幂等', () async {
    await f.add('a');
    await f.add('b');
    await f.add('c');
    final repository = MediaRepository(
      f.database.connection,
      clock: () => DateTime.utc(2000),
    );
    final old = await repository.listImages('trip-a', 'event-0');
    await repository.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: old,
      orderedIds: ['b', 'a', 'c'],
    );
    final changed = await repository.listImages('trip-a', 'event-0');
    await repository.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: changed,
      orderedIds: ['a', 'b', 'c'],
    );
    await expectLater(
      repository.reorderImages(
        tripId: 'trip-a',
        eventId: 'event-0',
        expected: old,
        orderedIds: ['c', 'a', 'b'],
      ),
      throwsA(_code('sort_conflict')),
    );
    await repository.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: old,
      orderedIds: ['a', 'b', 'c'],
    );
  });
  test('整页摘要只取三张且计数真实，排除非图片和删除，顺序一致', () async {
    for (var i = 0; i < 8; i++) {
      await f.add('p$i');
    }
    await f.add('foreign', tripId: 'trip-b', eventId: 'event-2');
    await f.database.connection.update(
      'media',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['p0'],
    );
    await f.database.connection.update(
      'media',
      {'media_type': 'VIDEO'},
      where: 'id = ?',
      whereArgs: ['p1'],
    );
    final summary = await f.media.imageSummaries('trip-a', [
      'event-0',
      'event-1',
    ]);
    expect(summary['event-0']!.count, 6);
    expect(summary['event-0']!.preview.map((m) => m.id), ['p2', 'p3', 'p4']);
    expect(summary['event-1']!.count, 0);
    final images = await f.media.listImages('trip-a', 'event-0');
    final ids = images.map((m) => m.id).toList().reversed.toList();
    await f.media.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: images,
      orderedIds: ids,
    );
    expect(
      (await f.media.imageSummaries('trip-a', [
        'event-0',
      ]))['event-0']!.preview.map((m) => m.id),
      ids.take(3),
    );
  });
  test('失效父记录及查询失败不能冒充零张', () async {
    await expectLater(
      f.media.imageSummaries('trip-a', ['event-2']),
      throwsA(_code('target_invalid')),
    );
    await f.database.connection.update(
      'place_event',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    await expectLater(
      f.media.imageSummaries('trip-a', ['event-0']),
      throwsA(_code('target_invalid')),
    );
    await f.database.close();
    await expectLater(
      f.media.imageSummaries('trip-a', ['event-1']),
      throwsA(_code('query_failed')),
    );
  });
  test('跨天和同时间 ID 游标分页没有重复遗漏，旅程隔离', () async {
    final repository = PlaceEventRepository(f.database.connection);
    final stamp = DateTime.utc(2026, 5, 1, 16).millisecondsSinceEpoch;
    for (var i = 0; i < 101; i++) {
      await f.database.connection.insert('place_event', {
        'id': 'same-${i.toString().padLeft(3, '0')}',
        'trip_id': 'trip-a',
        'place_name': '测试边界$i',
        'category': 'OTHER',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': stamp,
        'updated_at': stamp,
      });
    }
    final ids = <String>[];
    var page = await repository.listByDate(
      'trip-a',
      const JourneyDate(2026, 5, 2),
    );
    ids.addAll(page.items.map((e) => e.id));
    while (page.nextCursor != null) {
      page = await repository.listByDate(
        'trip-a',
        const JourneyDate(2026, 5, 2),
        after: page.nextCursor,
      );
      ids.addAll(page.items.map((e) => e.id));
    }
    expect(ids.length, 102);
    expect(ids.toSet().length, ids.length);
    expect(ids.first, 'same-000');
    expect(ids.last, 'event-1');
    expect(ids, isNot(contains('event-2')));
  });
}

Matcher _code(String value) =>
    isA<ImageImportException>().having((e) => e.code, 'code', value);

class _MeasuredCache extends ThumbnailCache {
  _MeasuredCache(Directory root)
    : super(directoryProvider: () async => Directory('${root.path}/measured'));
  final gate = Completer<void>();
  int current = 0, maximum = 0, calls = 0;
  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    current++;
    calls++;
    if (current > maximum) maximum = current;
    await gate.future;
    try {
      return await super.decodeFile(path, edge);
    } finally {
      current--;
    }
  }
}
