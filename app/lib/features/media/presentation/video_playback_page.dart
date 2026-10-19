import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../data/media_repository.dart';
import '../data/video_playback_lease.dart';
import '../domain/video_media.dart';

/// 只播放由当前 tripId/eventId/mediaId 查到的持久素材，默认暂停
class VideoPlaybackPage extends StatefulWidget {
  const VideoPlaybackPage({
    required this.tripId,
    required this.eventId,
    required this.mediaId,
    required this.repository,
    this.controllerFactory,
    this.supported,
    super.key,
  });
  final String tripId;
  final String eventId;
  final String mediaId;
  final MediaRepository repository;
  // 测试可替换真实插件边界，生产始终使用文件播放器
  final VideoPlayerController Function(String)? controllerFactory;
  final bool? supported;
  @override
  State<VideoPlaybackPage> createState() => _VideoPlaybackPageState();
}

class _VideoPlaybackPageState extends State<VideoPlaybackPage>
    with WidgetsBindingObserver {
  VideoPlaybackLease? _lease;
  VideoPlayerController? _controller;
  VideoMedia? _media;
  Duration _resumePosition = Duration.zero;
  String? _error;
  bool _loading = true;
  bool _visible = true;
  bool _foreground = true;
  bool _started = false;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (!visible) {
      if (_visible) _suspend();
    }
    final shouldLoad = visible && (!_visible || !_started);
    _visible = visible;
    if (shouldLoad && _foreground) unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant VideoPlaybackPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.tripId != widget.tripId ||
        oldWidget.repository != widget.repository) {
      _suspend();
      _resumePosition = Duration.zero;
      _media = null;
      if (_visible && _foreground) unawaited(_load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _suspend();
    } else if (_visible && mounted) {
      unawaited(_load());
    }
  }

  void _suspend() {
    ++_generation;
    final controller = _controller;
    if (controller != null) {
      _resumePosition = controller.value.position;
      controller.removeListener(_changed);
    }
    _controller = null;
    final lease = _lease;
    _lease = null;
    if (lease != null) unawaited(lease.release());
  }

  Future<void> _load() async {
    _started = true;
    _suspend();
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final media = await widget.repository.findVideoOperation(
        widget.mediaId,
        widget.tripId,
        widget.eventId,
      );
      if (!_valid(generation)) return;
      if (media == null) throw const FormatException('视频已不存在或已删除');
      if (!await File(media.localPath).exists()) {
        throw const FormatException('本机视频文件已不在，请返回查看其他素材');
      }
      if (!_valid(generation)) return;
      if (!(widget.supported ?? (Platform.isAndroid || Platform.isIOS))) {
        throw const FormatException('当前平台暂不支持视频播放，请在 Android 或 iOS 上查看');
      }
      _media = media;
      final lease = _lease = VideoPlaybackLease(
        () =>
            widget.controllerFactory?.call(media.localPath) ??
            VideoPlayerController.file(
              File(media.localPath),
              videoPlayerOptions: VideoPlayerOptions(
                allowBackgroundPlayback: false,
              ),
            ),
        localPath: media.localPath,
      );
      final controller = await lease.initialize();
      if (!_valid(generation) || controller == null) {
        unawaited(lease.release());
        return;
      }
      _controller = controller;
      controller.addListener(_changed);
      if (_resumePosition > Duration.zero) {
        await controller.seekTo(_resumePosition);
      }
      if (!_valid(generation)) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!_valid(generation)) return;
      final lease = _lease;
      _lease = null;
      if (lease != null) unawaited(lease.release());
      setState(() {
        _controller = null;
        _loading = false;
        _error = error is FormatException
            ? error.message
            : error is VideoPlaybackException
            ? error.message
            : error is TimeoutException
            ? '视频加载超时，请重新加载或返回后重试'
            : '视频暂时无法播放，文件可能损坏或当前设备不支持这种编码';
      });
    }
  }

  bool _valid(int generation) =>
      mounted && _visible && _foreground && generation == _generation;
  void _changed() {
    if (!mounted || !_visible || !_foreground || _controller == null) return;
    if (_controller!.value.hasError) {
      _suspend();
      setState(() {
        _loading = false;
        _error = '视频播放失败，可返回或重新加载，原素材仍保留';
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _toggle() async {
    final controller = _controller;
    if (controller == null || _lease?.active != true) return;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        if (controller.value.position >= controller.value.duration) {
          await controller.seekTo(Duration.zero);
        }
        if (identical(_controller, controller) &&
            _visible &&
            _foreground &&
            _lease?.active == true) {
          await controller.play();
        }
      }
    } catch (_) {
      if (mounted && identical(_controller, controller)) {
        _suspend();
        setState(() {
          _loading = false;
          _error = '播放操作失败，请重新加载';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _suspend();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: const Text('本机视频')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton(onPressed: _load, child: const Text('重新加载')),
                  ],
                ),
              ),
            )
          : _loading || controller == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  AspectRatio(
                    aspectRatio: controller.value.aspectRatio > 0
                        ? controller.value.aspectRatio
                        : _media!.metadata?.displayAspectRatio ?? 1,
                    child: ColoredBox(
                      color: Colors.black,
                      child: VideoPlayer(controller),
                    ),
                  ),
                  const SizedBox(height: 16),
                  VideoProgressIndicator(
                    controller,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  Text(
                    '${formatVideoDuration(controller.value.position.inMilliseconds)} / ${formatVideoDuration(controller.value.duration.inMilliseconds)}',
                    key: const Key('video-position'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('video-play-pause'),
                    onPressed: _toggle,
                    icon: Icon(
                      controller.value.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                    label: Text(
                      controller.value.isPlaying
                          ? '暂停'
                          : controller.value.position >=
                                controller.value.duration
                          ? '重播'
                          : '播放',
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    '本机保存 · 返回或切换应用会停止播放',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
    );
  }
}
