import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';
import 'package:yixing_app/features/media/domain/video_media.dart';
import 'support/e03_fixture.dart';

Matcher code(String expected) =>
    isA<VideoImportException>().having((e) => e.code, 'code', expected);
const operation = 'e0300000-0000-4000-8000-000000000001';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture f;
  setUp(() async => f = await E03Fixture.open());
  tearDown(() async => f.base.dispose());

  test('持久副本、真实读取元数据、未知拍摄时间及重开', () async {
    final saved = (await f.service().importVideo('trip-a', 'event-0'))!;
    expect(
      await File(saved.localPath).readAsBytes(),
      await f.source.readAsBytes(),
    );
    expect(saved.localPath, isNot(f.source.path));
    expect(saved.metadata!.durationMs, 8000);
    expect(saved.durationLabel, '00:08');
    expect(f.platform.reads, 2);
    final row = (await f.base.database.connection.query('media')).single;
    expect(row['captured_at'], isNull);
    expect(row['object_key'], isNull);
    await f.base.reopen();
    expect(
      (await f.base.media.listVideos('trip-a', 'event-0')).single.id,
      saved.id,
    );
    expect(await f.store.readJournal(), isNull);
  });
  test('取消不会写库、留日志或删除已有照片', () async {
    final photo = await f.base.add('photo');
    f.picker.next = () async => null;
    expect(await f.service().importVideo('trip-a', 'event-0'), isNull);
    expect(await f.store.readJournal(), isNull);
    expect(await f.base.media.listVideos('trip-a', 'event-0'), isEmpty);
    expect(await File(photo.localPath).exists(), isTrue);
  });
  for (final error in [
    'permission_denied',
    'picker_failed',
    'platform_unsupported',
  ]) {
    test('选择 $error 保留原媒体并可重试', () async {
      final photo = await f.base.add('photo');
      f.picker.next = () async =>
          throw VideoImportException('测试失败', code: error);
      await expectLater(
        f.service().importVideo('trip-a', 'event-0'),
        throwsA(code(error)),
      );
      expect(await f.store.readJournal(), isNull);
      expect(await File(photo.localPath).exists(), isTrue);
    });
  }
  for (final invalid in [
    'read',
    'container',
    'corrupt',
    'codec',
    'duration',
    'bytes',
    'edge',
    'pixels',
    'rotation',
  ]) {
    test('校验 $invalid 拒绝且不影响已有媒体', () async {
      await f.base.add('photo');
      var limits = const VideoImportLimits();
      var expected = 'video_invalid';
      switch (invalid) {
        case 'read':
          f.picker.next = () async => XFile('${f.base.root.path}/absent.mp4');
          expected = 'read_failed';
        case 'container':
          await f.source.writeAsString('not a video despite mp4 extension');
          expected = 'format_unsupported';
        case 'corrupt':
          f.platform.inspectAction = (_) async =>
              throw const VideoImportException('损坏', code: 'video_invalid');
        case 'codec':
          f.platform.metadata = const VideoMetadata(
            durationMs: 8000,
            width: 640,
            height: 480,
            rotation: 0,
            codec: 'hevc',
          );
          expected = 'format_unsupported';
        case 'duration':
          limits = const VideoImportLimits(maxDurationMs: 7999);
          expected = 'duration_too_long';
        case 'bytes':
          limits = VideoImportLimits(maxBytes: await f.source.length() - 1);
          expected = 'file_too_large';
        case 'edge':
          limits = const VideoImportLimits(maxEdge: 1279);
          expected = 'dimensions_too_large';
        case 'pixels':
          limits = const VideoImportLimits(maxPixels: 1280 * 720 - 1);
          expected = 'dimensions_too_large';
        case 'rotation':
          f.platform.metadata = const VideoMetadata(
            durationMs: 8000,
            width: 640,
            height: 480,
            rotation: 45,
            codec: 'h264',
          );
      }
      await expectLater(
        f.service(limits: limits).importVideo('trip-a', 'event-0'),
        throwsA(code(expected)),
      );
      expect(await f.base.media.listImages('trip-a', 'event-0'), hasLength(1));
      expect(await f.base.media.listVideos('trip-a', 'event-0'), isEmpty);
      expect(await f.store.readJournal(), isNull);
    });
  }
  test('大小、时长、尺寸和像素边界值允许', () async {
    final saved = await f
        .service(
          limits: VideoImportLimits(
            maxBytes: await f.source.length(),
            maxDurationMs: 8000,
            maxEdge: 1280,
            maxPixels: 1280 * 720,
          ),
        )
        .importVideo('trip-a', 'event-0');
    expect(saved, isNotNull);
  });
  test('实际容器头与编码决定类型，扩展名不是校验依据', () async {
    final bytes = await f.source.readAsBytes();
    bytes.setRange(8, 12, 'qt  '.codeUnits);
    await f.source.writeAsBytes(bytes);
    await f.service().importVideo('trip-a', 'event-0');
    expect(
      (await f.base.database.connection.query('media')).single['content_type'],
      'video/quicktime',
    );
  });
  test('不支持平台在选择器打开前明确拒绝', () async {
    f.platform.supported = false;
    await expectLater(
      f.service().importVideo('trip-a', 'event-0'),
      throwsA(code('platform_unsupported')),
    );
    expect(f.picker.calls, 0);
  });
  test('重复点击、跨服务并发只选择一次且原目标保持', () async {
    final selection = Completer<XFile?>();
    f.picker.next = () => selection.future;
    final service = f.service();
    final importing = service.importVideo('trip-a', 'event-0');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await expectLater(
      f.service().importVideo('trip-a', 'event-1'),
      throwsA(code('busy')),
    );
    selection.complete(XFile(f.source.path));
    expect((await importing)!.eventId, 'event-0');
    expect(f.picker.calls, 1);
    expect(await f.base.media.listVideos('trip-a', 'event-1'), isEmpty);
  });
  for (final target in ['event', 'trip']) {
    test('异步返回前删除 $target 不提交且清理新副本', () async {
      f.platform.inspectAction = (_) async {
        await f.base.database.connection.update(
          target == 'event' ? 'place_event' : 'trip',
          {'deleted_at': 1},
          where: 'id = ?',
          whereArgs: [target == 'event' ? 'event-0' : 'trip-a'],
        );
        return f.platform.metadata;
      };
      await expectLater(
        f.service().importVideo('trip-a', 'event-0'),
        throwsA(code('target_invalid')),
      );
      expect(await f.base.database.connection.query('media'), isEmpty);
      expect(await f.store.readJournal(), isNull);
      expect(
        await Directory('${f.base.root.path}/videos').list().toList(),
        isEmpty,
      );
    });
  }
  test('归属不匹配在选择前拒绝', () async {
    await expectLater(
      f.service().importVideo('trip-b', 'event-0'),
      throwsA(code('target_invalid')),
    );
    expect(f.picker.calls, 0);
  });
  for (final failure in ['copy', 'database']) {
    test('$failure 失败保留可重试日志且清理本次副本', () async {
      final service = failure == 'copy'
          ? f.service(store: _FailStore(f.store))
          : VideoImportService(
              repository: _FailRepository(f.base.database.connection),
              picker: f.picker,
              store: f.store,
              platform: f.platform,
            );
      await expectLater(
        service.importVideo('trip-a', 'event-0'),
        throwsA(code(failure == 'copy' ? 'copy_failed' : 'database_failed')),
      );
      expect(await f.store.readJournal(), isNotNull);
      expect(await f.base.media.listVideos('trip-a', 'event-0'), isEmpty);
      expect(
        await Directory('${f.base.root.path}/videos').list().toList(),
        isEmpty,
      );
      expect(await f.service().recoverLostImport(), isNotNull);
      expect(f.picker.calls, 1);
    });
  }
  for (final partial in [false, true]) {
    test('恢复 ${partial ? '部分副本回退源缓存' : '完整副本且源丢失'} 幂等', () async {
      final path = await f.store.videoPath(operation);
      final size = await f.source.length();
      await f.source.copy(path);
      if (partial) {
        await File(path).writeAsBytes([0, 0, 0]);
      } else {
        await f.source.delete();
      }
      await f.store.writeJournal(
        VideoImportJournal(
          id: operation,
          tripId: 'trip-a',
          eventId: 'event-0',
          source: f.source.path,
          localPath: path,
          byteSize: size,
        ),
      );
      expect((await f.service().recoverLostImport())!.id, operation);
      expect(await f.service().recoverLostImport(), isNull);
      expect(await f.base.media.listVideos('trip-a', 'event-0'), hasLength(1));
      expect(await File(path).length(), size);
    });
  }
  test('已提交日志清理失败后再次恢复不重复入库或误删', () async {
    final store = _UnclearStore(f.store);
    final saved = (await f
        .service(store: store)
        .importVideo('trip-a', 'event-0'))!;
    expect(await store.readJournal(), isNotNull);
    expect((await f.service().recoverLostImport())!.id, saved.id);
    expect(await File(saved.localPath).exists(), isTrue);
    expect(await f.base.media.listVideos('trip-a', 'event-0'), hasLength(1));
  });
  test('已有文件未登记为本操作时不覆盖或删除', () async {
    final path = await f.store.videoPath(operation);
    await File(path).writeAsString('已有文件');
    await expectLater(
      f.service(idGenerator: () => operation).importVideo('trip-a', 'event-0'),
      throwsA(code('operation_conflict')),
    );
    expect(await File(path).readAsString(), '已有文件');
  });
  test('坏副本已被其他媒体引用时不删除', () async {
    final path = await f.store.videoPath(operation);
    await File(path).writeAsBytes([1, 2, 3]);
    await f.base.media.commitImage(
      operationId: 'protected-photo',
      tripId: 'trip-a',
      eventId: 'event-1',
      localPath: path,
      byteSize: 3,
      contentType: 'image/png',
    );
    await f.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: f.source.path,
        localPath: path,
        byteSize: await f.source.length(),
      ),
    );
    await expectLater(
      f.service().recoverLostImport(),
      throwsA(code('operation_conflict')),
    );
    expect(await File(path).readAsBytes(), [1, 2, 3]);
  });
  test('有效待保存目标不能被另一个事件接管', () async {
    await f.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
        source: f.source.path,
      ),
    );
    await expectLater(
      f.service().importVideo('trip-a', 'event-1'),
      throwsA(code('pending_import')),
    );
    expect((await f.store.readJournal())!.eventId, 'event-0');
  });
  test('失效旧目标先结算，再允许新目标选择', () async {
    await f.store.writeJournal(
      const VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'gone',
      ),
    );
    expect(
      (await f.service().importVideo('trip-a', 'event-1'))!.eventId,
      'event-1',
    );
  });
  test('照片与视频共存、真实总计数与照片排序隔离', () async {
    final a = await f.base.add('photo-a');
    final b = await f.base.add('photo-b');
    final v = (await f.service().importVideo('trip-a', 'event-0'))!;
    await f.base.media.reorderImages(
      tripId: 'trip-a',
      eventId: 'event-0',
      expected: [a, b],
      orderedIds: [b.id, a.id],
    );
    expect(
      (await f.base.media.listImages('trip-a', 'event-0')).map((m) => m.id),
      [b.id, a.id],
    );
    expect(
      (await f.base.media.listVideos('trip-a', 'event-0')).single.sortOrder,
      v.sortOrder,
    );
    final counts = await f.base.media.tripCounts('trip-a');
    expect(counts.images, 2);
    expect(counts.videos, 1);
    expect(
      (await f.base.media.videoSummaries('trip-a', [
        'event-0',
        'event-1',
      ]))['event-0']!.preview.single.id,
      v.id,
    );
    await f.base.database.connection.update(
      'place_event',
      {'deleted_at': 1},
      where: 'id = ?',
      whereArgs: ['event-0'],
    );
    expect((await f.base.media.tripCounts('trip-a')).total, 0);
  });
  test('大量视频摘要只返回每事件一段，且按稳定顺序', () async {
    for (var i = 0; i < 45; i++) {
      await f.base.media.commitVideo(
        operationId: 'summary-$i',
        tripId: 'trip-a',
        eventId: 'event-0',
        localPath: f.source.path,
        byteSize: 100,
        metadata: f.platform.metadata,
      );
    }
    final summary = (await f.base.media.videoSummaries('trip-a', [
      'event-0',
    ]))['event-0']!;
    expect(summary.count, 45);
    expect(summary.preview.map((v) => v.id), ['summary-0']);
    expect(f.platform.covers, 0);
  });
  test('旋转与真实时长标记不伪造横竖尺寸', () {
    const info = VideoMetadata(
      durationMs: 601,
      width: 1280,
      height: 720,
      rotation: 90,
      codec: 'h264',
    );
    expect(info.displayAspectRatio, 720 / 1280);
    expect(formatVideoDuration(601), '00:01');
  });
  test('照片待恢复时视频不消费选择器结果', () async {
    final image = f.base.importer();
    final originalStore = LocalImageStore(
      directoryProvider: () async => Directory('${f.base.root.path}/images'),
      journalPath: '${f.base.root.path}/pending.json',
    );
    await originalStore.writeJournal(
      const ImageImportJournal(
        operationId: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
      ),
    );
    final service = VideoImportService(
      repository: f.base.media,
      picker: f.picker,
      store: f.store,
      platform: f.platform,
      imageService: image,
    );
    await expectLater(
      service.importVideo('trip-a', 'event-0'),
      throwsA(code('pending_import')),
    );
    expect(f.picker.calls, 0);
    expect(f.picker.recoverCalls, 0);
  });
  test('共享选择器锁在另一媒体操作期间拒绝', () async {
    final gate = MediaPickerGate()..acquire();
    final service = VideoImportService(
      repository: f.base.media,
      picker: f.picker,
      store: f.store,
      platform: f.platform,
      pickerGate: gate,
    );
    await expectLater(
      service.importVideo('trip-a', 'event-0'),
      throwsA(code('busy')),
    );
    expect(f.picker.calls, 0);
    gate.release();
  });
  test('v4 增量升级保留所有原表、照片、顺序和事件', () async {
    await f.base.add('migration-photo');
    final db = f.base.database.connection;
    await db.insert('track_point', {
      'id': 'point',
      'trip_id': 'trip-a',
      'latitude': 1.0,
      'longitude': 2.0,
      'accuracy_meters': 1.0,
      'recorded_at': 1,
    });
    final tables = [
      'trip',
      'place_event',
      'track_point',
      'tracking_session',
      'tracking_segment',
    ];
    final before = {for (final table in tables) table: await db.query(table)};
    final mediaBefore = await db.query(
      'media',
      columns: ['id', 'local_path', 'sort_order', 'updated_at'],
    );
    // E04 新结构从当前夹具移除后，才是原测试要求的 v4 起点
    await db.execute('DROP TABLE trip_cover');
    await db.execute('DROP INDEX idx_trip_city_history');
    await db.execute('ALTER TABLE trip DROP COLUMN city_name');
    for (final index in [
      'idx_media_trip_identity',
      'idx_trip_history',
      'idx_event_history',
    ]) {
      await db.execute('DROP INDEX $index');
    }
    await db.execute('DROP INDEX idx_media_event_type');
    for (final column in [
      'duration_ms',
      'video_width',
      'video_height',
      'video_rotation',
      'video_codec',
    ]) {
      await db.execute('ALTER TABLE media DROP COLUMN $column');
    }
    await db.setVersion(4);
    await f.base.reopen();
    expect(await f.base.database.connection.getVersion(), 7);
    for (final table in tables) {
      expect(await f.base.database.connection.query(table), before[table]);
    }
    expect(
      await f.base.database.connection.query(
        'media',
        columns: ['id', 'local_path', 'sort_order', 'updated_at'],
      ),
      mediaBefore,
    );
    expect(
      await f.base.database.connection.rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
  });

  test('系统选择只请求图库单段视频，不通过 maxDuration 裁剪源素材', () async {
    final native = _NativePicker();
    final picker = SystemVideoPickerAdapter(picker: native);
    expect(await picker.pickVideo(), isNull);
    expect(native.source, ImageSource.gallery);
    expect(native.maximumDuration, isNull);
  });
  test('系统权限、后端缺失和普通错误分类准确', () async {
    final native = _NativePicker();
    final picker = SystemVideoPickerAdapter(picker: native);
    for (final entry in {
      'photo_access_denied': 'permission_denied',
      'unknown': 'picker_failed',
    }.entries) {
      native.error = PlatformException(code: entry.key);
      await expectLater(picker.pickVideo(), throwsA(code(entry.value)));
    }
    native.error = MissingPluginException();
    await expectLater(
      picker.pickVideo(),
      throwsA(code('platform_unsupported')),
    );
  });
  test('只接受单段 VIDEO 恢复，图片和异常多结果明确拒绝', () async {
    final native = _NativePicker();
    final picker = SystemVideoPickerAdapter(picker: native);
    native.lost = LostDataResponse(
      files: [XFile(f.source.path)],
      type: RetrieveType.video,
    );
    expect((await picker.recoverLostVideo())!.path, f.source.path);
    native.lost = LostDataResponse(
      files: [XFile(f.source.path)],
      type: RetrieveType.image,
    );
    await expectLater(
      picker.recoverLostVideo(),
      throwsA(code('recovery_invalid')),
    );
    native.lost = LostDataResponse(
      files: [XFile(f.source.path), XFile(f.source.path)],
      type: RetrieveType.video,
    );
    await expectLater(
      picker.recoverLostVideo(),
      throwsA(code('recovery_invalid')),
    );
  });
  test('视频有原日志时恢复到原事件，无日志不消费图片丢失结果', () async {
    f.picker.recovered = () async => XFile(f.source.path);
    final service = VideoImportService(
      repository: f.base.media,
      picker: f.picker,
      store: f.store,
      platform: f.platform,
      recoverEnabled: true,
    );
    expect(await service.recoverLostImport(), isNull);
    expect(f.picker.recoverCalls, 0);
    await f.store.writeJournal(
      const VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'event-0',
      ),
    );
    expect((await service.recoverLostImport())!.eventId, 'event-0');
    expect(f.picker.recoverCalls, 1);
  });
  test('副本日志缺少原长度时拒绝猜测，保留已有文件', () async {
    final path = await f.store.videoPath(operation);
    await f.source.copy(path);
    await File(f.store.journalPath).writeAsString(
      '{"id":"$operation","tripId":"trip-a","eventId":"event-0","source":"unknown","localPath":"${path.replaceAll('\\', '\\\\')}"}',
    );
    await expectLater(
      f.service().recoverLostImport(),
      throwsA(code('journal_failed')),
    );
    expect(await File(path).length(), await f.source.length());
  });
  test('明确失效的旧照片日志不阻塞视频选择，也不消费共享恢复结果', () async {
    final imageStore = LocalImageStore(
      directoryProvider: () async => Directory('${f.base.root.path}/images'),
      journalPath: '${f.base.root.path}/pending.json',
    );
    await imageStore.writeJournal(
      const ImageImportJournal(
        operationId: operation,
        tripId: 'trip-a',
        eventId: 'gone',
      ),
    );
    final service = VideoImportService(
      repository: f.base.media,
      picker: f.picker,
      store: f.store,
      platform: f.platform,
      imageService: f.base.importer(),
    );
    expect(await service.importVideo('trip-a', 'event-0'), isNotNull);
    expect(await imageStore.readJournal(), isNull);
  });
  test('失败副本无法确认数据库引用时保留文件和原日志，恢复后可幂等重试', () async {
    f.platform.inspectAction = (path) async {
      if (path != f.source.path) {
        throw const VideoImportException('隔离测试：副本校验失败', code: 'video_invalid');
      }
      return f.platform.metadata;
    };
    final service = VideoImportService(
      repository: _UnknownReferenceRepository(f.base.database.connection),
      picker: f.picker,
      store: f.store,
      platform: f.platform,
    );
    await expectLater(
      service.importVideo('trip-a', 'event-0'),
      throwsA(code('video_invalid')),
    );
    final journal = (await f.store.readJournal())!;
    expect(await File(journal.localPath!).exists(), isTrue);
    expect(await f.base.media.listVideos('trip-a', 'event-0'), isEmpty);
    f.platform.inspectAction = null;
    expect((await f.service().recoverLostImport())!.id, journal.id);
    expect(await f.store.readJournal(), isNull);
  });
  test('失效旧目标的副本清理未确认时，不丢失日志或开始另一事件选择', () async {
    final path = await f.store.videoPath(operation);
    await f.source.copy(path);
    await f.store.writeJournal(
      VideoImportJournal(
        id: operation,
        tripId: 'trip-a',
        eventId: 'gone',
        source: f.source.path,
        localPath: path,
        byteSize: await f.source.length(),
      ),
    );
    final service = VideoImportService(
      repository: _UnknownReferenceRepository(f.base.database.connection),
      picker: f.picker,
      store: f.store,
      platform: f.platform,
    );
    await expectLater(
      service.importVideo('trip-a', 'event-1'),
      throwsA(code('copy_failed')),
    );
    expect(f.picker.calls, 0);
    expect((await f.store.readJournal())!.eventId, 'gone');
    expect(await File(path).exists(), isTrue);
    expect(
      (await f.service().importVideo('trip-a', 'event-1'))!.eventId,
      'event-1',
    );
    expect(await File(path).exists(), isFalse);
  });
}

class _UnknownReferenceRepository extends MediaRepository {
  _UnknownReferenceRepository(super.database);
  @override
  Future<bool> isPathReferenced(String localPath) async =>
      throw StateError('隔离测试：引用查询暂时不可用');
}

class _NativePicker extends ImagePicker {
  Object? error;
  ImageSource? source;
  Duration? maximumDuration;
  LostDataResponse lost = LostDataResponse.empty();
  @override
  Future<XFile?> pickVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async {
    this.source = source;
    maximumDuration = maxDuration;
    if (error != null) throw error!;
    return null;
  }

  @override
  Future<LostDataResponse> retrieveLostData() async => lost;
}

class _FailStore extends LocalVideoStore {
  _FailStore(LocalVideoStore source)
    : super(
        directoryProvider: source.directoryProvider,
        journalPath: source.journalPath,
      );
  @override
  Future<void> copyVideo(
    String source,
    String destination,
    int maxBytes,
  ) async => throw const FileSystemException('隔离测试：空间不足');
}

class _UnclearStore extends LocalVideoStore {
  _UnclearStore(LocalVideoStore source)
    : super(
        directoryProvider: source.directoryProvider,
        journalPath: source.journalPath,
      );
  @override
  Future<void> clearJournal() async =>
      throw const FileSystemException('隔离测试：清理日志失败');
}

class _FailRepository extends MediaRepository {
  _FailRepository(super.database);
  @override
  Future<VideoMedia> commitVideo({
    required String operationId,
    required String tripId,
    required String eventId,
    required String localPath,
    required int byteSize,
    required VideoMetadata metadata,
  }) async =>
      throw const VideoImportException('隔离测试写库失败', code: 'database_failed');
}
