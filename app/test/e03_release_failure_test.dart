import 'package:flutter_test/flutter_test.dart';
import 'package:yixing_app/features/media/data/video_playback_lease.dart';
import 'e03_playback_test.dart' show ProbeController;

// 独立测试 isolate 验证释放失败后的占用保护，不为测试提供生产重置入口
void main() {
  test('平台释放失败后阻止创建下一实例，不能默认为释放成功', () async {
    final first = _FailReleaseController();
    final original = VideoPlaybackLease(() => first);
    await original.initialize();
    await first.play();
    await original.release();
    var creates = 0;
    final next = VideoPlaybackLease(() {
      creates++;
      return ProbeController();
    });
    await expectLater(
      next.initialize(),
      throwsA(
        isA<VideoPlaybackException>().having(
          (e) => e.message,
          '反馈',
          contains('重新启动应用'),
        ),
      ),
    );
    expect(creates, 0);
    expect(first.pauses, 1);
  });
}

class _FailReleaseController extends ProbeController {
  @override
  // 故意模拟平台未能确认释放，不调用父级以免把失败伪造为成功
  // ignore: must_call_super
  Future<void> dispose() async => throw StateError('隔离测试：平台释放失败');
}
