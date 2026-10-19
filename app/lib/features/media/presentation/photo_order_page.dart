import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../data/media_repository.dart';
import '../data/thumbnail_cache.dart';
import '../domain/image_import_exception.dart';
import '../domain/image_media.dart';
import 'photo_thumbnail.dart';

/// 排序草稿与已提交快照分开，只有事务保存成功才返回已保存
class PhotoOrderPage extends StatefulWidget {
  const PhotoOrderPage({
    required this.tripId,
    required this.eventId,
    required this.repository,
    required this.cache,
    super.key,
  });
  final String tripId;
  final String eventId;
  final MediaRepository repository;
  final ThumbnailCache cache;
  @override
  State<PhotoOrderPage> createState() => _PhotoOrderPageState();
}

class _PhotoOrderPageState extends State<PhotoOrderPage> {
  List<ImageMedia>? _snapshot;
  List<ImageMedia> _draft = [];
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _conflict = false;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant PhotoOrderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.repository != widget.repository) {
      _snapshot = null;
      _draft = [];
      _saving = false;
      _read();
    }
  }

  Future<void> _read() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _conflict = false;
    });
    try {
      final images = await widget.repository.listImages(
        widget.tripId,
        widget.eventId,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _snapshot = images;
        _draft = [...images];
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = '照片暂时没有读取成功，请重新读取';
      });
    }
  }

  Future<void> _save() async {
    if (_saving || _snapshot == null || _conflict) return;
    final request = _request;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.reorderImages(
        tripId: widget.tripId,
        eventId: widget.eventId,
        expected: _snapshot!,
        orderedIds: _draft.map((image) => image.id).toList(),
      );
      if (!mounted || request != _request) return;
      // 先解除保存中的返回保护，再在下一帧退出
      setState(() => _saving = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == _request) Navigator.of(context).pop(true);
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = error is ImageImportException
            ? error.code == 'target_invalid'
                  ? '旅程或地点已删除，无法保存顺序'
                  : error.message
            : '顺序暂未保存，请重试';
        _conflict =
            error is ImageImportException &&
            (error.code == 'sort_conflict' || error.code == 'target_invalid');
      });
    } finally {
      if (mounted && request == _request) setState(() => _saving = false);
    }
  }

  void _move(int index, int offset) => setState(() {
    final item = _draft.removeAt(index);
    _draft.insert(index + offset, item);
  });
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('调整照片顺序')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Text(
                    '用箭头调整展示位置，保存后生效',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: [
                        Text(_error!, key: const Key('photo-order-error')),
                        TextButton(
                          onPressed: _saving ? null : _read,
                          child: const Text('重新读取'),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: _snapshot == null
                      ? const Center(child: Text('照片尚未读取，请重试'))
                      : _draft.isEmpty
                      ? const Center(child: Text('还没有可排序的照片'))
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          scrollCacheExtent: const ScrollCacheExtent.pixels(
                            120,
                          ),
                          itemCount: _draft.length,
                          itemBuilder: (context, index) {
                            final media = _draft[index];
                            return Card(
                              key: ValueKey('order-${media.id}'),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Row(
                                  children: [
                                    SizedBox.square(
                                      dimension: 64,
                                      child: PhotoThumbnail(
                                        media: media,
                                        cache: widget.cache,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text('第 ${index + 1} 张')),
                                    IconButton(
                                      key: ValueKey('up-${media.id}'),
                                      tooltip: '上移',
                                      onPressed:
                                          _saving || _conflict || index == 0
                                          ? null
                                          : () => _move(index, -1),
                                      icon: const Icon(Icons.arrow_upward),
                                    ),
                                    IconButton(
                                      key: ValueKey('down-${media.id}'),
                                      tooltip: '下移',
                                      onPressed:
                                          _saving ||
                                              _conflict ||
                                              index == _draft.length - 1
                                          ? null
                                          : () => _move(index, 1),
                                      icon: const Icon(Icons.arrow_downward),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const Key('photo-order-save'),
                        onPressed:
                            _saving ||
                                _snapshot == null ||
                                _draft.isEmpty ||
                                _conflict
                            ? null
                            : _save,
                        child: Text(_saving ? '正在保存…' : '保存顺序'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    ),
  );
}
