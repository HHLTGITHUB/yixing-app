import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../data/image_import_service.dart';
import '../data/media_repository.dart';
import '../data/thumbnail_cache.dart';
import '../domain/image_media.dart';
import 'photo_thumbnail.dart';
import 'photo_preview_page.dart';
import 'photo_order_page.dart';

/// 详情照片区只负责当前事件的展示和主动导入，不在进入页面时打开选择器
class EventPhotoSection extends StatefulWidget {
  const EventPhotoSection({
    required this.tripId,
    required this.eventId,
    required this.repository,
    required this.importService,
    this.thumbnailCache,
    super.key,
  });

  final String tripId;
  final String eventId;
  final MediaRepository repository;
  final ImageImportService importService;
  final ThumbnailCache? thumbnailCache;

  @override
  State<EventPhotoSection> createState() => _EventPhotoSectionState();
}

class _EventPhotoSectionState extends State<EventPhotoSection> {
  late final ThumbnailCache _fallbackCache = ThumbnailCache.local();
  ThumbnailCache get _cache => widget.thumbnailCache ?? _fallbackCache;
  // null 表示尚无成功快照，查询错误不能冒充真实零张
  List<ImageMedia>? _images;
  bool _loading = true;
  bool _importing = false;
  bool _readError = false;
  String? _importError;
  // 目标代次保护导入结果，读取代次保护同一事件的多次刷新
  int _targetGeneration = 0;
  int _readGeneration = 0;

  @override
  void initState() {
    super.initState();
    widget.importService.addListener(_onImportFinished);
    _readImages();
  }

  @override
  void didUpdateWidget(covariant EventPhotoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.importService != widget.importService) {
      oldWidget.importService.removeListener(_onImportFinished);
      widget.importService.addListener(_onImportFinished);
    }
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.repository != widget.repository ||
        oldWidget.importService != widget.importService) {
      _targetGeneration++;
      _images = null;
      _loading = true;
      _importing = false;
      _readError = false;
      _importError = null;
      _readImages();
    }
  }

  void _onImportFinished() {
    if (!mounted || _importing || widget.importService.busy) return;
    setState(() => _loading = true);
    _readImages();
  }

  @override
  void dispose() {
    widget.importService.removeListener(_onImportFinished);
    super.dispose();
  }

  Future<void> _readImages() async {
    final targetGeneration = _targetGeneration;
    final readGeneration = ++_readGeneration;
    final repository = widget.repository;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    try {
      final images = await repository.listImages(tripId, eventId);
      if (!mounted ||
          targetGeneration != _targetGeneration ||
          readGeneration != _readGeneration) {
        return;
      }
      setState(() {
        _images = images;
        _loading = false;
        _readError = false;
      });
    } catch (_) {
      if (!mounted ||
          targetGeneration != _targetGeneration ||
          readGeneration != _readGeneration) {
        return;
      }
      setState(() {
        _loading = false;
        _readError = true;
      });
    }
  }

  void _retryRead() {
    setState(() {
      _loading = true;
      _readError = false;
    });
    _readImages();
  }

  Future<void> _openPhoto(ImageMedia image) async {
    final generation = _targetGeneration;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoPreviewPage(
          tripId: image.tripId,
          eventId: image.eventId,
          mediaId: image.id,
          repository: widget.repository,
          cache: _cache,
        ),
      ),
    );
    if (mounted && generation == _targetGeneration) await _readImages();
  }

  Future<void> _orderPhotos() async {
    final generation = _targetGeneration;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PhotoOrderPage(
          tripId: widget.tripId,
          eventId: widget.eventId,
          repository: widget.repository,
          cache: _cache,
        ),
      ),
    );
    if (!mounted || generation != _targetGeneration) return;
    await _readImages();
    if (saved == true && mounted && generation == _targetGeneration) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('照片顺序已保存')));
    }
  }

  Future<void> _importImage() async {
    if (_importing) return;
    // 服务跨页面共享，另一事件仍在保存时保留可重试入口
    if (widget.importService.busy) {
      setState(() => _importError = '另一张照片正在保存，请稍后再试');
      return;
    }
    final generation = _targetGeneration;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    final service = widget.importService;
    setState(() {
      _importing = true;
      _importError = null;
    });
    try {
      await service.importImage(tripId, eventId);
    } on ImageImportException catch (error) {
      if (mounted && generation == _targetGeneration) {
        setState(() => _importError = error.message);
      }
    } catch (_) {
      if (mounted && generation == _targetGeneration) {
        setState(() => _importError = '照片暂时没有保存成功，请重试');
      }
    } finally {
      if (mounted && generation == _targetGeneration) {
        // 成功、取消和失败后都以已提交数据库重新读取，计数不做乐观增加
        setState(() => _loading = true);
        await _readImages();
        if (mounted && generation == _targetGeneration) {
          setState(() => _importing = false);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final images = _images;
    final countText = _readError
        ? '数量未读取'
        : images == null
        ? '读取中'
        : '共 ${images.length} 张';
    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                const Icon(
                  Icons.image_outlined,
                  color: AppTheme.primary,
                  size: 21,
                ),
                const SizedBox(width: 8),
                Text(
                  '照片',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (!_loading && !_readError && (images?.length ?? 0) > 1)
                  TextButton(
                    key: const Key('event-photo-order'),
                    onPressed: _importing ? null : _orderPhotos,
                    child: const Text('排序'),
                  ),
                Text(
                  countText,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        if (_loading || _importing)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 8),
                  Text(
                    _importing ? '正在选择或保存照片…' : '正在读取照片…',
                    style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
          ),
        if (_readError)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('照片暂时没有读取成功'),
                      TextButton(
                        key: const Key('event-photo-read-retry'),
                        onPressed: _loading ? null : _retryRead,
                        child: const Text('重新读取'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_importError != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _importError!,
                        key: const Key('event-photo-import-error'),
                      ),
                      TextButton(
                        key: const Key('event-photo-import-retry'),
                        onPressed: _importing ? null : _importImage,
                        child: const Text('重试添加'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (!_loading && !_readError && images != null && images.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverToBoxAdapter(
              child: Text(
                '还没有照片，添加一张留住这一站',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.muted,
                  height: 1.5,
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          // 按视口创建网格项并缩小解码尺寸，不同时加载整组原图
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
            ),
            itemCount: (images?.length ?? 0) + 1,
            itemBuilder: (context, index) {
              if (images == null || index == images.length) {
                return _AddPhotoTile(
                  importing: _importing,
                  onTap: _importing ? null : _importImage,
                );
              }
              final image = images[index];
              return PhotoThumbnail(
                key: ValueKey('event-photo-${image.id}'),
                media: image,
                cache: _cache,
                onTap: () => _openPhoto(image),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({required this.importing, required this.onTap});

  final bool importing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: importing ? '正在添加照片' : '添加照片',
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xFFE0E7EF)),
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('event-photo-add'),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (importing)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.add_rounded, size: 28, color: AppTheme.muted),
              const SizedBox(height: 6),
              Text(
                importing ? '添加中' : '添加照片',
                style: const TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
