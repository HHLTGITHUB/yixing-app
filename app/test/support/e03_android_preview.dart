// E03 Android 隔离入口：自制素材、独立库、真实原生读取器与播放器
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/media_picker_gate.dart';
import 'package:yixing_app/features/media/data/video_import_service.dart';
import 'package:yixing_app/features/media/data/video_platform.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/data/media_licenses.dart';
import 'package:yixing_app/features/media/domain/video_import_exception.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

const e03Trip = 'e0300000-0000-4000-8000-000000000010';
const e03Event = 'e0300000-0000-4000-8000-000000000020';
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerMediaLicenses();
  final database = await AppDatabase.open(
    path: paths.join(await getDatabasesPath(), 'e03_qa_v2.db'),
  );
  final support = await getApplicationSupportDirectory();
  final samples = Directory(paths.join(support.path, 'e03-self-made-v2'));
  await samples.create(recursive: true);
  await database.connection.transaction((tx) async {
    // 原旅程约束先于 OR IGNORE 执行，重开只读取既有测试旅程，不重复插入
    if ((await tx.query(
      'trip',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [e03Trip],
    )).isEmpty) {
      await tx.insert('trip', {
        'id': e03Trip,
        'title': 'E03 隔离测试 · 自制视频',
        'status': 'ACTIVE',
        'time_zone': 'Asia/Shanghai',
        'started_at': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
        'updated_at': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
      });
    }
    for (var i = 0; i < 62; i++) {
      await tx.insert('place_event', {
        'id': i == 61 ? e03Event : 'e03-test-event-$i',
        'trip_id': e03Trip,
        'place_name': i == 61
            ? '照片与短视频 · 测试数据'
            : i == 60
            ? '缺失视频 · 测试数据'
            : '第 ${i + 1} 站 · 测试数据',
        'category': 'SIGHT',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': DateTime.utc(
          2026,
          5,
          i >= 60 ? 2 : 1,
          6,
          i >= 60 ? i - 60 : i,
        ).millisecondsSinceEpoch,
        'memo': '隔离数据库与自制动态图形，不含真实用户媒体',
        'updated_at': DateTime.utc(2026, 5, 3).millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  });
  final media = MediaRepository(database.connection);
  final platform = NativeVideoPlatform();
  final evidence = <Map<String, Object?>>[];
  for (final name in [
    'self-made-landscape.mp4',
    'self-made-portrait.mp4',
    'self-made-rotation90.mp4',
    'self-made-too-long.mp4',
    'self-made-unsupported.mp4',
    'corrupt.mp4',
  ]) {
    final data = await rootBundle.load('qa-videos/$name');
    await File(
      paths.join(samples.path, name),
    ).writeAsBytes(data.buffer.asUint8List(), flush: true);
  }
  for (var i = 0; i < 3; i++) {
    final name = [
      'self-made-landscape.mp4',
      'self-made-portrait.mp4',
      'self-made-rotation90.mp4',
    ][i];
    final id = 'e0300000-0000-4000-8000-00000000010$i';
    var video = await media.findVideoOperation(id, e03Trip, e03Event);
    video ??= await VideoImportService(
      repository: media,
      picker: _VideoFile(paths.join(samples.path, name)),
      store: LocalVideoStore(
        directoryProvider: () async =>
            Directory(paths.join(support.path, 'media', 'videos-v2')),
        journalPath: '${database.path}.seed-video-$i',
      ),
      platform: platform,
      idGenerator: () => id,
    ).importVideo(e03Trip, e03Event);
    final metadata = video!.metadata!;
    evidence.add({
      'file': name,
      'savedId': video.id,
      'durationMs': metadata.durationMs,
      'width': metadata.width,
      'height': metadata.height,
      'rotation': metadata.rotation,
      'codec': metadata.codec,
      'bytes': video.byteSize,
    });
  }
  for (final entry in {
    'self-made-too-long.mp4': 'duration_too_long',
    'self-made-unsupported.mp4': 'format_unsupported',
    'corrupt.mp4': 'video_invalid',
  }.entries) {
    try {
      await VideoImportService(
        repository: media,
        picker: _VideoFile(paths.join(samples.path, entry.key)),
        store: LocalVideoStore(
          directoryProvider: () async =>
              Directory(paths.join(support.path, 'media', 'videos')),
          journalPath: '${database.path}.invalid-video',
        ),
        platform: platform,
      ).importVideo(e03Trip, e03Event);
      evidence.add({'file': entry.key, 'error': '意外接受，无通过声明'});
    } on VideoImportException catch (error) {
      evidence.add({
        'file': entry.key,
        'error': error.code,
        'expected': entry.value,
        'matches': error.code == entry.value,
      });
    }
  }
  if ((await media.listImages(e03Trip, e03Event)).isEmpty) {
    for (var i = 0; i < 2; i++) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(
        i == 0 ? Colors.teal.shade100 : Colors.orange.shade100,
        BlendMode.src,
      );
      canvas.drawCircle(
        const Offset(470, 80),
        45,
        Paint()..color = Colors.amber.shade200,
      );
      canvas.drawPath(
        Path()
          ..moveTo(0, 360)
          ..lineTo(180, 90)
          ..lineTo(400, 360)
          ..lineTo(500, 180)
          ..lineTo(640, 360)
          ..close(),
        Paint()..color = Colors.teal.shade500,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(640, 360);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final file = File(paths.join(samples.path, 'photo-$i.png'));
      await file.writeAsBytes(bytes.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      await ImageImportService(
        repository: media,
        picker: _ImageFile(file.path),
        store: LocalImageStore(
          directoryProvider: () async =>
              Directory(paths.join(support.path, 'media', 'images-v2')),
          journalPath: '${database.path}.seed-image',
        ),
      ).importImage(e03Trip, e03Event);
    }
  }
  final missingPath = paths.join(samples.path, 'intentionally-missing.mp4');
  if (await media.findVideoOperation(
        'e03-intentionally-missing',
        e03Trip,
        'e03-test-event-60',
      ) ==
      null) {
    await media.commitVideo(
      operationId: 'e03-intentionally-missing',
      tripId: e03Trip,
      eventId: 'e03-test-event-60',
      localPath: missingPath,
      byteSize: 100,
      metadata: (await media.listVideos(e03Trip, e03Event)).first.metadata!,
    );
  }
  await File(
    paths.join(support.path, 'e03-native-evidence.json'),
  ).writeAsString(jsonEncode(evidence), flush: true);
  debugPrint('E03_NATIVE ${jsonEncode(evidence)}');
  final gate = MediaPickerGate();
  final imageService = ImageImportService.production(
    repository: media,
    databasePath: database.path,
    pickerGate: gate,
  );
  final videoService = VideoImportService.production(
    repository: media,
    databasePath: database.path,
    imageService: imageService,
    pickerGate: gate,
    platform: platform,
  );
  String? notice;
  try {
    if (await videoService.recoverLostImport() != null) notice = '已恢复上次视频';
  } on VideoImportException catch (error) {
    notice = error.message;
  }
  try {
    if (await imageService.recoverLostImport() != null) notice = '已恢复上次照片';
  } on ImageImportException catch (error) {
    notice = error.message;
  }
  runApp(
    YixingApp(
      repository: TripRepository(database.connection),
      eventRepository: PlaceEventRepository(database.connection),
      localRecordRepository: LocalRecordRepository(database.connection),
      mediaRepository: media,
      imageImportService: imageService,
      videoImportService: videoService,
      videoCoverCache: VideoCoverCache.production(platform: platform),
      thumbnailCache: ThumbnailCache.production(),
      imageRecoveryNotice: notice,
      hasSeenOnboarding: true,
    ),
  );
}

class _VideoFile implements VideoPickerAdapter {
  _VideoFile(this.path);
  final String path;
  @override
  Future<XFile?> pickVideo() async => XFile(path);
  @override
  Future<XFile?> recoverLostVideo() async => null;
}

class _ImageFile implements ImagePickerAdapter {
  _ImageFile(this.path);
  final String path;
  @override
  Future<XFile?> pickImage() async => XFile(path);
  @override
  Future<XFile?> recoverLostImage() async => null;
}
