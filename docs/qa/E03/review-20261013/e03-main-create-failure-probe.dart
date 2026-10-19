import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:yixing_app/features/media/presentation/video_playback_page.dart';

import 'support/e03_fixture.dart';
import 'e03_playback_test.dart' show settleIo;

// 使用锁定 package 的真实 VideoPlayerController，只替换平台创建接口
// 故障会保留生产静态所有权，因此本文件使用独立测试 isolate
void main() {
  setUpAll(sqfliteFfiInit);
  testWidgets('平台创建直接抛错后，当前及下一播放页均应给出明确反馈', (tester) async {
    final fixture = (await tester.runAsync(E03Fixture.open))!;
    final media = (await tester.runAsync(
      () => fixture.service().importVideo('trip-a', 'event-0'),
    ))!;
    final platform = _CreateFailurePlatform();
    final previousPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = platform;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await settleIo(tester);
      VideoPlayerPlatform.instance = previousPlatform;
      await tester.runAsync(fixture.base.dispose);
      tester.view.reset();
    });
    Widget page(String key) => MaterialApp(
      home: VideoPlaybackPage(
        key: ValueKey(key),
        tripId: 'trip-a',
        eventId: 'event-0',
        mediaId: media.id,
        repository: fixture.base.media,
        supported: true,
      ),
    );
    await tester.pumpWidget(page('first'));
    await settleIo(tester);
    expect(platform.creates, 1);
    await tester.pump(const Duration(seconds: 25));
    final firstErrors = find.text('重新加载').evaluate().length;
    final firstSpinners = find
        .byType(CircularProgressIndicator)
        .evaluate()
        .length;
    await tester.pumpWidget(const SizedBox());
    await settleIo(tester);
    await tester.pumpWidget(page('second'));
    await settleIo(tester);
    await tester.pump(const Duration(seconds: 25));
    final secondErrors = find.text('重新加载').evaluate().length;
    final secondSpinners = find
        .byType(CircularProgressIndicator)
        .evaluate()
        .length;
    print(
      'create-failure: firstErrors=$firstErrors, firstSpinners=$firstSpinners, secondErrors=$secondErrors, secondSpinners=$secondSpinners, creates=${platform.creates}, platformDisposes=${platform.disposes}',
    );
    expect(firstErrors, 1, reason: '创建已明确失败，超过初始化上限后仍应有可见反馈');
    expect(secondErrors, 1, reason: '释放无法确认时后续页面应提示重启，不能永久等待');
  });
}

class _CreateFailurePlatform extends VideoPlayerPlatform {
  int creates = 0;
  int disposes = 0;
  @override
  Future<void> init() async {}
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    creates++;
    throw PlatformException(code: 'create_failed', message: '独立探针：平台创建播放器直接失败');
  }

  @override
  Future<void> dispose(int playerId) async {
    disposes++;
  }
}
