import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/media_repository.dart';
import '../data/thumbnail_cache.dart';
import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';

/// 稳定 ID 定位当前事件，只持有当前照片，迟到像素立即释放
class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({
    required this.tripId,
    required this.eventId,
    required this.mediaId,
    required this.repository,
    required this.cache,
    super.key,
  });
  final String tripId;
  final String eventId;
  final String mediaId;
  final MediaRepository repository;
  final ThumbnailCache cache;
  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  List<ImageMedia> _images = [];
  String? _currentId;
  ui.Image? _image;
  String? _error;
  bool _loading = true;
  int _request = 0;
  PreviewRequest? _previewRequest;
  final _transform = TransformationController();

  @override
  void initState() {
    super.initState();
    _read(widget.mediaId);
  }

  @override
  void didUpdateWidget(covariant PhotoPreviewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.mediaId != widget.mediaId ||
        oldWidget.repository != widget.repository ||
        oldWidget.cache != widget.cache) {
      _images = [];
      _currentId = null;
      _read(widget.mediaId);
    }
  }

  Future<void> _read(String id) async {
    final request = ++_request;
    _previewRequest?.release();
    _previewRequest = null;
    final repository = widget.repository;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    final cache = widget.cache;
    _image?.dispose();
    _image = null;
    _transform.value = Matrix4.identity();
    setState(() {
      _loading = true;
      _error = null;
    });
    var queried = false;
    try {
      // 每次切换复核父对象与已提交顺序，不继续使用失效集合
      final images = await repository.listImages(tripId, eventId);
      if (!mounted || request != _request) return;
      queried = true;
      final selected = images.where((image) => image.id == id).firstOrNull;
      setState(() {
        _images = images;
        _currentId = selected?.id;
      });
      if (selected == null) {
        throw const ImageImportException('这张照片已不存在或已失效', code: 'media_invalid');
      }
      final previewRequest = cache.requestPreview(selected);
      _previewRequest = previewRequest;
      final image = await previewRequest.future;
      if (!mounted || request != _request) {
        image.dispose();
        return;
      }
      setState(() {
        _image = image;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        if (!queried) {
          _images = [];
          _currentId = null;
        }
        _loading = false;
        _error = error is ImageImportException
            ? error.code == 'target_invalid'
                  ? '旅程或地点已删除，无法查看照片'
                  : error.message
            : '照片暂时没有读取成功，请重试';
      });
    }
  }

  @override
  void dispose() {
    _request++;
    _previewRequest?.release();
    _image?.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = _images.indexWhere((image) => image.id == _currentId);
    return Scaffold(
      backgroundColor: const Color(0xFF172326),
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(index < 0 ? '照片预览' : '${index + 1} / ${_images.length}'),
        backgroundColor: const Color(0xFF172326),
        foregroundColor: Colors.white,
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              style: const TextStyle(color: Colors.white),
                              textAlign: TextAlign.center,
                            ),
                            TextButton(
                              onPressed: () =>
                                  _read(_currentId ?? widget.mediaId),
                              child: const Text('重新读取'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : InteractiveViewer(
                      key: ValueKey('preview-${_currentId!}'),
                      transformationController: _transform,
                      minScale: 1,
                      maxScale: 5,
                      child: SizedBox.expand(
                        child: RawImage(image: _image, fit: BoxFit.contain),
                      ),
                    ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                '双指缩放照片',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    key: const Key('photo-previous'),
                    onPressed: _loading || index <= 0
                        ? null
                        : () => _read(_images[index - 1].id),
                    icon: const Icon(Icons.chevron_left),
                    label: const Text('上一张'),
                  ),
                  TextButton(
                    onPressed: _image == null
                        ? null
                        : () => _transform.value = Matrix4.identity(),
                    child: const Text('适应屏幕'),
                  ),
                  TextButton.icon(
                    key: const Key('photo-next'),
                    onPressed:
                        _loading || index < 0 || index >= _images.length - 1
                        ? null
                        : () => _read(_images[index + 1].id),
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('下一张'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
