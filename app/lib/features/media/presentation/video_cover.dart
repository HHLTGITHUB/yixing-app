import 'dart:io';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../data/video_cover_cache.dart';
import '../domain/video_media.dart';

/// 视频专用封面入口，不把 VIDEO 传入照片解码或照片预览
class VideoCover extends StatefulWidget {
  const VideoCover({
    required this.media,
    required this.cache,
    required this.onTap,
    super.key,
  });
  final VideoMedia media;
  final VideoCoverCache cache;
  final VoidCallback onTap;
  @override
  State<VideoCover> createState() => _VideoCoverState();
}

class _VideoCoverState extends State<VideoCover> {
  VideoCoverRequest? _request;
  bool _displayed = true;
  void _load() {
    _request?.release();
    _request = _displayed ? widget.cache.request(widget.media) : null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final displayed =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (displayed != _displayed) {
      _displayed = displayed;
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant VideoCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media.id != widget.media.id ||
        oldWidget.media.localPath != widget.media.localPath ||
        oldWidget.cache != widget.cache) {
      _load();
    }
  }

  @override
  void dispose() {
    _request?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: Material(
      color: AppTheme.pale,
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_request != null)
              FutureBuilder<String>(
                future: _request!.future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    );
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('封面暂不可用', style: TextStyle(fontSize: 11)),
                          TextButton(
                            onPressed: () => setState(_load),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    );
                  }
                  return Image.file(
                    File(snapshot.data!),
                    fit: BoxFit.cover,
                    cacheWidth: VideoCoverCache.edge,
                    errorBuilder: (_, _, _) =>
                        const Center(child: Text('封面读取失败')),
                  );
                },
              ),
            const Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  shadows: [Shadow(blurRadius: 3)],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                margin: const EdgeInsets.all(6),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                color: Colors.black54,
                child: Text(
                  widget.media.durationLabel,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
