// E02 复审探针，复制到 app/test 临时运行，不计入正式测试数
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/presentation/photo_thumbnail.dart';

import 'support/e02_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('复审：可容错解码的截断 PNG 缓存仍应重建', () async {
    final f = await E02Fixture.open();
    try {
      final media = await f.add('review-partial');
      final cached = await f.cache.get(media);
      final file = File(cached.path);
      final complete = await file.readAsBytes();
      final failures = <String>[];
      for (final length in [complete.length ~/ 2, complete.length * 9 ~/ 10, complete.length - 12]) {
        await file.writeAsBytes(complete.sublist(0, length), flush: true);
        await f.cache.get(media);
        final after = await file.length();
        debugPrint('PNG 缓存完整=${complete.length}，截断=$length，读取后=$after');
        if (after != complete.length) failures.add('$length -> $after');
      }
      expect(failures, isEmpty, reason: '截断缓存不应仅因原生解码器容错而被继续当作完整缓存');
    } finally { await f.dispose(); }
  });

  test('对照：仅缺 IEND 的缓存在当前引擎像素没有变化', () async {
    final f = await E02Fixture.open();
    try {
      final media = await f.add('review-pixel-control');
      final cached = await f.cache.get(media); final file = File(cached.path);
      final bytes = await file.readAsBytes();
      final first = await f.cache.decodeFile(file.path, 384);
      final expected = (await first.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List(); first.dispose();
      await file.writeAsBytes(bytes.sublist(0, bytes.length - 12));
      final second = await f.cache.decodeFile(file.path, 384);
      final actual = (await second.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List(); second.dispose();
      var same = actual.length == expected.length;
      for (var i = 0; same && i < actual.length; i++) { if (actual[i] != expected[i]) same = false; }
      debugPrint('仅缺 IEND：解码像素相同=$same，原图仍完整=${await File(media.localPath).exists()}');
      expect(same, isTrue);
    } finally { await f.dispose(); }
  });

  testWidgets('复审：照片格销毁后应撤销未开始的原图生成任务', (tester) async {
    final f = (await tester.runAsync(() => E02Fixture.open()))!;
    final media = (await tester.runAsync(() async => [for (var i = 0; i < 18; i++) await f.add('review-queue-$i')]))!;
    final cache = _BlockedCache(f.root);
    await tester.pumpWidget(MaterialApp(home: Wrap(children: [for (final photo in media) SizedBox(width: 100, height: 100, child: PhotoThumbnail(media: photo, cache: cache))])));
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && cache.started.length < 2; i++) { await Future<void>.delayed(const Duration(milliseconds: 10)); await tester.pump(const Duration(milliseconds: 16)); }
    });
    expect(cache.started.length, 2);
    await tester.pumpWidget(const SizedBox());
    final preview = cache.loadPreview(media.last);
    final sourceCallsAtExit = cache.started.length;
    var previewDone = false;
    ui.Image? previewImage;
    preview.then((image) { previewImage = image; previewDone = true; });
    await tester.runAsync(() async {
      cache.release.complete();
      for (var i = 0; i < 500 && !previewDone; i++) { await Future<void>.delayed(const Duration(milliseconds: 10)); await tester.pump(const Duration(milliseconds: 16)); }
      expect(previewDone, isTrue);
      previewImage!.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    final starts = [...cache.started];
    debugPrint('退出页面时已开始=$sourceCallsAtExit，解码启动顺序=$starts');
    tester.binding.imageCache.clear(); tester.binding.imageCache.clearLiveImages();
    await tester.runAsync(f.dispose);
    expect(starts.where((entry) => entry == 384).length, lessThanOrEqualTo(2), reason: '已销毁照片格的排队任务仍全部执行，新预览等待它们完成');
  });

  testWidgets('复审：详情返回的迟到刷新不能覆盖用户新选择的日期', (tester) async {
    final f = (await tester.runAsync(() => E02Fixture.open()))!;
    addTearDown(() async { await tester.pumpWidget(const SizedBox()); await tester.runAsync(f.dispose); });
    tester.view.physicalSize = const Size(390, 844); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final delayed = _DelayedDatabase(f.database.connection);
    await tester.pumpWidget(YixingApp(repository: TripRepository(delayed), eventRepository: PlaceEventRepository(f.database.connection), localRecordRepository: LocalRecordRepository(f.database.connection), mediaRepository: f.media, imageImportService: f.importer(), thumbnailCache: f.cache, hasSeenOnboarding: true));
    await tester.pumpAndSettle();
    final router = tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig! as GoRouter;
    router.go('/journeys/trip-a/journal'); await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '2026-05-01')); await tester.pumpAndSettle();
    await tester.tap(find.text('测试数据 · 湖畔第0站')); await tester.pumpAndSettle();
    final gate = Completer<void>(); delayed.nextRead = gate;
    await tester.tap(find.byTooltip('返回')); await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '2026-05-02')); await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2026-05-02')).selected, isTrue);
    gate.complete(); await tester.pumpAndSettle();
    final newDateStillSelected = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '2026-05-02')).selected;
    debugPrint('用户已切换到 05-02，旧返回刷新结束后仍为 05-02=$newDateStillSelected');
    expect(newDateStillSelected, isTrue, reason: '迟到的旧日期 preferredDate 不得覆盖新的主动选择');
  });
}

class _DelayedDatabase implements Database {
  _DelayedDatabase(this.inner);
  final Database inner;
  Completer<void>? nextRead;
  @override
  Future<List<Map<String, Object?>>> query(String table, {bool? distinct, List<String>? columns, String? where, List<Object?>? whereArgs, String? groupBy, String? having, String? orderBy, int? limit, int? offset}) async {
    final gate = table == 'trip' && where == 'id = ? AND deleted_at IS NULL' ? nextRead : null;
    if (gate != null) nextRead = null;
    if (gate != null) await gate.future;
    return inner.query(table, distinct: distinct, columns: columns, where: where, whereArgs: whereArgs, groupBy: groupBy, having: having, orderBy: orderBy, limit: limit, offset: offset);
  }
  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql, [List<Object?>? arguments]) => inner.rawQuery(sql, arguments);
  @override
  Future<T> transaction<T>(Future<T> Function(Transaction) action, {bool? exclusive}) => inner.transaction(action, exclusive: exclusive);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BlockedCache extends ThumbnailCache {
  _BlockedCache(Directory root) : super(directoryProvider: () async => Directory('${root.path}/review-cache'));
  final release = Completer<void>();
  final started = <int>[];
  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    started.add(edge);
    await release.future;
    return super.decodeFile(path, edge);
  }
}
