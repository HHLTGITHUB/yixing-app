import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../data/media_repository.dart';
import '../data/video_import_service.dart';
import '../data/video_cover_cache.dart';
import '../domain/video_import_exception.dart';
import '../domain/video_media.dart';
import 'video_cover.dart';

/// 地点视频列表按 Sliver 懒加载封面，进入页面只查库且不打开选择器
class EventVideoSection extends StatefulWidget {
  const EventVideoSection({
    required this.tripId,
    required this.eventId,
    required this.repository,
    required this.importService,
    required this.cache,
    super.key,
  });
  final String tripId;
  final String eventId;
  final MediaRepository repository;
  final VideoImportService importService;
  final VideoCoverCache cache;
  @override
  State<EventVideoSection> createState() => _EventVideoSectionState();
}

class _EventVideoSectionState extends State<EventVideoSection> {
  List<VideoMedia>? _videos;
  String? _error;
  bool _loading = true;
  bool _importing = false;
  int _target = 0;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    widget.importService.addListener(_finished);
    _read();
  }

  @override
  void didUpdateWidget(covariant EventVideoSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.importService != widget.importService) {
      oldWidget.importService.removeListener(_finished);
      widget.importService.addListener(_finished);
    }
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.repository != widget.repository ||
        oldWidget.importService != widget.importService) {
      _target++;
      _videos = null;
      _error = null;
      _loading = true;
      _importing = false;
      _read();
    }
  }

  @override
  void dispose() {
    widget.importService.removeListener(_finished);
    super.dispose();
  }

  void _finished() {
    if (mounted && !_importing && !widget.importService.busy) _read();
  }

  Future<void> _read() async {
    final request = ++_request;
    try {
      final videos = await widget.repository.listVideos(
        widget.tripId,
        widget.eventId,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _videos = videos;
        _loading = false;
      });
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _videos = null;
          _error = '视频列表暂时没有读取成功，请重试';
        });
      }
    }
  }

  Future<void> _import() async {
    if (_importing) return;
    final target = _target;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final saved = await widget.importService.importVideo(tripId, eventId);
      if (!mounted || target != _target) return;
      await _read();
      if (!mounted || target != _target) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saved == null ? '已取消选择视频' : '视频已保存到本机')),
      );
    } on VideoImportException catch (error) {
      if (mounted && target == _target) setState(() => _error = error.message);
    } finally {
      if (mounted && target == _target) setState(() => _importing = false);
    }
  }

  Future<void> _open(VideoMedia media) async {
    final target = _target;
    await context.push(
      '/journeys/${media.tripId}/events/${media.eventId}/videos/${media.id}',
    );
    if (mounted && target == _target) await _read();
  }

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.video_library_outlined,
                    color: Color(0xFF7866ED),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '视频',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  Text(
                    _videos == null ? '数量未知' : '共 ${_videos!.length} 段',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('add-video'),
                onPressed: _importing ? null : _import,
                icon: Icon(_importing ? Icons.hourglass_top : Icons.add),
                label: Text(_importing ? '正在保存视频…' : '添加视频'),
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_videos?.isEmpty == true)
                const Text(
                  '还没有视频，选择一段留住这一刻',
                  style: TextStyle(fontSize: 13, color: AppTheme.muted),
                ),
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: Colors.red)),
                TextButton(
                  onPressed: _videos == null
                      ? () {
                          setState(() {
                            _error = null;
                            _loading = true;
                          });
                          _read();
                        }
                      : _import,
                  child: const Text('重试'),
                ),
              ],
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        sliver: SliverList.builder(
          itemCount: _videos?.length ?? 0,
          itemBuilder: (context, index) {
            final media = _videos![index];
            return Card(
              key: ValueKey('event-video-${media.id}'),
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    SizedBox(
                      width: 112,
                      height: 92,
                      child: VideoCover(
                        media: media,
                        cache: widget.cache,
                        onTap: () => _open(media),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: InkWell(
                        onTap: () => _open(media),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '本机视频',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${media.durationLabel} · ${(media.byteSize / (1024 * 1024)).toStringAsFixed(1)} MiB',
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              '点击播放',
                              style: TextStyle(color: AppTheme.primary),
                            ),
                          ],
                        ),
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
  );
}
