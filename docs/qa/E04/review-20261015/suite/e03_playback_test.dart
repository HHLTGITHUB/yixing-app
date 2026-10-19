import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:video_player/video_player.dart';
import 'package:yixing_app/features/media/data/video_cover_cache.dart';
import 'package:yixing_app/features/media/data/video_playback_lease.dart';
import 'package:yixing_app/features/media/presentation/video_playback_page.dart';
import 'package:yixing_app/features/media/domain/video_media.dart';
import 'support/e03_fixture.dart';

/// 播放器替身只验证页面生命周期，不作为 Windows 或 Android 真实播放证据
class ProbeController extends VideoPlayerController {
  ProbeController({this.delay, this.videoSize = const Size(640, 360)})
    : super.networkUrl(Uri.parse('https://unit.invalid/never-requested'));
  final Completer<void>? delay;
  final Size videoSize;
  int plays = 0;
  int pauses = 0;
  int releases = 0;
  @override
  Future<void> initialize() async {
    await delay?.future;
    value = VideoPlayerValue(
      duration: const Duration(seconds: 8),
      size: videoSize,
      isInitialized: true,
    );
  }

  @override
  Future<void> play() async {
    plays++;
    value = value.copyWith(isPlaying: true);
  }

  @override
  Future<void> pause() async {
    pauses++;
    value = value.copyWith(isPlaying: false);
  }

  @override
  Future<void> seekTo(Duration position) async {
    value = value.copyWith(position: position);
  }

  @override
  // 替身未分配平台纹理，沿用通知器释放并记录次数
  Future<void> dispose() async {
    releases++;
    await super.dispose();
  }
}

Future<void> settleIo(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump();
  }
}

Future<void> prepare(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    tester.view.reset();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late E03Fixture f;
  setUp(() async => f = await E03Fixture.open());
  tearDown(() async => f.base.dispose());
  for (final direction in [0, 90, 180, 270]) {
    testWidgets('播放 $direction 度素材默认暂停，返回释放且保留源文件', (tester) async {
      await prepare(tester);
      f.platform.metadata = VideoMetadata(
        durationMs: 8000,
        width: 640,
        height: 360,
        rotation: direction,
        codec: 'h264',
      );
      final media = (await tester.runAsync(
        () => f.service().importVideo('trip-a', 'event-0'),
      ))!;
      final controller = ProbeController(
        videoSize: direction == 90 || direction == 270
            ? const Size(360, 640)
            : const Size(640, 360),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: VideoPlaybackPage(
            tripId: 'trip-a',
            eventId: 'event-0',
            mediaId: media.id,
            repository: f.base.media,
            supported: true,
            controllerFactory: (_) => controller,
          ),
        ),
      );
      await settleIo(tester);
      expect(find.text('播放'), findsOneWidget);
      expect(controller.plays, 0);
      await tester.tap(find.byKey(const Key('video-play-pause')));
      await tester.pump();
      expect(controller.plays, 1);
      expect(find.text('暂停'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await settleIo(tester);
      expect(controller.pauses, 1);
      expect(controller.releases, 1);
      expect(
        await f.base.media.findVideoOperation(media.id, 'trip-a', 'event-0'),
        isNotNull,
      );
    });
  }
  testWidgets('进入后台暂停释放，回到前台重新加载并保持暂停和位置', (tester) async {
    await prepare(tester);
    final media = (await tester.runAsync(
      () => f.service().importVideo('trip-a', 'event-0'),
    ))!;
    final controllers = <ProbeController>[];
    await tester.pumpWidget(
      MaterialApp(
        home: VideoPlaybackPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          mediaId: media.id,
          repository: f.base.media,
          supported: true,
          controllerFactory: (_) {
            final c = ProbeController();
            controllers.add(c);
            return c;
          },
        ),
      ),
    );
    await settleIo(tester);
    await tester.tap(find.byKey(const Key('video-play-pause')));
    await tester.pump();
    await controllers.single.seekTo(const Duration(seconds: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settleIo(tester);
    expect(controllers.first.value.isPlaying, isFalse);
    expect(controllers.first.releases, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settleIo(tester);
    expect(controllers, hasLength(2));
    expect(controllers.last.plays, 0);
    expect(controllers.last.value.position, const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });
  testWidgets('路由覆盖停止，返回不自动响声', (tester) async {
    await prepare(tester);
    final media = (await tester.runAsync(
      () => f.service().importVideo('trip-a', 'event-0'),
    ))!;
    final controllers = <ProbeController>[];
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: VideoPlaybackPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          mediaId: media.id,
          repository: f.base.media,
          supported: true,
          controllerFactory: (_) {
            final c = ProbeController();
            controllers.add(c);
            return c;
          },
        ),
      ),
    );
    await settleIo(tester);
    await tester.tap(find.byKey(const Key('video-play-pause')));
    await tester.pump();
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('覆盖页')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await settleIo(tester);
    expect(controllers.first.releases, 1);
    expect(controllers.first.value.isPlaying, isFalse);
    navigator.currentState!.pop();
    await tester.pump(const Duration(milliseconds: 400));
    await settleIo(tester);
    await tester.pumpAndSettle();
    expect(controllers.last.plays, 0);
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
  });
  testWidgets('初始化迟到后不更新已销毁页面并释放一次', (tester) async {
    await prepare(tester);
    final media = (await tester.runAsync(
      () => f.service().importVideo('trip-a', 'event-0'),
    ))!;
    final delayed = Completer<void>();
    final controller = ProbeController(delay: delayed);
    await tester.pumpWidget(
      MaterialApp(
        home: VideoPlaybackPage(
          tripId: 'trip-a',
          eventId: 'event-0',
          mediaId: media.id,
          repository: f.base.media,
          supported: true,
          controllerFactory: (_) => controller,
        ),
      ),
    );
    await settleIo(tester);
    await tester.pumpWidget(const SizedBox());
    delayed.complete();
    await settleIo(tester);
    expect(controller.releases, 1);
    expect(controller.plays, 0);
    expect(tester.takeException(), isNull);
  });
  test('下一播放器在迟到初始化完全释放之后才创建', () async {
    final delayed = Completer<void>();
    final first = ProbeController(delay: delayed);
    final a = VideoPlaybackLease(() => first);
    final initialized = a.initialize();
    await Future<void>.delayed(Duration.zero);
    final released = a.release();
    var creates = 0;
    final second = ProbeController();
    final b = VideoPlaybackLease(() {
      creates++;
      return second;
    });
    final next = b.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(creates, 0);
    delayed.complete();
    expect(await initialized, isNull);
    await released;
    expect(await next, second);
    expect(first.releases, 1);
    expect(creates, 1);
    await b.release();
    expect(second.releases, 1);
  });
  for (final failure in ['missing', 'platform', 'wrong-event', 'initialize']) {
    testWidgets('播放失败 $failure 有自然反馈且不修改媒体记录', (tester) async {
      await prepare(tester);
      final media = (await tester.runAsync(
        () => f.service().importVideo('trip-a', 'event-0'),
      ))!;
      if (failure == 'missing') {
        await tester.runAsync(() => File(media.localPath).delete());
      }
      final controller = failure == 'initialize'
          ? _FailController()
          : ProbeController();
      await tester.pumpWidget(
        MaterialApp(
          home: VideoPlaybackPage(
            tripId: 'trip-a',
            eventId: failure == 'wrong-event' ? 'event-1' : 'event-0',
            mediaId: media.id,
            repository: f.base.media,
            supported: failure != 'platform',
            controllerFactory: (_) => controller,
          ),
        ),
      );
      await settleIo(tester);
      expect(find.text('重新加载'), findsOneWidget);
      expect(
        await f.base.media.findVideoOperation(media.id, 'trip-a', 'event-0'),
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox());
      await settleIo(tester);
    });
  }
  test('封面失败不影响已保存视频且下一请求可重建', () async {
    final media = (await f.service().importVideo('trip-a', 'event-0'))!;
    final cache = VideoCoverCache(
      platform: f.platform,
      directoryProvider: () async => f.base.root,
    );
    f.platform.coverAction = (_, _) async => throw StateError('测试生成失败');
    final bad = cache.request(media);
    await expectLater(bad.future, throwsStateError);
    bad.release();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(Colors.teal, BlendMode.src);
    final picture = recorder.endRecording();
    final bitmap = await picture.toImage(100, 60);
    final data = await bitmap.toByteData(format: ui.ImageByteFormat.png);
    bitmap.dispose();
    picture.dispose();
    f.platform.coverAction = (_, edge) async {
      expect(edge, 384);
      return data!.buffer.asUint8List();
    };
    final good = cache.request(media);
    final path = await good.future;
    good.release();
    expect(await File(path).exists(), isTrue);
    expect(f.platform.covers, 2);
    await File(path).writeAsBytes([1, 2, 3]);
    final rebuilt = cache.request(media);
    await rebuilt.future;
    rebuilt.release();
    expect(f.platform.covers, 3);
    expect(
      await f.base.media.findVideoOperation(media.id, 'trip-a', 'event-0'),
      isNotNull,
    );
  });
  test('离屏释放取消排队，共享需求保留且封面串行', () async {
    final first = (await f.service().importVideo('trip-a', 'event-0'))!;
    final second = (await f.service().importVideo('trip-a', 'event-1'))!;
    final bytes = Completer<ByteData>();
    final started = Completer<void>();
    final cache = VideoCoverCache(
      platform: f.platform,
      directoryProvider: () async => f.base.root,
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(100, 60);
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    picture.dispose();
    f.platform.coverAction = (_, _) async {
      if (!started.isCompleted) started.complete();
      return (await bytes.future).buffer.asUint8List();
    };
    final a = cache.request(first);
    final shared = cache.request(first);
    await started.future;
    final queued = cache.request(second);
    final error = expectLater(queued.future, throwsA(isA<Exception>()));
    queued.release();
    a.release();
    expect(f.platform.covers, 1);
    bytes.complete(data);
    expect(await shared.future, isNotEmpty);
    shared.release();
    await error;
    expect(f.platform.covers, 1);
  });
}

class _FailController extends ProbeController {
  @override
  Future<void> initialize() async => throw StateError('测试初始化失败');
}
