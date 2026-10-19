import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/app.dart';
import 'package:yixing_app/core/storage/app_database.dart';
import 'package:yixing_app/core/theme/app_theme.dart';
import 'package:yixing_app/features/journeys/data/place_event_repository.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_detail_page.dart';
import 'package:yixing_app/features/journeys/presentation/place_event_form_page.dart';
import 'package:yixing_app/features/media/data/image_import_service.dart';
import 'package:yixing_app/features/media/data/media_repository.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/profile/data/local_record_repository.dart';
import 'package:yixing_app/features/profile/presentation/authorization_page.dart';
import 'package:yixing_app/features/profile/presentation/authorization_state.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('正式路由注入媒体后首访首页及详情不自动选图，授权状态保持未知', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await tester.runAsync(
      () => tester.pumpWidget(
        YixingApp(
          repository: fixture.trips,
          eventRepository: fixture.events,
          localRecordRepository: LocalRecordRepository(
            fixture.database.connection,
          ),
          mediaRepository: fixture.media,
          imageImportService: fixture.importer,
        ),
      ),
    );
    await _settle(tester);
    final authorization = tester.widget<AuthorizationPage>(
      find.byType(AuthorizationPage),
    );
    expect(authorization.imageImportAvailable, isTrue);
    final before = authorization.session.permissionFor(
      AuthorizationCapability.location,
    );
    expect(fixture.picker.calls, 0);
    await tester.runAsync(
      () => tester.tap(find.byKey(const ValueKey('defer-authorization'))),
    );
    await _settle(tester);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('旅程'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    final router =
        tester.widget<MaterialApp>(find.byType(MaterialApp)).routerConfig!
            as GoRouter;
    router.push('/journeys/trip-a/events/event-a');
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    expect(fixture.picker.calls, 0);
    fixture.picker.next = () async => XFile(fixture.image.path);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(
      authorization.session.permissionFor(AuthorizationCapability.location),
      before,
    );
  });

  testWidgets('进入详情只读照片，真实空状态不主动选图', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    expect(find.text('还没有照片，添加一张留住这一站'), findsOneWidget);
    expect(fixture.picker.calls, 0);
    expect(find.text('45 分钟'), findsOneWidget);
    expect(find.text('2026-10-05 14:20'), findsOneWidget);
    expect(find.text('2026-10-05 15:05'), findsOneWidget);
  });

  testWidgets('主动取消不报失败也不改变已提交计数', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await _insertMedia(fixture, 'existing', fixture.image.path);
    fixture.picker.next = () async => null;
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await _settle(tester);
    expect(fixture.picker.calls, 1);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(find.byKey(const Key('event-photo-import-error')), findsNothing);
    expect(await fixture.media.listImages('trip-a', 'event-a'), hasLength(1));
  });

  testWidgets('拒绝和选择器错误有自然反馈，重试取消后清除错误且计数不变', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await _insertMedia(fixture, 'existing', fixture.image.path);
    final importService = _FaultImportService(fixture);
    await tester.runAsync(
      () => tester.pumpWidget(_page(fixture, importService: importService)),
    );
    await _settle(tester);
    for (final error in const [
      ImageImportException('没有获得所选照片的访问权限，请重试', code: 'permission_denied'),
      ImageImportException('系统照片选择器暂时不可用，请重试', code: 'picker_failed'),
    ]) {
      importService.error = error;
      await tester.ensureVisible(find.byKey(const Key('event-photo-add')));
      await tester.runAsync(
        () => tester.tap(find.byKey(const Key('event-photo-add'))),
      );
      await _settle(tester);
      expect(find.text(error.message), findsOneWidget);
      // 错误卡增加高度后照片标题可能离开 Sliver 视口，先滚回标题再核对数量
      await tester.drag(
        find.byKey(const Key('place-event-detail-scroll')),
        const Offset(0, 800),
      );
      await _settle(tester);
      expect(find.text('共 1 张'), findsOneWidget);
      importService.error = null;
      await tester.ensureVisible(
        find.byKey(const Key('event-photo-import-retry')),
      );
      await tester.runAsync(
        () => tester.tap(find.byKey(const Key('event-photo-import-retry'))),
      );
      await _settle(tester);
      expect(find.byKey(const Key('event-photo-import-error')), findsNothing);
      expect(await fixture.media.listImages('trip-a', 'event-a'), hasLength(1));
    }
  });

  testWidgets('读取失败不能报零张，重新读取展示真实数据库数量', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await _insertMedia(fixture, 'existing', fixture.image.path);
    final repository = _FailingReadRepository(fixture.database.connection);
    await tester.runAsync(
      () => tester.pumpWidget(_page(fixture, repository: repository)),
    );
    await _settle(tester);
    expect(find.text('数量未读取'), findsOneWidget);
    expect(find.text('照片暂时没有读取成功'), findsOneWidget);
    expect(find.text('共 0 张'), findsNothing);
    expect(find.text('还没有照片，添加一张留住这一站'), findsNothing);
    repository.fail = false;
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-read-retry'))),
    );
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(find.text('数量未读取'), findsNothing);
  });

  testWidgets('正常导入真实图片，重复点击保护和返回重进保持文件及数量', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    final selection = Completer<XFile?>();
    fixture.picker.next = () => selection.future;
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/detail'),
              child: const Text('打开地点'),
            ),
          ),
        ),
        GoRoute(path: '/detail', builder: (context, state) => _detail(fixture)),
      ],
    );
    addTearDown(router.dispose);
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.runAsync(() => tester.tap(find.text('打开地点')));
    await _settle(tester);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await tester.runAsync(() async {
      for (
        var attempt = 0;
        attempt < 100 && fixture.picker.calls == 0;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    expect(fixture.picker.calls, 1);
    expect(find.text('正在选择或保存照片…'), findsOneWidget);
    expect(find.text('共 0 张'), findsOneWidget);
    selection.complete(XFile(fixture.image.path));
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    final saved = (await fixture.media.listImages('trip-a', 'event-a')).single;
    expect(saved.localPath, isNot(fixture.image.path));
    expect(await tester.runAsync(() => File(saved.localPath).exists()), isTrue);
    final displayed = tester.widget<Image>(find.byType(Image));
    expect(displayed.image, isA<ResizeImage>());
    expect((displayed.image as ResizeImage).width, lessThanOrEqualTo(1024));
    expect((displayed.image as ResizeImage).height, lessThanOrEqualTo(1024));
    expect((displayed.image as ResizeImage).policy, ResizeImagePolicy.fit);
    await tester.runAsync(() => tester.tap(find.byTooltip('返回')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('打开地点')));
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(find.byKey(ValueKey('event-photo-${saved.id}')), findsOneWidget);
    expect(fixture.picker.calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入时销毁页面，后台保存回原事件且无未处理异步异常', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    final selection = Completer<XFile?>();
    fixture.picker.next = () => selection.future;
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await tester.runAsync(
      () => tester.pumpWidget(const MaterialApp(home: Text('离开详情'))),
    );
    selection.complete(XFile(fixture.image.path));
    await _settle(tester);
    expect(await fixture.media.listImages('trip-a', 'event-a'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入尚未结束就销毁并重进同一事件，完成后新页面重读计数', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    final selection = Completer<XFile?>();
    fixture.picker.next = () => selection.future;
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.runAsync(
      () => tester.pumpWidget(const MaterialApp(home: Text('离开详情'))),
    );
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    selection.complete(XFile(fixture.image.path));
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(fixture.picker.calls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一页面切事件期间旧导入不能污染新目标，之后可再次导入', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    final selection = Completer<XFile?>();
    fixture.picker.next = () => selection.future;
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await tester.runAsync(
      () => tester.pumpWidget(_page(fixture, eventId: 'event-b')),
    );
    await _settle(tester);
    expect(find.text('另一站'), findsOneWidget);
    expect(find.text('共 0 张'), findsOneWidget);
    selection.complete(XFile(fixture.image.path));
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    expect(await fixture.media.listImages('trip-a', 'event-a'), hasLength(1));
    expect(await fixture.media.listImages('trip-a', 'event-b'), isEmpty);
    fixture.picker.next = () async => XFile(fixture.image.path);
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('event-photo-add'))),
    );
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    expect(await fixture.media.listImages('trip-a', 'event-b'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('延迟旧照片查询不会覆盖同一State的新事件', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await _insertMedia(fixture, 'old-photo', fixture.image.path);
    final repository = _DelayedReadRepository(fixture.database.connection);
    await tester.runAsync(
      () => tester.pumpWidget(_page(fixture, repository: repository)),
    );
    await tester.pump();
    await tester.runAsync(
      () => tester.pumpWidget(
        _page(fixture, repository: repository, eventId: 'event-b'),
      ),
    );
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    repository.release.complete(
      await fixture.media.listImages('trip-a', 'event-a'),
    );
    await _settle(tester);
    expect(find.text('共 0 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('event-photo-old-photo')), findsNothing);
  });

  testWidgets('真实照片、缺失文件和坏图片显示不同状态，数量仍来自数据库', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    final broken = File('${fixture.directory.path}/broken.png');
    await tester.runAsync(() => broken.writeAsString('这是自制损坏图片测试数据'));
    await _insertMedia(fixture, 'real', fixture.image.path, sortOrder: 0);
    await _insertMedia(
      fixture,
      'missing',
      '${fixture.directory.path}/missing.png',
      sortOrder: 1,
    );
    await _insertMedia(fixture, 'broken', broken.path, sortOrder: 2);
    await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
    await _settle(tester);
    expect(find.text('共 3 张'), findsOneWidget);
    expect(find.text('照片文件缺失'), findsOneWidget);
    expect(find.text('照片无法读取'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('还没有照片，添加一张留住这一站'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360宽及1.3字号保留照片最后一行添加入口和长文字可滚动', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await fixture.database.connection.update(
      'place_event',
      {'place_name': '这是用于验证中文长名称换行的地点名称', 'memo': '这是自制的长备忘录测试内容。' * 12},
      where: 'id = ?',
      whereArgs: ['event-a'],
    );
    for (var index = 0; index < 4; index++) {
      await _insertMedia(
        fixture,
        'image-$index',
        fixture.image.path,
        sortOrder: index,
      );
    }
    await tester.runAsync(() => tester.pumpWidget(_page(fixture, scale: 1.3)));
    await _settle(tester);
    expect(find.text('共 4 张'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('event-photo-add')));
    await _settle(tester);
    expect(
      tester.getRect(find.byKey(const Key('event-photo-add'))).right,
      lessThanOrEqualTo(360),
    );
    expect(find.byKey(const ValueKey('event-photo-image-3')), findsOneWidget);
    await tester.drag(
      find.byKey(const Key('place-event-detail-scroll')),
      const Offset(0, -600),
    );
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情保留编辑文字和删除确认，照片不改变原事件编辑删除语义', (tester) async {
    final fixture = await _fixture(tester);
    addTearDown(fixture.dispose);
    await _insertMedia(fixture, 'existing', fixture.image.path);
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/detail'),
              child: const Text('打开地点'),
            ),
          ),
        ),
        GoRoute(path: '/detail', builder: (context, state) => _detail(fixture)),
        GoRoute(
          path: '/journeys/:tripId/events/:eventId/edit',
          builder: (context, state) => PlaceEventFormPage(
            tripRepository: fixture.trips,
            eventRepository: fixture.events,
            tripId: 'trip-a',
            eventId: 'event-a',
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await tester.runAsync(() => tester.tap(find.text('打开地点')));
    await _settle(tester);
    await tester.runAsync(() => tester.tap(find.byTooltip('编辑地点记录')));
    await _settle(tester);
    await tester.enterText(find.byKey(const Key('memo-field')), '编辑后的备忘录');
    await tester.enterText(find.byKey(const Key('review-field')), '编辑后的评价');
    await tester.ensureVisible(find.byKey(const Key('save-place-event')));
    await tester.runAsync(
      () => tester.tap(find.byKey(const Key('save-place-event'))),
    );
    await _settle(tester);
    expect(find.text('共 1 张'), findsOneWidget);
    final edited = await fixture.events.getById('trip-a', 'event-a');
    expect(edited.memo, '编辑后的备忘录');
    expect(edited.review, '编辑后的评价');
    await tester.runAsync(() => tester.tap(find.byTooltip('删除地点记录')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('取消')));
    await tester.pumpAndSettle();
    expect(await fixture.media.listImages('trip-a', 'event-a'), hasLength(1));
    await tester.runAsync(() => tester.tap(find.byTooltip('删除地点记录')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('确认删除')));
    await _settle(tester);
    expect(find.text('打开地点'), findsOneWidget);
    final eventRow = (await fixture.database.connection.query(
      'place_event',
      where: 'id = ?',
      whereArgs: ['event-a'],
    )).single;
    expect(eventRow['deleted_at'], isNotNull);
    expect(
      await tester.runAsync(() => File(fixture.image.path).exists()),
      isTrue,
    );
    expect(
      (await fixture.database.connection.query('media')).single['local_path'],
      fixture.image.path,
    );
    expect(tester.takeException(), isNull);
  });
}

// 所有旅程、事件及 PNG 均为隔离 SQLite 中的自制测试数据
Future<_Fixture> _fixture(
  WidgetTester tester,
) async => (await tester.runAsync(() async {
  final directory = await Directory.systemTemp.createTemp('yixing-e01-widget-');
  final database = await AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
  final startedAt = DateTime.utc(2026, 10, 5, 0).millisecondsSinceEpoch;
  await database.connection.insert('trip', {
    'id': 'trip-a',
    'title': '隔离照片测试旅程',
    'status': 'ENDED',
    'time_zone': 'Asia/Shanghai',
    'started_at': startedAt,
    'ended_at': DateTime.utc(2026, 10, 6).millisecondsSinceEpoch,
    'updated_at': startedAt,
  });
  final events = PlaceEventRepository(
    database.connection,
    clock: () => DateTime.utc(2026, 10, 7),
  );
  for (final id in ['event-a', 'event-b']) {
    await database.connection.insert('place_event', {
      'id': id,
      'trip_id': 'trip-a',
      'place_name': id == 'event-a' ? '隔离测试地点' : '另一站',
      'category': 'FOOD',
      'source': 'MANUAL',
      'confirmation': 'CONFIRMED',
      'arrived_at': DateTime.utc(2026, 10, 5, 6, 20).millisecondsSinceEpoch,
      'departed_at': DateTime.utc(2026, 10, 5, 7, 5).millisecondsSinceEpoch,
      'memo': '自制测试备忘录',
      'review': '自制测试评价',
      'updated_at': startedAt,
    });
  }
  final image = await (() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 48, 32),
      Paint()..color = AppTheme.primary,
    );
    canvas.drawCircle(const Offset(24, 16), 10, Paint()..color = Colors.amber);
    final picture = recorder.endRecording();
    final pixels = await picture.toImage(48, 32);
    final data = await pixels.toByteData(format: ui.ImageByteFormat.png);
    final result = await File(
      '${directory.path}/source.png',
    ).writeAsBytes(data!.buffer.asUint8List());
    pixels.dispose();
    picture.dispose();
    return result;
  })();
  final media = MediaRepository(database.connection);
  final picker = _Picker();
  final store = LocalImageStore(
    directoryProvider: () async => Directory('${directory.path}/images'),
    journalPath: '${directory.path}/pending.json',
  );
  return _Fixture(
    database,
    directory,
    image,
    events,
    media,
    picker,
    store,
    tester,
  );
}))!;

class _Fixture {
  _Fixture(
    this.database,
    this.directory,
    this.image,
    this.events,
    this.media,
    this.picker,
    this.store,
    this.tester,
  );

  final AppDatabase database;
  final Directory directory;
  final File image;
  final PlaceEventRepository events;
  final MediaRepository media;
  final _Picker picker;
  final LocalImageStore store;
  final WidgetTester tester;
  late final trips = TripRepository(database.connection);
  late final importer = ImageImportService(
    repository: media,
    picker: picker,
    store: store,
  );

  Future<void> dispose() async {
    await tester.runAsync(() async {
      // 先销毁真实图片组件并等待文件读取结束，再关闭和移除隔离测试数据
      await tester.pumpWidget(const SizedBox.shrink());
      for (
        var attempt = 0;
        attempt < 150 && tester.binding.imageCache.pendingImageCount > 0;
        attempt++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      tester.binding.imageCache.clear();
      tester.binding.imageCache.clearLiveImages();
      await database.close();
      await directory.delete(recursive: true);
    });
  }
}

class _Picker extends ImagePickerAdapter {
  int calls = 0;
  Future<XFile?> Function() next = () async => null;

  @override
  Future<XFile?> pickImage() {
    calls++;
    return next();
  }

  @override
  Future<XFile?> recoverLostImage() async => null;
}

class _FaultImportService extends ImageImportService {
  _FaultImportService(_Fixture fixture)
    : super(
        repository: fixture.media,
        picker: fixture.picker,
        store: fixture.store,
      );

  ImageImportException? error;

  @override
  Future<ImageMedia?> importImage(String tripId, String eventId) async {
    if (error != null) throw error!;
    return null;
  }
}

class _FailingReadRepository extends MediaRepository {
  _FailingReadRepository(super.database);

  bool fail = true;

  @override
  Future<List<ImageMedia>> listImages(String tripId, String eventId) {
    if (fail) throw StateError('隔离查询故障');
    return super.listImages(tripId, eventId);
  }
}

class _DelayedReadRepository extends MediaRepository {
  _DelayedReadRepository(super.database);

  final release = Completer<List<ImageMedia>>();

  @override
  Future<List<ImageMedia>> listImages(String tripId, String eventId) =>
      eventId == 'event-a' ? release.future : super.listImages(tripId, eventId);
}

Widget _page(
  _Fixture fixture, {
  String eventId = 'event-a',
  MediaRepository? repository,
  ImageImportService? importService,
  double scale = 1,
}) {
  return MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: _detail(
      fixture,
      eventId: eventId,
      repository: repository,
      importService: importService,
    ),
  );
}

PlaceEventDetailPage _detail(
  _Fixture fixture, {
  String eventId = 'event-a',
  MediaRepository? repository,
  ImageImportService? importService,
}) => PlaceEventDetailPage(
  tripRepository: fixture.trips,
  eventRepository: fixture.events,
  tripId: 'trip-a',
  eventId: eventId,
  mediaRepository: repository ?? fixture.media,
  imageImportService: importService ?? fixture.importer,
);

Future<void> _insertMedia(
  _Fixture fixture,
  String id,
  String path, {
  int sortOrder = 0,
}) => fixture.database.connection
    .insert('media', {
      'id': id,
      'trip_id': 'trip-a',
      'event_id': 'event-a',
      'media_type': 'IMAGE',
      'local_path': path,
      'byte_size': 123,
      'content_type': 'image/png',
      'sort_order': sortOrder,
      'updated_at': DateTime.utc(2026, 10, 7).millisecondsSinceEpoch,
    })
    .then((_) {});

// 等待真实文件读取和图片解码，再推进 widget 帧，避免 fakeAsync 掩盖 IO 状态
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var index = 0; index < 100; index++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await tester.pump(const Duration(milliseconds: 16));
      if (index >= 4 && !tester.binding.hasScheduledFrame) break;
    }
  });
  await tester.pumpAndSettle();
}
