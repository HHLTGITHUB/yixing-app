// Windows 实际 Flutter 引擎，正式路由和页面；所有数据为自制隔离测试数据
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/backup/data/backup_saver.dart';
import 'package:yixing_app/features/backup/data/local_backup_service.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';

import '../../../../app/test/e06_backup_test.dart' show E06Fixture;

const outputDirectory = String.fromEnvironment('E06_CAPTURE_DIR');

// 只对准备阶段注入可控等待，释放后执行完整真实备份，便于稳定观察处理中和取消
class _PausedService extends LocalBackupService {
  _PausedService(E06Fixture f)
    : super(
        database: f.db.connection,
        pickerGate: f.gate,
        workspaceDirectory: () async => f.target('operations'),
      );
  Completer<void>? pause;
  @override
  Future<BackupArtifact> create(
    BackupSelection selection, {
    BackupCancellation? cancellation,
    void Function(String)? progress,
  }) async {
    await pause?.future;
    return super.create(
      selection,
      cancellation: cancellation,
      progress: progress,
    );
  }
}

class _Saver implements BackupSaver {
  _Saver(this.fixture);
  final E06Fixture fixture;
  String mode = 'success';
  int attempts = 0, verified = 0;
  @override
  Future<String> destination() async => '隔离测试保存目录（真实文件写入），取消/失败由交接适配器注入';
  @override
  Future<String?> save(BackupArtifact artifact) async {
    attempts++;
    if (mode == 'cancel') return null;
    if (mode == 'failure') throw const FileSystemException('测试注入系统交接失败');
    final directory = Directory(p.join(outputDirectory, 'saved'));
    await directory.create(recursive: true);
    final path = await saveBackupToDirectory(artifact, directory);
    final db = await fixture.restorer.restore(
      File(path),
      fixture.target('page-restore-$attempts'),
    );
    final media = await db.connection.query('media');
    if (media.length !=
        ((artifact.manifest['photos'] == true ? 1 : 0) +
            (artifact.manifest['videos'] == true ? 1 : 0))) {
      throw StateError('页面产物恢复范围不符');
    }
    await db.close();
    verified++;
    return path;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  await (FontLoader('Roboto')..addFont(
        File(
          'C:/Windows/Fonts/msyh.ttc',
        ).readAsBytes().then(ByteData.sublistView),
      ))
      .load();
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  runApp(const _Preview());
}

class _Preview extends StatefulWidget {
  const _Preview();
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final boundary = GlobalKey();
  E06Fixture? fixture;
  _PausedService? service;
  _Saver? saver;
  double width = 390, height = 844, scale = 1;
  final checks = <Map<String, Object?>>[], captures = <Map<String, Object?>>[];
  final errors = <String>[];

  @override
  void initState() {
    super.initState();
    FlutterError.onError = (details) {
      errors.add(details.exceptionAsString());
      FlutterError.presentError(details);
    };
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      if (outputDirectory.isEmpty) throw StateError('须指定本轮独立输出目录');
      await Directory(outputDirectory).create(recursive: true);
      for (final viewport in [(390.0, 844.0, 1.0), (360.0, 800.0, 1.3)]) {
        final f = E06Fixture();
        await f.open();
        final s = _PausedService(f), save = _Saver(f);
        setState(() {
          fixture = f;
          service = s;
          saver = save;
          width = viewport.$1;
          height = viewport.$2;
          scale = viewport.$3;
        });
        await _frame();
        router.go('/records');
        await _frame();
        await _press('本地备份');
        await _frame();
        await _capture('normal', '选择已结束旅程');
        final choice =
            _all((w) => w is CheckboxListTile).first.widget as CheckboxListTile;
        choice.onChanged!(true);
        await _frame();
        s.pause = Completer<void>();
        await _press('生成并保存备份');
        await _capture('processing', '正在准备一致快照');
        await _press('取消备份');
        s.pause!.complete();
        await _waitNotice('已取消');
        await _capture('cancel-prepare', '已取消，未导出');
        s.pause = null;
        save.mode = 'cancel';
        await _press('生成并保存备份');
        await _waitNotice('已取消保存');
        await _capture('cancel-save', '已取消保存，未导出备份');
        save.mode = 'failure';
        await _press('生成并保存备份');
        await _waitNotice('系统保存未完成');
        await _capture('handoff-failed', '系统保存未完成，未导出');
        save.mode = 'success';
        await _press('生成并保存备份');
        await _waitNotice('已导出并校验');
        await _capture('metadata-success', '不含照片，不含视频');
        for (final e in _all((w) => w is SwitchListTile)) {
          (e.widget as SwitchListTile).onChanged!(true);
        }
        await _frame();
        await _press('生成并保存备份');
        await _waitNotice('包含照片，包含视频');
        await _capture('media-success', '包含照片，包含视频');
        await f.photo.delete();
        await _press('生成并保存备份');
        await _waitNotice('备份失败');
        await _capture('missing-failed', '备份失败');
        checks.add({
          'scene': 'saved-archives-restored',
          'matches': save.verified == 2,
          'verified': save.verified,
        });
        if (save.verified != 2) throw StateError('页面保存产物未完成两次真实恢复验证');
        router.pop();
        await _frame();
        await f.db.connection.update('trip', {'deleted_at': 1000});
        await _press('本地备份');
        await _frame();
        await _capture('empty', '没有可备份的旅程');
        setState(() => fixture = null);
        await _frame();
        await f.close();
      }
      await _save();
      exit(errors.isEmpty ? 0 : 1);
    } catch (error, stack) {
      errors.add('$error');
      debugPrint('E06_PAGE_FAILURE $error\n$stack');
      await _save();
      exit(1);
    }
  }

  List<Element> _all(bool Function(Widget) test, {Element? within}) {
    final results = <Element>[];
    void visit(Element e) {
      if (test(e.widget) && (ModalRoute.of(e)?.isCurrent ?? true))
        results.add(e);
      e.visitChildren(visit);
    }

    if (within != null) {
      visit(within);
    } else {
      boundary.currentContext!.visitChildElements(visit);
    }
    return results;
  }

  GoRouter get router =>
      (_all((w) => w is MaterialApp).single.widget as MaterialApp).routerConfig!
          as GoRouter;

  Future<void> _press(String text) async {
    final button = _all((w) => w is ButtonStyleButton).firstWhere(
      (e) => _all((w) => w is Text && w.data == text, within: e).isNotEmpty,
    );
    await Scrollable.ensureVisible(
      button,
      duration: const Duration(milliseconds: 100),
    );
    await _frame();
    final action = (button.widget as ButtonStyleButton).onPressed;
    if (action == null) throw StateError('按钮被意外禁用：$text');
    action();
    await _frame();
  }

  String get notice =>
      (_all(
                (w) =>
                    w is SelectableText && w.key == const Key('backup-notice'),
              ).single.widget
              as SelectableText)
          .data!;
  Future<void> _waitNotice(String text) async {
    for (var i = 0; i < 100; i++) {
      await _frame();
      if (notice.contains(text)) return;
    }
    throw StateError('反馈超时：$text；实际 $notice');
  }

  Future<void> _frame() async {
    await Future<void>.delayed(const Duration(milliseconds: 160));
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> _capture(String scene, String expected) async {
    final present = _all(
      (w) =>
          w is Text && (w.data?.contains(expected) ?? false) ||
          w is SelectableText && (w.data?.contains(expected) ?? false),
    ).isNotEmpty;
    checks.add({
      'scene': scene,
      'expected': expected,
      'matches': present,
      'viewport': [width, height],
      'scale': scale,
    });
    if (!present) throw StateError('页面反馈不符 $scene: $expected');
    if (scene != 'normal' && scene != 'empty') {
      final feedback = _all(
        (w) => w is SelectableText && w.key == const Key('backup-notice'),
      ).single;
      await Scrollable.ensureVisible(
        feedback,
        alignment: 0.2,
        duration: const Duration(milliseconds: 100),
      );
      await _frame();
    }
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage(pixelRatio: 1);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final name = '$scene-${width.toInt()}-${height.toInt()}-$scale.png';
    await File(
      p.join(outputDirectory, name),
    ).writeAsBytes(data.buffer.asUint8List());
    image.dispose();
    captures.add({
      'file': name,
      'viewport': [width, height],
      'scale': scale,
      'route': router.routerDelegate.currentConfiguration.uri.toString(),
    });
  }

  Future<void> _save() =>
      File(p.join(outputDirectory, 'evidence.json')).writeAsString(
        jsonEncode({
          'platform': 'Windows flutter-tester 实际 Flutter 引擎；正式路由、组件与业务服务',
          'font': 'Microsoft YaHei 本机字体注册为 Roboto',
          'dpr': 1,
          'data': 'E06 临时 SQLite 与自制媒体；仅准备等待/系统保存取消/失败为显式测试注入',
          'checks': checks,
          'captures': captures,
          'flutterErrors': errors,
        }),
      );

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: OverflowBox(
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: RepaintBoundary(
          key: boundary,
          child: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              devicePixelRatio: 1,
              padding: const EdgeInsets.only(top: 24, bottom: 34),
              textScaler: TextScaler.linear(scale),
            ),
            child: Column(
              children: [
                const ColoredBox(
                  color: Color(0xFFE0F2F1),
                  child: SizedBox(
                    height: 24,
                    child: Center(
                      child: Text(
                        'E06 自制隔离测试 · Windows 实际 Flutter 页面',
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontSize: 10,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: fixture == null
                      ? const ColoredBox(color: Colors.white)
                      : YixingApp(
                          key: ValueKey(fixture),
                          hasSeenOnboarding: true,
                          backupService: service,
                          backupSaver: saver,
                          repository: TripRepository(fixture!.db.connection),
                          eventRepository: PlaceEventRepository(
                            fixture!.db.connection,
                          ),
                          localRecordRepository: LocalRecordRepository(
                            fixture!.db.connection,
                          ),
                          mediaRepository: fixture!.source.media,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
