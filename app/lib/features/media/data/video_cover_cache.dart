import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';
import '../domain/video_import_exception.dart';
import '../domain/video_media.dart';
import 'video_platform.dart';
import 'media_file_access.dart';

const _cancelled = VideoImportException('封面请求已结束', code: 'request_cancelled');

class VideoCoverRequest {
  VideoCoverRequest(this.future, this._release);
  final Future<String> future;
  final void Function() _release;
  bool active = true;
  void release() {
    if (active) {
      active = false;
      _release();
    }
  }
}

class _CoverWork {
  _CoverWork(this.key, this.media);
  final String key;
  final VideoMedia media;
  final result = Completer<String>();
  int users = 0;
  bool started = false;
}

/// 详情和时间轴共用一条按需封面队列，图片原有解码队列不受影响
class VideoCoverCache {
  VideoCoverCache({required this.platform, required this.directoryProvider});
  factory VideoCoverCache.production({VideoPlatform? platform}) =>
      VideoCoverCache(
        platform: platform ?? NativeVideoPlatform(),
        directoryProvider: () async => Directory(
          paths.join(
            (await getTemporaryDirectory()).path,
            'yixing-video-covers',
          ),
        ),
      );
  final VideoPlatform platform;
  final Future<Directory> Function() directoryProvider;
  final Map<String, _CoverWork> _pending = {};
  final List<_CoverWork> _queue = [];
  bool _running = false;
  static const edge = 384;
  VideoCoverRequest request(VideoMedia media) {
    void Function() releaseFile;
    try {
      releaseFile = MediaFileAccess.use(media.localPath);
    } catch (_) {
      final failed = Future<String>.error(_cancelled);
      unawaited(
        failed.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return VideoCoverRequest(failed, () {});
    }
    final key = '${media.id}/${media.localPath}/${media.byteSize}/v1';
    var work = _pending[key];
    if (work == null) {
      work = _CoverWork(key, media);
      _pending[key] = work;
      _queue.add(work);
      unawaited(
        work.result.future.then<void>(
          (_) {},
          onError: (Object _, StackTrace _) {},
        ),
      );
    }
    work.users++;
    final current = work;
    scheduleMicrotask(_drain);
    return VideoCoverRequest(current.result.future, () {
      releaseFile();
      current.users--;
      if (current.users == 0 && !current.started) {
        _queue.remove(current);
        _pending.remove(current.key);
        current.result.completeError(_cancelled);
      }
    });
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        final work = _queue.removeAt(0);
        work.started = true;
        try {
          work.result.complete(
            await MediaFileAccess.reading(
              work.media.localPath,
              () => _load(work),
            ),
          );
        } catch (error, stack) {
          work.result.completeError(error, stack);
        } finally {
          if (identical(_pending[work.key], work)) _pending.remove(work.key);
        }
      }
    } finally {
      _running = false;
    }
  }

  Future<String> _load(_CoverWork work) async {
    final media = work.media;
    final directory = await directoryProvider();
    await directory.create(recursive: true);
    // ID 编码成安全文件名，源路径作为校验标记而非外来目录
    final name = base64Url.encode(utf8.encode(media.id)).replaceAll('=', '');
    final file = File(
      paths.join(directory.path, '$name-${media.byteSize}-v1.png'),
    );
    final marker = File('${file.path}.source');
    final signature = jsonEncode({
      'path': media.localPath,
      'bytes': media.byteSize,
    });
    try {
      if (await marker.readAsString() == signature &&
          await _valid(await file.readAsBytes())) {
        return file.path;
      }
    } catch (_) {}
    final source = File(media.localPath);
    if (!await source.exists()) {
      throw const VideoImportException(
        '本机视频文件已不在，无法生成封面',
        code: 'file_missing',
      );
    }
    if (await source.length() != media.byteSize) {
      throw const VideoImportException(
        '本机视频文件不完整，封面暂不可用',
        code: 'video_invalid',
      );
    }
    // 缓存 IO 期间需求也可能释放，尚未开始的原生解码不再执行
    if (work.users == 0) throw _cancelled;
    final bytes = await platform.cover(media.localPath, edge);
    if (!await _valid(bytes)) {
      throw const VideoImportException(
        '视频已保存，封面暂未生成，可重试',
        code: 'cover_failed',
      );
    }
    final temp = File('${file.path}.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
      await marker.writeAsString(signature, flush: true);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    return file.path;
  }

  Future<bool> _valid(Uint8List bytes) async {
    if (bytes.length < 20 || bytes.length > 1024 * 1024) return false;
    const end = [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];
    for (var i = 0; i < end.length; i++) {
      if (bytes[bytes.length - 12 + i] != end[i]) return false;
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width > edge ||
          descriptor.height > edge ||
          descriptor.width <= 0 ||
          descriptor.height <= 0) {
        return false;
      }
      codec = await descriptor.instantiateCodec();
      image = (await codec.getNextFrame()).image;
      return true;
    } catch (_) {
      return false;
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
