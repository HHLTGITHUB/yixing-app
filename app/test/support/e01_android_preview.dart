// Android 系统选图隔离入口，仅用于独立包 com.yixing.app.e01qa
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as paths;
import 'package:sqflite/sqflite.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_detail_page.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_form_page.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';

const _tripId = 'e0100000-0000-4000-8000-000000000001';
const _eventA = 'e0100000-0000-4000-8000-000000000002';
const _eventB = 'e0100000-0000-4000-8000-000000000003';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 独立包沙箱内的独立库，重启时保留导入记录而不重建数据
  final database = await AppDatabase.open(
    path: paths.join(await getDatabasesPath(), 'e01_qa.db'),
  );
  final stamp = DateTime.utc(2026, 10, 7, 4).millisecondsSinceEpoch;
  await database.connection.transaction((transaction) async {
    await transaction.insert('trip', {
      'id': _tripId,
      'title': '图片导入隔离测试',
      'status': 'ENDED',
      'time_zone': 'Asia/Shanghai',
      'started_at': stamp,
      'ended_at': stamp + 3600000,
      'updated_at': stamp,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    for (final entry in {
      _eventA: '地点一 · 测试数据',
      _eventB: '地点二 · 测试数据',
    }.entries) {
      await transaction.insert('place_event', {
        'id': entry.key,
        'trip_id': _tripId,
        'place_name': entry.value,
        'category': 'SIGHT',
        'source': 'MANUAL',
        'confirmation': 'CONFIRMED',
        'arrived_at': stamp + 600000,
        'departed_at': stamp + 1800000,
        'memo': '测试入口使用自制图片和独立数据库',
        'review': '测试文字，不含真实出行数据',
        'updated_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  });
  final media = MediaRepository(database.connection);
  final importer = ImageImportService.production(
    repository: media,
    databasePath: database.path,
  );
  String? notice;
  try {
    if (await importer.recoverLostImport() != null) notice = '上次照片已恢复';
  } on ImageImportException catch (error) {
    notice = error.message;
  }
  final trips = TripRepository(database.connection);
  final events = PlaceEventRepository(database.connection);
  final router = GoRouter(
    initialLocation: '/qa',
    routes: [
      GoRoute(
        path: '/qa',
        builder: (context, state) => Scaffold(
          appBar: AppBar(title: const Text('照片导入隔离测试')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('独立测试包、独立 SQLite，仅选择 E01QA 自制图片'),
              if (notice != null) Text(notice),
              const SizedBox(height: 24),
              for (final entry in {_eventA: '打开地点一', _eventB: '打开地点二'}.entries)
                FilledButton(
                  onPressed: () =>
                      context.push('/journeys/$_tripId/events/${entry.key}'),
                  child: Text(entry.value),
                ),
            ],
          ),
        ),
      ),
      GoRoute(path: '/journey-list', redirect: (_, _) => '/qa'),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId',
        builder: (context, state) => PlaceEventDetailPage(
          key: ValueKey(state.pathParameters['eventId']),
          tripRepository: trips,
          eventRepository: events,
          mediaRepository: media,
          imageImportService: importer,
          tripId: state.pathParameters['tripId']!,
          eventId: state.pathParameters['eventId']!,
        ),
      ),
      GoRoute(
        path: '/journeys/:tripId/events/:eventId/edit',
        builder: (context, state) => PlaceEventFormPage(
          tripRepository: trips,
          eventRepository: events,
          tripId: state.pathParameters['tripId']!,
          eventId: state.pathParameters['eventId']!,
        ),
      ),
    ],
  );
  runApp(
    MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
    ),
  );
}
