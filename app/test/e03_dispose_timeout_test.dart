import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:yixing_app/features/media/data/video_playback_lease.dart';

import 'e03_playback_test.dart' show ProbeController;

// 未确认释放会保留全局占用，本文件独立 isolate，不引入生产重置 API
void main() {
  testWidgets('释放 Future 不返回时队列有限结束，迟到完成也不放行新实例', (tester) async {
    final pending = Completer<void>();
    final controller = _PendingDispose(pending);
    final first = VideoPlaybackLease(() => controller);
    await first.initialize();
    await controller.play();
    var releaseFinished = false;
    final released = first.release().then((_) => releaseFinished = true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await released;
    expect(releaseFinished, isTrue);
    expect(controller.pauses, 1);
    expect(controller.releases, 1);
    var creates = 0;
    VideoPlaybackLease next() => VideoPlaybackLease(() {
      creates++;
      return ProbeController();
    });
    await expectLater(
      next().initialize(),
      throwsA(isA<VideoPlaybackException>()),
    );
    pending.complete();
    await tester.pump();
    await first.release();
    await expectLater(
      next().initialize(),
      throwsA(isA<VideoPlaybackException>()),
    );
    expect(creates, 0);
    expect(controller.releases, 1);
  });
}

class _PendingDispose extends ProbeController {
  _PendingDispose(this.pending);
  final Completer<void> pending;
  @override
  // 故意替换释放边界，保留真实的挂起 Future 供超时与迟到结算测试
  // ignore: must_call_super
  Future<void> dispose() {
    releases++;
    return pending.future;
  }
}
