import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:path/path.dart' as paths;
import 'package:path_provider/path_provider.dart';

import 'media_file_access.dart';
import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';

final class CachedThumbnail {
  const CachedThumbnail(this.path, {required this.originalMissing});
  final String path;
  final bool originalMissing;
}

/// 组件持有显示需求，释放不会撤销其他组件或明确的后台读取
final class ThumbnailRequest {
  ThumbnailRequest._(this._future, this._reusedWork);
  Future<CachedThumbnail> _future;
  Future<CachedThumbnail> get future => _future;
  final bool _reusedWork;
  bool _revalidationStarted = false;
  bool _active = true;
  bool get active => _active;
  final Set<void Function()> _cancellations = {};
  void release() {
    if (!_active) return;
    _active = false;
    for (final cancel in [..._cancellations]) {
      cancel();
    }
    _cancellations.clear();
  }
}

/// 预览的排队任务可取消，已开始的迟到像素由句柄释放
final class PreviewRequest {
  PreviewRequest._(Future<ui.Image> output) {
    future = output.then((image) {
      if (!_active) {
        image.dispose();
        throw _cancelledRequest;
      }
      return image;
    });
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }
  late final Future<ui.Image> future;
  bool _active = true;
  void Function()? _cancel;
  void release() {
    if (!_active) return;
    _active = false;
    _cancel?.call();
  }
}

const _cancelledRequest = ImageImportException(
  '照片请求已结束',
  code: 'request_cancelled',
);

final class _ThumbnailWork {
  _ThumbnailWork(this.future);
  final Future<CachedThumbnail> future;
  int directUses = 0;
  int viewers = 0;
  bool get needed => directUses > 0 || viewers > 0;
}

final class _DecodeTask {
  _DecodeTask({
    required this.run,
    required this.cancel,
    required this.priority,
  });
  final Future<void> Function() run;
  final void Function() cancel;
  int priority;
  bool started = false;
}

/// 派生缓存不写媒体表，生成和预览共用两个有界解码槽
class ThumbnailCache {
  ThumbnailCache({required this._directoryProvider});

  factory ThumbnailCache.production() => ThumbnailCache(
    directoryProvider: () async => Directory(
      paths.join(
        (await getTemporaryDirectory()).path,
        'yixing-media-thumbnails',
      ),
    ),
  );

  /// 旧页面构造及隔离测试的本机缓存，不要求额外平台通道初始化
  factory ThumbnailCache.local() => ThumbnailCache(
    directoryProvider: () async => Directory(
      paths.join(Directory.systemTemp.path, 'yixing-media-thumbnails'),
    ),
  );

  static const specification = 'v1-fit384-png';
  static const thumbnailEdge = 384;
  static const previewEdge = 1920;
  final Future<Directory> Function() _directoryProvider;
  final Map<String, _ThumbnailWork> _pending = {};
  // 预览、当前显示请求、明确后台读取依次调度，同级保持 FIFO
  final List<Queue<_DecodeTask>> _queues = List.generate(3, (_) => Queue());
  final Map<Future<Object?>, _DecodeTask> _tasks = {};
  int _active = 0;

  // 去重只保存运行中请求，不把失败结果永久缓存或自动循环重试
  Future<CachedThumbnail> get(ImageMedia media) {
    final key = '${media.id}/${media.localPath}/$specification';
    var work = _pending[key];
    if (work == null) {
      late _ThumbnailWork created;
      final future = _schedule(
        () => MediaFileAccess.reading(
          media.localPath,
          () => _get(media, () => created.needed),
        ),
        priority: 2,
      );
      created = _ThumbnailWork(future);
      work = created;
      _pending[key] = created;
      void finished() {
        if (identical(_pending[key], created)) _pending.remove(key);
      }

      unawaited(
        future.then<void>(
          (_) => finished(),
          onError: (Object _, StackTrace _) => finished(),
        ),
      );
    }
    work.directUses++;
    return work.future;
  }

  /// 通过既有 get 保留注入约定，登记发生在同步排队阶段，不跨 await
  ThumbnailRequest requestThumbnail(ImageMedia media) =>
      _requestThumbnail(media);

  /// 普通请求和明确重校验共用需求登记，避免后续校验变成不可释放的后台读取
  ThumbnailRequest _requestThumbnail(ImageMedia media) {
    final key = '${media.id}/${media.localPath}/$specification';
    final previous = _pending[key];
    final future = get(media);
    final work = _pending[key];
    void Function() releaseFile;
    try {
      releaseFile = MediaFileAccess.use(media.localPath);
    } catch (_) {
      final failed = Future<CachedThumbnail>.error(_cancelledRequest);
      unawaited(
        failed.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
      );
      return ThumbnailRequest._(failed, false);
    }
    final request = ThumbnailRequest._(
      future,
      work == null ||
          !identical(work.future, future) ||
          identical(previous, work),
    );
    request._cancellations.add(releaseFile);
    if (work != null && identical(work.future, future)) {
      work.directUses--;
      work.viewers++;
      _promote(future, 1);
      request._cancellations.add(() {
        work.viewers--;
        if (!work.needed) {
          if (_cancelQueued(future) && identical(_pending[key], work)) {
            _pending.remove(key);
          }
        }
      });
    }
    return request;
  }

  /// E04 的新查询投影明确要求刷新，普通照片请求不改变既有复用语义
  /// 在需求交给显示管线前调用，同一句柄只接入一次后续校验
  void revalidateThumbnail(ThumbnailRequest request, ImageMedia media) {
    if (!request.active ||
        !request._reusedWork ||
        request._revalidationStarted) {
      return;
    }
    request._revalidationStarted = true;
    request._future = _revalidateAfter(request.future, request, media);
    // 覆盖或销毁后仍可能完成串行等待，取消结果不报未处理异步错误
    unawaited(
      request.future.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
  }

  /// 旧任务结束后才重新读取文件，既不沿用旧状态，也不并发写同一派生路径
  Future<CachedThumbnail> _revalidateAfter(
    Future<CachedThumbnail> previous,
    ThumbnailRequest request,
    ImageMedia media,
  ) async {
    try {
      await previous;
    } catch (_) {
      // 旧失败同样不能代表刷新后的文件，当前需求仍有效时只重校验一次
    }
    if (!request.active) throw _cancelledRequest;
    final key = '${media.id}/${media.localPath}/$specification';
    if (identical(_pending[key]?.future, previous)) _pending.remove(key);
    final refreshed = _requestThumbnail(media);
    request._cancellations.add(refreshed.release);
    final result = await refreshed.future;
    if (!request.active) throw _cancelledRequest;
    return result;
  }

  /// 预览只返回当前照片的有界像素，由页面在切换及销毁时释放
  Future<ui.Image> loadPreview(ImageMedia media) => _schedule(
    () => MediaFileAccess.reading(
      media.localPath,
      () => decodeFile(media.localPath, previewEdge),
    ),
    priority: 0,
  );

  PreviewRequest requestPreview(ImageMedia media) {
    void Function() releaseFile;
    try {
      releaseFile = MediaFileAccess.use(media.localPath);
    } catch (_) {
      return PreviewRequest._(Future.error(_cancelledRequest));
    }
    final output = loadPreview(media);
    final request = PreviewRequest._(output);
    request._cancel = () {
      releaseFile();
      _cancelQueued(output);
    };
    return request;
  }

  /// 显示解码同样绑定组件需求，销毁后的排队任务不再占用下一槽
  Future<ui.Image> loadRequestedImage(
    ThumbnailRequest request,
    String path,
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) {
    if (!request.active) return Future.error(_cancelledRequest);
    final output = loadCachedImage(path, decode);
    void cancel() => _cancelQueued(output);
    request._cancellations.add(cancel);
    return output.then(
      (image) {
        request._cancellations.remove(cancel);
        if (!request.active) {
          image.dispose();
          throw _cancelledRequest;
        }
        return image;
      },
      onError: (Object error, StackTrace stack) {
        request._cancellations.remove(cancel);
        Error.throwWithStackTrace(error, stack);
      },
    );
  }

  /// Flutter 图片管线的派生文件解码也占用同一队列，包含首帧读取
  Future<ui.Image> loadCachedImage(
    String path,
    Future<ui.Codec> Function(ui.ImmutableBuffer) decode,
  ) => _schedule(
    () => MediaFileAccess.reading(path, () async {
      final file = File(path);
      if (await file.length() > 1024 * 1024) {
        throw const ImageImportException('缩略图无法读取，请重试', code: 'cache_failed');
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(
        await file.readAsBytes(),
      );
      final codec = await decode(buffer);
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }),
    priority: 1,
  );

  Future<T> _schedule<T>(Future<T> Function() task, {required int priority}) {
    final completer = Completer<T>();
    final future = completer.future;
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
    late _DecodeTask queued;
    queued = _DecodeTask(
      priority: priority,
      run: () async {
        try {
          completer.complete(await task());
        } catch (error, stack) {
          completer.completeError(error, stack);
        } finally {
          _tasks.remove(future);
        }
      },
      cancel: () {
        _queues[queued.priority].remove(queued);
        _tasks.remove(future);
        completer.completeError(_cancelledRequest);
      },
    );
    _tasks[future] = queued;
    _queues[priority].add(queued);
    _drain();
    return future;
  }

  bool _cancelQueued(Future<Object?> future) {
    final task = _tasks[future];
    if (task == null || task.started) return false;
    task.cancel();
    return true;
  }

  void _promote(Future<Object?> future, int priority) {
    final task = _tasks[future];
    if (task == null || task.started || task.priority <= priority) return;
    _queues[task.priority].remove(task);
    task.priority = priority;
    _queues[priority].add(task);
  }

  void _drain() {
    while (_active < 2 && _queues.any((queue) => queue.isNotEmpty)) {
      _active++;
      final task = _queues
          .firstWhere((queue) => queue.isNotEmpty)
          .removeFirst();
      task.started = true;
      unawaited(
        task.run().whenComplete(() {
          _active--;
          _drain();
        }),
      );
    }
  }

  Future<CachedThumbnail> _get(ImageMedia media, bool Function() needed) async {
    final directory = Directory(
      paths.join((await _directoryProvider()).path, specification),
    );
    // 编码稳定 ID 防止测试 ID 或外来数据被解释成路径
    final name = base64Url.encode(utf8.encode(media.id)).replaceAll('=', '');
    final file = File(paths.join(directory.path, '$name.png'));
    final marker = File('${file.path}.json');
    if (!needed()) throw _cancelledRequest;
    final source = await File(media.localPath).stat();
    final missing = source.type != FileSystemEntityType.file;
    final fingerprint = {
      'specification': specification,
      'path': media.localPath,
      'size': source.size,
      'modified': source.modified.millisecondsSinceEpoch,
    };
    if (await file.exists() && await marker.exists()) {
      try {
        final saved =
            jsonDecode(await marker.readAsString()) as Map<String, dynamic>;
        if (saved['specification'] == specification &&
            saved['path'] == media.localPath &&
            await _hasPngEnd(file) &&
            (missing ||
                (saved['size'] == source.size &&
                    saved['modified'] == fingerprint['modified']))) {
          final image = await decodeFile(file.path, thumbnailEdge);
          image.dispose();
          return CachedThumbnail(file.path, originalMissing: missing);
        }
      } catch (_) {
        /* 损坏或半成品只重建一次，失败交给显式重试 */
      }
    }
    if (!needed()) throw _cancelledRequest;
    if (missing) {
      throw const ImageImportException('照片文件缺失', code: 'original_missing');
    }
    final image = await decodeFile(media.localPath, thumbnailEdge);
    try {
      if (!needed()) throw _cancelledRequest;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('缩略图编码失败');
      await directory.create(recursive: true);
      final partial = File('${file.path}.part');
      final partialMarker = File('${marker.path}.part');
      try {
        // 标记最后发布，中断后的半文件或无标记文件不能被认作有效缓存
        if (await marker.exists()) await marker.delete();
        await partial.writeAsBytes(png.buffer.asUint8List(), flush: true);
        await partial.rename(file.path);
        await partialMarker.writeAsString(jsonEncode(fingerprint), flush: true);
        await partialMarker.rename(marker.path);
      } finally {
        for (final temporary in [partial, partialMarker]) {
          try {
            if (await temporary.exists()) await temporary.delete();
          } catch (_) {}
        }
      }
      return CachedThumbnail(file.path, originalMissing: false);
    } on FileSystemException {
      throw const ImageImportException('缩略图暂未生成，点此重试', code: 'cache_failed');
    } finally {
      image.dispose();
    }
  }

  // 自身生成 PNG 的末尾必须为完整 IEND，避免容错解码掩盖截断
  Future<bool> _hasPngEnd(File file) async {
    const end = [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130];
    final input = await file.open();
    try {
      final length = await input.length();
      if (length < end.length || length > 1024 * 1024) return false;
      await input.setPosition(length - end.length);
      final tail = await input.read(end.length);
      return tail.length == end.length &&
          List.generate(
            end.length,
            (i) => tail[i] == end[i],
          ).every((value) => value);
    } finally {
      await input.close();
    }
  }

  /// 原生 descriptor 先读尺寸，最长边有界解码并及时释放临时资源
  /// 缩略图与预览调用同一方法，防止长窄图片绕过单边限制
  Future<ui.Image> decodeFile(String path, int edge) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const ImageImportException('照片文件缺失', code: 'original_missing');
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      if (await file.length() > 20 * 1024 * 1024) throw StateError('图片超限');
      // 有界原始字节输入也支持 Windows 无窗口引擎，尺寸检查先于像素解码
      buffer = await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width > 8192 ||
          descriptor.height > 8192 ||
          descriptor.width * descriptor.height > 24000000) {
        throw StateError('图片尺寸超限');
      }
      final ratio = math.min(
        1.0,
        edge / math.max(descriptor.width, descriptor.height),
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * ratio).round()),
        targetHeight: math.max(1, (descriptor.height * ratio).round()),
      );
      return (await codec.getNextFrame()).image;
    } catch (_) {
      throw const ImageImportException('照片无法读取', code: 'decode_failed');
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}
