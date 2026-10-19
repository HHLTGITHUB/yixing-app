// E04 Android 隔离包入口，自制图形与独立包数据，不读取正式用户记录
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open(
    path: paths.join(await getDatabasesPath(), 'yixing.db'),
  );
  final support = await getApplicationSupportDirectory();
  final photos = Directory(paths.join(support.path, 'e04-self-made'));
  await photos.create(recursive: true);
  final repository = MediaRepository(database.connection);
  for (var i = 0; i < 68; i++) {
    final id = 'e04-qa-trip-${i.toString().padLeft(3, '0')}';
    final stamp = DateTime.utc(
      2026,
      10,
      14,
      8,
    ).subtract(Duration(days: i)).millisecondsSinceEpoch;
    if ((await database.connection.query(
      'trip',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
    )).isEmpty) {
      await database.connection.insert('trip', {
        'id': id,
        'title': i == 0 ? 'E04测试数据 · 湖畔散步' : 'E04测试数据 · 第${i + 1}次漫步',
        'status': 'ENDED',
        'time_zone': 'Asia/Shanghai',
        'started_at': stamp,
        'ended_at': stamp + 7200000,
        'updated_at': stamp + 7200000,
        // 仅隔离包显式标记测试标签，正式入口不预置或回填城市
        'city_name': i == 1
            ? '上海'
            : i == 2
            ? '成都'
            : null,
      });
      await database.connection.insert('place_event', {
        'id': 'e04-qa-event-$i',
        'trip_id': id,
        'place_name': i == 67 ? 'E04测试数据 · 最早的码头 old-pier' : 'E04测试数据 · 湖畔第$i站',
        'category': i.isEven ? 'SIGHT' : 'FOOD',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': stamp,
        'updated_at': stamp,
      });
    }
  }
  for (var i = 0; i < 3; i++) {
    final file = File(paths.join(photos.path, 'e04-pattern-$i.png'));
    // 仅首次生成标记测试图片，重开不重写已有照片或排序
    if (!await file.exists()) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 640, 480),
        Paint()..color = [Colors.teal, Colors.indigo, Colors.orange][i],
      );
      canvas.drawCircle(
        const Offset(400, 140),
        80,
        Paint()..color = Colors.white70,
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 310, 640, 170),
        Paint()..color = Colors.black26,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(640, 480);
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      image.dispose();
      picture.dispose();
    }
    final id = 'e04-qa-photo-$i';
    if ((await database.connection.query(
      'media',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
    )).isEmpty) {
      await repository.commitImage(
        operationId: id,
        tripId: 'e04-qa-trip-000',
        eventId: 'e04-qa-event-0',
        localPath: file.path,
        byteSize: await file.length(),
        contentType: 'image/png',
      );
    }
  }
  runApp(
    YixingApp(
      repository: TripRepository(database.connection),
      eventRepository: PlaceEventRepository(database.connection),
      localRecordRepository: LocalRecordRepository(database.connection),
      mediaRepository: repository,
      thumbnailCache: ThumbnailCache.local(),
      hasSeenOnboarding: true,
    ),
  );
}
