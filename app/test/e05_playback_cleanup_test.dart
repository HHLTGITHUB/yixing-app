import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/journeys/data/trip_repository.dart';
import 'package:yixing_app/features/media/data/video_playback_lease.dart';

import 'e03_playback_test.dart' show ProbeController;
import 'e05_cleanup_test.dart' show CleanupFixture, first;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  test('播放使用中的视频保留，平台确认释放后显式清理', () async {
    final f = CleanupFixture();
    await f.open();
    addTearDown(f.close);
    final file = await f.add(first, video: true);
    final lease = VideoPlaybackLease(
      () => ProbeController(),
      localPath: file.path,
    );
    await lease.initialize();
    final cleanup = f.service();
    await TripRepository(f.db.connection, cleanup: cleanup).deleteEnded('a');
    expect(await file.exists(), isTrue);
    await lease.release();
    await cleanup.run();
    expect(await file.exists(), isFalse);
  });

  test('播放器释放失败不能解锁文件，重试仍保留未知占用', () async {
    final f = CleanupFixture();
    await f.open();
    addTearDown(f.close);
    final file = await f.add(first, video: true);
    final lease = VideoPlaybackLease(
      () => _FailedRelease(),
      localPath: file.path,
    );
    await lease.initialize();
    await lease.release();
    final cleanup = f.service();
    await TripRepository(f.db.connection, cleanup: cleanup).deleteEnded('a');
    expect(await file.exists(), isTrue);
    expect((await cleanup.run()).pending, 1);
  });
}

class _FailedRelease extends ProbeController {
  @override
  // 注入未确认释放，不调用父级伪造成功
  // ignore: must_call_super
  Future<void> dispose() async => throw StateError('E05 隔离释放故障');
}
