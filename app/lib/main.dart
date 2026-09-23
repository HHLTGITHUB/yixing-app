import 'package:flutter/material.dart';

import 'app.dart';
import 'core/storage/app_database.dart';
import 'features/journeys/data/place_event_repository.dart';
import 'features/journeys/data/trip_repository.dart';
import 'features/profile/data/local_record_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // 数据库打开后再进入首页，避免把读取失败显示成空旅程
    final database = await AppDatabase.open();
    runApp(
      YixingApp(
        repository: TripRepository(database.connection),
        eventRepository: PlaceEventRepository(database.connection),
        localRecordRepository: LocalRecordRepository(database.connection),
      ),
    );
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('暂时无法打开本机记录，请重新启动应用'))),
      ),
    );
  }
}
