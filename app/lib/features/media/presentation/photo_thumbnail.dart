import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../../core/theme/app_theme.dart';
import '../data/thumbnail_cache.dart';
import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';

/// 详情和时间轴共用派生文件，不从网格直接解码原图
class PhotoThumbnail extends StatefulWidget {
  const PhotoThumbnail({
    required this.media,
    required this.cache,
    this.revalidateFileState = false,
    this.onTap,
    super.key,
  });
  final ImageMedia media;
  final ThumbnailCache cache;
  // 只有明确读取新封面投影才开启，E02 普通照片保留原请求复用约定
  final bool revalidateFileState;
  final VoidCallback? onTap;

  @override
  State<PhotoThumbnail> createState() => _PhotoThumbnailState();
}

class _PhotoThumbnailState extends State<PhotoThumbnail> {
  late Future<CachedThumbnail> _thumbnail;
  _CachedThumbnailProvider? _provider;
  bool _displayed = true;
  bool _pixelsReady = false;

  /// 初次显示、目标变化和显式重试都替换本组件的需求句柄
  void _requestThumbnail() {
    _provider?.release();
    _pixelsReady = false;
    if (!_displayed) return;
    final request = widget.cache.requestThumbnail(widget.media);
    if (widget.revalidateFileState) {
      widget.cache.revalidateThumbnail(request, widget.media);
    }
    _thumbnail = request.future;
    _provider = _CachedThumbnailProvider(request, widget.cache, widget.media);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 路由被预览或排序页覆盖时仍可能保持 mounted，主动释放后台照片区需求
    final displayed =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (displayed == _displayed) return;
    _displayed = displayed;
    if (displayed) {
      // 普通返回保留图片流，尺寸变化或缓存淘汰后才重新登记读取需求
      if (_pixelsReady) {
        _provider?.resume();
      } else {
        _requestThumbnail();
      }
    } else {
      _provider?.release();
    }
  }

  @override
  void initState() {
    super.initState();
    _requestThumbnail();
  }

  @override
  void didUpdateWidget(covariant PhotoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.media.id != widget.media.id ||
        oldWidget.media.localPath != widget.media.localPath ||
        oldWidget.cache != widget.cache ||
        oldWidget.revalidateFileState != widget.revalidateFileState) {
      _requestThumbnail();
    }
  }

  @override
  void dispose() {
    _provider?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_displayed && !_pixelsReady) {
      return const ColoredBox(color: AppTheme.pale);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Material(
        color: AppTheme.pale,
        child: InkWell(
          onTap: widget.onTap,
          child: FutureBuilder<CachedThumbnail>(
            future: _thumbnail,
            builder: (context, snapshot) {
              // 切换 Future 时隐藏旧错误与旧数据，不能把上一张状态带到新目标
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                final problem = Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.broken_image_outlined,
                      color: AppTheme.muted,
                      size: 22,
                    ),
                    Flexible(
                      child: Text(
                        error is ImageImportException
                            ? error.message
                            : '缩略图暂未生成',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.muted,
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 30,
                      child: TextButton(
                        onPressed: () => setState(_requestThumbnail),
                        child: const Text('重试', style: TextStyle(fontSize: 11)),
                      ),
                    ),
                  ],
                );
                if (error is ImageImportException &&
                    error.code == 'original_missing') {
                  return problem;
                }
                // 解码/缓存失败仍走同一图片错误管线，不重复解码坏原图
                return Image(
                  image: _provider!,
                  errorBuilder: (_, _, _) => problem,
                );
              }
              if (!snapshot.hasData ||
                  snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              final thumbnail = snapshot.data!;
              return Stack(
                fit: StackFit.expand,
                children: [
                  // 派生 PNG 最长边 384，仍按视口/DPR 限制 ImageCache 解码尺寸
                  LayoutBuilder(
                    builder: (context, size) {
                      final edge =
                          (size.maxWidth *
                                  MediaQuery.devicePixelRatioOf(context))
                              .ceil()
                              .clamp(1, 384);
                      return Image(
                        image: ResizeImage(
                          _provider!,
                          width: edge,
                          height: edge,
                          policy: ResizeImagePolicy.fit,
                        ),
                        fit: BoxFit.cover,
                        frameBuilder: (context, child, frame, synchronous) {
                          if (frame != null || synchronous) _pixelsReady = true;
                          return child;
                        },
                        semanticLabel: '这一站的照片',
                        errorBuilder: (_, _, _) {
                          _pixelsReady = false;
                          if (!_displayed) {
                            return const ColoredBox(color: AppTheme.pale);
                          }
                          return Center(
                            child: TextButton(
                              onPressed: () => setState(_requestThumbnail),
                              child: const Text(
                                '缩略图无法读取，重试',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  if (thumbnail.originalMissing)
                    const Align(
                      alignment: Alignment.bottomCenter,
                      child: ColoredBox(
                        color: Colors.black54,
                        child: Padding(
                          padding: EdgeInsets.all(3),
                          child: Text(
                            '原图缺失',
                            style: TextStyle(color: Colors.white, fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 图片管线只读取已完成的派生文件，也能向 Image.errorBuilder 传递缓存错误
class _CachedThumbnailProvider extends ImageProvider<_CachedThumbnailProvider> {
  _CachedThumbnailProvider(this.request, this.cache, this.media);
  ThumbnailRequest request;
  final ThumbnailCache cache;
  final ImageMedia media;
  bool _displayed = true;

  // 句柄随提供者保留，避免旧图片流在切换目标后借用新照片的请求
  void release() {
    _displayed = false;
    request.release();
  }

  void resume() => _displayed = true;
  @override
  Future<_CachedThumbnailProvider> obtainKey(
    ImageConfiguration configuration,
  ) => SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    _CachedThumbnailProvider key,
    ImageDecoderCallback decode,
  ) {
    final completer = OneFrameImageStreamCompleter(_load(decode));
    // 销毁后的取消不向无订阅者图片流报页面外错误，仍在显示的错误由 errorBuilder 处理
    completer.addEphemeralErrorListener((_, _) {});
    return completer;
  }

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    if (_displayed && !request.active) {
      // ResizeImage 新尺寸或 ImageCache 淘汰会重载，同一提供者按需获得有效句柄
      request = cache.requestThumbnail(media);
    }
    final current = request;
    final result = await current.future;
    return ImageInfo(
      image: await cache.loadRequestedImage(current, result.path, decode),
    );
  }
}
