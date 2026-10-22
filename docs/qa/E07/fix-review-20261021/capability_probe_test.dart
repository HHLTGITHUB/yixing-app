// E07 修复独立复审：补充备份与两类清理能力分离的正式路由边界
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/backup/presentation/backup_page.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';

import '../../../../app/test/e07_integration_test.dart' as source;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  // 覆盖正式三组之外的组合，确认不会把备份能力与清理能力混为一谈
  for (final capabilities in [
    (true, false, false),
    (false, true, false),
    (false, false, true),
  ]) {
    final (backup, tripCleanup, eventCleanup) = capabilities;
    testWidgets('独立能力组合 $capabilities 的说明与实际入口一致', (tester) async {
      final f = (await tester.runAsync(source.E07Fixture.open))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(f.dispose);
      });
      await tester.pumpWidget(
        YixingApp(
          hasSeenOnboarding: true,
          repository: TripRepository(
            f.database.connection,
            cleanup: tripCleanup ? f.cleanup : null,
          ),
          eventRepository: PlaceEventRepository(
            f.database.connection,
            cleanup: eventCleanup ? f.cleanup : null,
          ),
          localRecordRepository: f.records,
          mediaRepository: f.media,
          backupService: backup
              ? LocalBackupService(
                  database: f.database.connection,
                  pickerGate: f.gate,
                  workspaceDirectory: () async =>
                      Directory('${f.root.path}/backup-work'),
                )
              : null,
          backupSaver: source.E07Saver(f.root),
        ),
      );
      await source.settle(tester);
      source.router(tester).go('/authorization?firstUse=1');
      await source.settle(tester);
      await tester.scrollUntilVisible(find.text('本机保存与隐私'), 250);
      expect(
        find.textContaining('本机记录页已开放本地备份'),
        backup ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('本地备份导出尚未开放'),
        backup ? findsNothing : findsOneWidget,
      );
      expect(find.textContaining('普通用户恢复入口尚未开放'), findsOneWidget);
      source.router(tester).go('/privacy');
      await source.settle(tester);
      await tester.scrollUntilVisible(find.text('本地备份'), 250);
      expect(
        find.textContaining('备份文件未加密'),
        backup ? findsOneWidget : findsNothing,
      );
      await tester.scrollUntilVisible(find.text('删除与文件清理'), 250);
      expect(find.textContaining('请以对应删除确认框的清理说明为准'), findsOneWidget);
      expect(find.textContaining('按引用分批清理'), findsNothing);
      expect(find.textContaining('暂不会自动释放'), findsNothing);
      source.router(tester).go('/records');
      await source.settle(tester);
      expect(find.text('本地备份'), backup ? findsOneWidget : findsNothing);
      source.router(tester).go('/backup');
      await source.settle(tester);
      expect(find.byType(BackupPage), backup ? findsOneWidget : findsNothing);
      expect(find.text('备份暂不可用'), backup ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
