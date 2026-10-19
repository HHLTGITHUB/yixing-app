import 'package:flutter/material.dart';

import '../../media/data/thumbnail_cache.dart';
import '../../media/domain/image_media.dart';
import '../../media/presentation/photo_thumbnail.dart';
import '../data/trip_history_repository.dart';
import '../data/trip_repository.dart';

/// 只浏览本旅程已保存照片，不打开系统选择器，不初始化视频播放器
class CoverSelectionPage extends StatefulWidget {
  const CoverSelectionPage({
    required this.tripId,
    required this.repository,
    required this.cache,
    this.selectedId,
    super.key,
  });
  final String tripId;
  final TripHistoryRepository repository;
  final ThumbnailCache cache;
  final String? selectedId;
  @override
  State<CoverSelectionPage> createState() => _CoverSelectionPageState();
}

class _CoverSelectionPageState extends State<CoverSelectionPage> {
  final _items = <ImageMedia>[];
  bool _loading = false, _more = true, _saving = false;
  Object? _error;
  String? _notice;
  ThumbnailRequest? _saveRequest;

  @override
  void dispose() {
    _saveRequest?.release();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.coverCandidates(
        widget.tripId,
        after: _items.lastOrNull?.id,
        limit: 25,
      );
      if (!mounted) return;
      setState(() {
        _more = rows.length > 24;
        _items.addAll(rows.take(24));
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    }
  }

  Future<void> _save(ImageMedia? media) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _notice = null;
    });
    // 复用缓存的原文件校验与有界解码，失败照片不能成为新选择
    final request = media == null ? null : widget.cache.requestThumbnail(media);
    _saveRequest = request;
    try {
      final thumbnail = await request?.future;
      if (thumbnail?.originalMissing ?? false) {
        throw const TripValidationException('原照片已缺失，请选择其他已保存照片');
      }
      if (!mounted) return;
      await widget.repository.setCover(widget.tripId, media?.id);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _notice = error is TripRepositoryException
              ? error.message
              : '封面未保存，请确认照片可读取后重试';
        });
      }
    } finally {
      request?.release();
      if (identical(_saveRequest, request)) _saveRequest = null;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('选择旅程封面')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('从本旅程已保存的照片中选择。更换或清除封面不会删除照片。'),
              if (widget.selectedId != null)
                TextButton.icon(
                  onPressed: _saving ? null : () => _save(null),
                  icon: const Icon(Icons.hide_image_outlined),
                  label: const Text('清除封面'),
                ),
              if (_notice != null)
                Text(
                  _notice!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_saving) const LinearProgressIndicator(),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            itemCount: _items.length + 1,
            itemBuilder: (context, index) {
              if (index == _items.length) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      if (_loading)
                        const CircularProgressIndicator()
                      else if (_error != null) ...[
                        const Text('照片暂时没有读取成功'),
                        TextButton(
                          onPressed: _load,
                          child: const Text('重试读取照片'),
                        ),
                      ] else if (_items.isEmpty)
                        const Text('还没有可选照片，请先在地点记录中添加照片')
                      else if (_more)
                        TextButton(
                          onPressed: _load,
                          child: const Text('加载更多照片'),
                        ),
                    ],
                  ),
                );
              }
              final media = _items[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 96,
                        child: PhotoThumbnail(
                          media: media,
                          cache: widget.cache,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('已保存照片 ${index + 1}'),
                            if (media.id == widget.selectedId)
                              const Text('当前封面'),
                            TextButton(
                              onPressed: _saving ? null : () => _save(media),
                              key: ValueKey('choose-cover-${media.id}'),
                              child: const Text('用作封面'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
