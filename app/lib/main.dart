import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import 'features/backup/data/local_backup_service.dart';
import 'features/media/data/local_media_cleanup.dart';

import 'app.dart';
import 'core/storage/app_database.dart';
import 'features/journeys/data/place_event_repository.dart';
import 'features/journeys/data/trip_repository.dart';
import 'features/media/data/image_import_service.dart';
import 'features/media/data/media_repository.dart';
import 'features/media/data/thumbnail_cache.dart';
import 'features/media/data/media_picker_gate.dart';
import 'features/media/data/video_import_service.dart';
import 'features/media/data/video_cover_cache.dart';
import 'features/media/data/media_licenses.dart';
import 'features/media/domain/video_import_exception.dart';
import 'features/profile/data/local_record_repository.dart';
import 'features/profile/data/onboarding_store.dart';
import 'features/tracking/data/tracking_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerMediaLicenses();
  try {
    // 数据库打开后加载引导进度，避免把读取失败显示成空旅程
    final database = await AppDatabase.open();
    final onboarding = OnboardingStore(database.path);
    final hasSeenOnboarding = await onboarding.hasSeen();
    final mediaRepository = MediaRepository(database.connection);
    final pickerGate = MediaPickerGate();
    final imageImportService = ImageImportService.production(
      repository: mediaRepository,
      databasePath: database.path,
      pickerGate: pickerGate,
    );
    final videoImportService = VideoImportService.production(
      repository: mediaRepository,
      databasePath: database.path,
      imageService: imageImportService,
      pickerGate: pickerGate,
    );
    String? imageRecoveryNotice;
    // Android 仅取回已发起选择的结果，不在启动时申请相册访问
    try {
      if (await videoImportService.recoverLostImport() != null) {
        imageRecoveryNotice = '已恢复并保存上次选择的视频';
      }
    } on VideoImportException catch (error) {
      imageRecoveryNotice = error.message;
    }
    try {
      final recovered = await imageImportService.recoverLostImport();
      if (recovered != null) {
        imageRecoveryNotice = '已恢复并保存上次选择的照片';
      }
    } on ImageImportException catch (error) {
      imageRecoveryNotice = error.message;
    } catch (_) {
      imageRecoveryNotice = '上次照片暂未恢复，可回到原地点重试';
    }
    final cleanup = LocalMediaCleanup.production(
      database.connection,
      pickerGate,
    );
    runApp(
      YixingApp(
        backupService: Platform.isIOS
            ? null
            : LocalBackupService(
                database: database.connection,
                pickerGate: pickerGate,
                workspaceDirectory: () async => Directory(
                  paths.join(
                    (await getApplicationSupportDirectory()).path,
                    'backup-operations',
                  ),
                ),
              ),
        hasSeenOnboarding: hasSeenOnboarding,
        onOnboardingComplete: onboarding.markSeen,
        repository: TripRepository(database.connection, cleanup: cleanup),
        eventRepository: PlaceEventRepository(
          database.connection,
          cleanup: cleanup,
        ),
        mediaRepository: mediaRepository,
        imageImportService: imageImportService,
        videoImportService: videoImportService,
        videoCoverCache: VideoCoverCache.production(),
        thumbnailCache: ThumbnailCache.production(),
        imageRecoveryNotice: imageRecoveryNotice,
        localRecordRepository: LocalRecordRepository(database.connection),
        trackingRepository: TrackingRepository(
          database.connection,
          database.path,
        ),
      ),
    );
    // 导入恢复完成后尝试一批，不等待清理阻塞首屏，也不自动循环
    unawaited(cleanup.run());
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('暂时无法打开本机记录，请重新启动应用'))),
      ),
    );
  }
}
