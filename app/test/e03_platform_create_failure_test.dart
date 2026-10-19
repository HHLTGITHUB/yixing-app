import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:video_player_android/video_player_android.dart';
import 'package:yixing_app/features/media/presentation/video_playback_page.dart';

import 'e03_playback_test.dart' show settleIo;
import 'support/e03_fixture.dart';

// 真实控制器和 Android 平台适配，只在原生创建边界注入错误；不代表设备播放
void main() {
  setUpAll(sqfliteFfiInit);
  testWidgets('真实控制器创建失败，四秒内反馈且重试和换媒体不创建第二实例', (tester) async {
    final fixture = (await tester.runAsync(E03Fixture.open))!;
    final first = (await tester.runAsync(
      () => fixture.service().importVideo('trip-a', 'event-0'),
    ))!;
    final second = (await tester.runAsync(
      () => fixture.service().importVideo('trip-a', 'event-1'),
    ))!;
    const prefix =
        'dev.flutter.pigeon.video_player_android.AndroidVideoPlayerApi.';
    const codec = StandardMessageCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var creates = 0;
    var platformDisposes = 0;
    for (final method in ['initialize', 'setMixWithOthers']) {
      messenger.setMockMessageHandler(
        '$prefix$method',
        (_) async => codec.encodeMessage([null]),
      );
    }
    messenger.setMockMessageHandler('${prefix}createForTextureView', (_) async {
      creates++;
      return codec.encodeMessage(['create_failed', '隔离测试：原生创建直接失败', null]);
    });
    messenger.setMockMessageHandler('${prefix}dispose', (_) async {
      platformDisposes++;
      return codec.encodeMessage([null]);
    });
    AndroidVideoPlayer.registerWith();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settleIo(tester);
      for (final method in [
        'initialize',
        'setMixWithOthers',
        'createForTextureView',
        'dispose',
      ]) {
        messenger.setMockMessageHandler('$prefix$method', null);
      }
      await tester.runAsync(fixture.base.dispose);
      tester.view.reset();
    });
    Widget page(String id, String event) => MaterialApp(
      home: VideoPlaybackPage(
        key: ValueKey(id),
        tripId: 'trip-a',
        eventId: event,
        mediaId: id,
        repository: fixture.base.media,
        supported: true,
      ),
    );
    await tester.pumpWidget(page(first.id, first.eventId));
    await settleIo(tester);
    expect(creates, 1);
    await tester.pump(const Duration(seconds: 4));
    await settleIo(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('重新启动应用'), findsOneWidget);
    await tester.tap(find.text('重新加载'));
    await settleIo(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('重新启动应用'), findsOneWidget);
    await tester.pumpWidget(page(second.id, second.eventId));
    await settleIo(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('重新启动应用'), findsOneWidget);
    expect(creates, 1);
    expect(platformDisposes, 0);
  });
}
