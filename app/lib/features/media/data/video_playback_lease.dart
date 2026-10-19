import 'dart:async';
import 'media_file_access.dart';
import 'package:video_player/video_player.dart';

class VideoPlaybackException implements Exception {
  const VideoPlaybackException(this.message);
  final String message;
}

/// 播放页共用串行所有权，先释放上一实例才允许创建下一实例
class VideoPlaybackLease {
  VideoPlaybackLease(this._create, {this.localPath});
  final String? localPath;
  void Function()? _releaseFile;
  final VideoPlayerController Function() _create;
  static Future<void>? _tail;
  static VideoPlaybackLease? _current;
  // 创建失败时上游 dispose 可能永远等待，释放预算独立于初始化预算
  static const _releaseTimeout = Duration(seconds: 3);
  VideoPlayerController? controller;
  bool active = true;
  bool _releaseFailed = false;

  /// 队列清空后释放 Future 引用，下一次播放从当前执行上下文开始
  static Future<void> _enqueue(Future<void> Function() action) {
    final scheduled = (_tail ?? Future<void>.value()).then((_) => action());
    final settled = scheduled.catchError((Object _) {});
    _tail = settled;
    unawaited(
      settled.then<void>((_) {
        if (identical(_tail, settled)) _tail = null;
      }),
    );
    return scheduled;
  }

  Future<VideoPlayerController?> initialize() {
    final result = Completer<VideoPlayerController?>();
    unawaited(
      _enqueue(() async {
        if (!active) {
          result.complete(null);
          return;
        }
        if (_current case final previous?) {
          if (previous._releaseFailed) {
            throw const VideoPlaybackException('播放器资源暂时无法释放，请重新启动应用后再试');
          }
          previous.active = false;
          await previous._disposeOwned();
        }
        if (!active) {
          result.complete(null);
          return;
        }
        if (localPath case final path?) {
          _releaseFile = MediaFileAccess.use(path);
        }
        _current = this;
        final created = controller = _create();
        try {
          await created.initialize().timeout(const Duration(seconds: 20));
          if (!active) {
            await _disposeOwned();
            result.complete(null);
          } else {
            result.complete(created);
          }
        } catch (error, stack) {
          await _disposeOwned();
          result.completeError(error, stack);
        }
      }).catchError((Object error, StackTrace stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      }),
    );
    return result.future;
  }

  Future<void> release() {
    if (!active) return _tail ?? Future<void>.value();
    active = false;
    final value = controller;
    if (value != null && value.value.isInitialized) {
      unawaited(value.pause().catchError((Object _) {}));
    }
    return _enqueue(_disposeOwned).catchError((Object _) {});
  }

  Future<void> _disposeOwned() async {
    if (_releaseFailed) {
      throw const VideoPlaybackException('播放器资源暂时无法释放，请重新启动应用后再试');
    }
    final owned = controller;
    if (owned != null) {
      try {
        await owned.dispose().timeout(_releaseTimeout);
      } catch (_) {
        // 平台未确认释放时保留占用，不能把异常当成成功再创建另一个播放器
        _releaseFailed = true;
        throw const VideoPlaybackException('播放器资源暂时无法释放，请重新启动应用后再试');
      }
    }
    controller = null;
    _releaseFile?.call();
    _releaseFile = null;
    if (identical(_current, this)) _current = null;
  }
}
