import 'package:flutter_test/flutter_test.dart';
import 'package:yixing_app/features/media/data/video_playback_lease.dart';
import 'e03_playback_test.dart' show ProbeController;

// 单独 isolate 覆盖官方控制器在释放中抛错后，后续 dispose 可能直接返回的边界
void main() {
  test('初始化失败且释放未确认时，重复 release 不能清除未知平台占用', () async {
    final controller = _InitReleaseFailure();
    final first = VideoPlaybackLease(() => controller);
    await expectLater(
      first.initialize(),
      throwsA(isA<VideoPlaybackException>()),
    );
    await first.release();
    var creates = 0;
    final second = VideoPlaybackLease(() {
      creates++;
      return ProbeController();
    });
    await expectLater(
      second.initialize(),
      throwsA(isA<VideoPlaybackException>()),
    );
    expect(controller.releases, 1);
    expect(creates, 0);
  });
}

class _InitReleaseFailure extends ProbeController {
  @override
  Future<void> initialize() async => throw StateError('隔离测试：初始化失败');
  @override
  // 模拟第一次平台释放抛错，第二次控制器内部已标记 disposed 并直接返回
  // ignore: must_call_super
  Future<void> dispose() async {
    releases++;
    if (releases == 1) throw StateError('隔离测试：释放未确认');
  }
}
