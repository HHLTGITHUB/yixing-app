// Android 独立 E02 测试包入口，自制素材与独立库，不访问正式应用数据
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const tripId = 'e0200000-0000-4000-8000-000000000001';
  const eventId = 'e0200000-0000-4000-8000-000000000002';
  final database = await AppDatabase.open(
    path: paths.join(await getDatabasesPath(), 'e02_qa.db'),
  );
  final started = DateTime.utc(2026, 5, 1).millisecondsSinceEpoch;
  final ended = DateTime.utc(2026, 5, 3).millisecondsSinceEpoch;
  await database.connection.transaction((tx) async {
    await tx.insert('trip', {
      'id': tripId,
      'title': 'E02 隔离测试数据 · 湖畔慢慢走',
      'status': 'ENDED',
      'time_zone': 'Asia/Shanghai',
      'started_at': started,
      'ended_at': ended,
      'updated_at': ended,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    for (var i = 0; i < 62; i++) {
      await tx.insert('place_event', {
        'id': i == 61 ? eventId : 'e02-test-event-$i',
        'trip_id': tripId,
        'place_name': i == 61 ? '照片与排序 · 测试数据' : '第 ${i + 1} 站 · 测试数据',
        'category': 'SIGHT',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': DateTime.utc(
          2026,
          5,
          i == 61 ? 2 : 1,
          6,
          i == 61 ? 20 : i,
        ).millisecondsSinceEpoch,
        'memo': '自制素材与隔离数据库，不含真实用户记录',
        'updated_at': ended,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  });
  final media = MediaRepository(database.connection);
  final support = await getApplicationSupportDirectory();
  final fixtureDirectory = Directory(paths.join(support.path, 'e02-self-made'));
  await fixtureDirectory.create(recursive: true);
  if ((await media.listImages(tripId, eventId)).isEmpty) {
    for (var i = 0; i < 4; i++) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawColor(
        [
          Colors.teal.shade100,
          Colors.orange.shade100,
          Colors.blue.shade100,
          Colors.green.shade100,
        ][i],
        BlendMode.src,
      );
      canvas.drawCircle(
        const Offset(700, 180),
        90,
        Paint()..color = Colors.amber.shade100,
      );
      canvas.drawPath(
        Path()
          ..moveTo(0, 550)
          ..lineTo(300, 230 + i * 35)
          ..lineTo(650, 550)
          ..lineTo(950, 280)
          ..lineTo(1200, 600)
          ..lineTo(0, 800)
          ..close(),
        Paint()..color = Colors.teal.shade400,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(1200, 800);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(paths.join(fixtureDirectory.path, 'self-made-$i.png'));
      await file.writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      await ImageImportService(
        repository: media,
        picker: _SelfMadePicker(file.path),
        store: LocalImageStore(
          directoryProvider: () async =>
              Directory(paths.join(support.path, 'media', 'images')),
          journalPath: '${database.path}.seed',
        ),
      ).importImage(tripId, eventId);
    }
  }
  final importer = ImageImportService.production(
    repository: media,
    databasePath: database.path,
  );
  String? recoveryNotice;
  try {
    if (await importer.recoverLostImport() != null) recoveryNotice = '已恢复上次照片';
  } on ImageImportException catch (error) {
    recoveryNotice = error.message;
  }
  runApp(
    YixingApp(
      repository: TripRepository(database.connection),
      eventRepository: PlaceEventRepository(database.connection),
      localRecordRepository: LocalRecordRepository(database.connection),
      mediaRepository: media,
      imageImportService: importer,
      imageRecoveryNotice: recoveryNotice,
      thumbnailCache: ThumbnailCache.production(),
      hasSeenOnboarding: true,
    ),
  );
}

class _SelfMadePicker implements ImagePickerAdapter {
  const _SelfMadePicker(this.path);
  final String path;
  @override
  Future<XFile?> pickImage() async => XFile(path);
  @override
  Future<XFile?> recoverLostImage() async => null;
}
