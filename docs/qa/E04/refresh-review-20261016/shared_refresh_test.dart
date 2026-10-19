// 主 Agent 独立探针：真实文件/解码，只控制交付时刻及指定的解码失败
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:yixing_app/features/media/data/thumbnail_cache.dart';
import 'package:yixing_app/features/media/domain/image_media.dart';
import 'package:yixing_app/features/media/domain/image_import_exception.dart';
import '../../../../app/test/support/e02_fixture.dart';

final cancelled = isA<ImageImportException>().having(
  (e) => e.code,
  'code',
  'request_cancelled',
);
final failed = isA<ImageImportException>().having(
  (e) => e.code,
  'code',
  'review_decode_failure',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  test('两个仍有效的刷新共享后续校验，取消其中一个不影响另一个与旧普通需求', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('two-refresh-viewers');
    await f.cache.get(photo);
    final cache = ReviewCache(f.root);
    addTearDown(() => finish(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered[0].future.timeout(const Duration(seconds: 10));
    await File(photo.localPath).delete();
    final first = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(first, photo);
    final second = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(second, photo);
    cache.gates[0].complete();
    await cache.entered[1].future.timeout(const Duration(seconds: 10));
    expect(cache.reads, 2);
    final cancellation = expectLater(first.future, throwsA(cancelled));
    first.release();
    cache.gates[1].complete();
    expect((await old.future).originalMissing, false);
    expect((await second.future).originalMissing, true);
    await cancellation;
    expect(old.active, true);
    expect(second.active, true);
    expect(cache.reads, 2);
    expect(cache.maxActive, 1);
    print(
      '两个刷新观察者：reads=${cache.reads} maxConcurrent=${cache.maxActive} 一个取消/另一个缺失=true/旧普通结果=false',
    );
  });

  test('二次校验进行中再刷新，第三代重新读取恢复状态而不复用第二代缺失', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('three-generations');
    await f.cache.get(photo);
    final cache = ReviewCache(f.root);
    addTearDown(() => finish(f, cache));
    final old = cache.requestThumbnail(photo);
    await cache.entered[0].future.timeout(const Duration(seconds: 10));
    await File(photo.localPath).delete();
    final middle = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(middle, photo);
    cache.gates[0].complete();
    await cache.entered[1].future.timeout(const Duration(seconds: 10));
    await f.source.copy(photo.localPath);
    final latest = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(latest, photo);
    final cancellation = expectLater(middle.future, throwsA(cancelled));
    middle.release();
    cache.gates[1].complete();
    expect((await latest.future).originalMissing, false);
    await cancellation;
    await old.future;
    expect(cache.reads, 3);
    expect(cache.maxActive, 1);
    expect(cache.images.every((image) => image.debugDisposed), true);
    print(
      '跨三代：reads=${cache.reads} maxConcurrent=${cache.maxActive} 最终恢复=true 临时像素全部释放=true',
    );
  });

  test('旧任务和新校验都失败只结束一次，显式重试才能发起第三次读取', () async {
    final f = await E02Fixture.open();
    final photo = await f.add('two-failures');
    final cache = ReviewCache(f.root, failReads: {1, 2});
    addTearDown(() => finish(f, cache));
    final old = cache.requestThumbnail(photo);
    final oldError = expectLater(old.future, throwsA(failed));
    await cache.entered[0].future.timeout(const Duration(seconds: 10));
    final fresh = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(fresh, photo);
    final freshError = expectLater(fresh.future, throwsA(failed));
    cache.revalidateThumbnail(fresh, photo);
    cache.gates[0].complete();
    await cache.entered[1].future.timeout(const Duration(seconds: 10));
    cache.gates[1].complete();
    await oldError;
    await freshError;
    expect(cache.reads, 2);
    expect(cache.getCalls, 3);
    final retry = cache.requestThumbnail(photo);
    cache.revalidateThumbnail(retry, photo);
    final result = await retry.future;
    expect(result.originalMissing, false);
    expect(await File(result.path).exists(), true);
    expect(cache.reads, 3);
    expect(cache.maxActive, 1);
    expect(cache.images.every((image) => image.debugDisposed), true);
    print('双失败：自动读取停止于2次；显式重试第3次成功；无并发同素材解码');
  });
}

class ReviewCache extends ThumbnailCache {
  ReviewCache(Directory root, {this.failReads = const {}})
    : super(
        directoryProvider: () async => Directory('${root.path}/thumbnails'),
      );
  final Set<int> failReads;
  final gates = List.generate(2, (_) => Completer<void>());
  final entered = List.generate(2, (_) => Completer<void>());
  final requests = <ThumbnailRequest>[];
  final images = <ui.Image>[];
  int reads = 0, active = 0, maxActive = 0, getCalls = 0;
  @override
  Future<CachedThumbnail> get(ImageMedia media) {
    getCalls++;
    return super.get(media);
  }

  @override
  ThumbnailRequest requestThumbnail(ImageMedia media) {
    final r = super.requestThumbnail(media);
    requests.add(r);
    return r;
  }

  @override
  Future<ui.Image> decodeFile(String path, int edge) async {
    active++;
    if (active > maxActive) maxActive = active;
    final index = ++reads;
    try {
      final image = await super.decodeFile(path, edge);
      images.add(image);
      if (index <= 2) {
        entered[index - 1].complete();
        await gates[index - 1].future;
      }
      if (failReads.contains(index)) {
        image.dispose();
        throw const ImageImportException(
          '独立测试解码失败',
          code: 'review_decode_failure',
        );
      }
      return image;
    } finally {
      active--;
    }
  }
}

Future<void> finish(E02Fixture f, ReviewCache cache) async {
  for (final r in cache.requests) {
    r.release();
  }
  for (final gate in cache.gates) {
    if (!gate.isCompleted) gate.complete();
  }
  await Future.wait(
    cache.requests.map(
      (r) => r.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    ),
  );
  await f.dispose();
}
