import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../media/data/media_repository.dart';
import '../../media/data/thumbnail_cache.dart';
import '../../media/data/video_cover_cache.dart';
import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/trip.dart';
import 'journey_card.dart';
import 'place_timeline_page.dart';
import 'trip_selection.dart';

/// 旧路径共用旅程解析，显式卡片路径固定 tripId 并核实其有效性
class TripTabPage extends StatefulWidget {
  const TripTabPage({
    required this.repository,
    required this.eventRepository,
    required this.selection,
    required this.timeline,
    this.tripId,
    this.mediaRepository,
    this.thumbnailCache,
    this.videoCoverCache,
    super.key,
  });
  final TripRepository repository;
  final PlaceEventRepository eventRepository;
  final TripSelection selection;
  final bool timeline;

  /// 由图 05 卡片进入时固定的旅程 ID；旧 /timeline、/tracks 仍使用选择上下文
  final String? tripId;
  final MediaRepository? mediaRepository;
  final ThumbnailCache? thumbnailCache;
  final VideoCoverCache? videoCoverCache;

  @override
  State<TripTabPage> createState() => _TripTabPageState();
}

class _TripTabPageState extends State<TripTabPage> {
  Trip? _trip;
  bool _loading = true;
  bool _conflict = false;
  bool _fellBack = false;
  Object? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.selection.removeListener(_reload);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant TripTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.timeline != oldWidget.timeline ||
        widget.tripId != oldWidget.tripId) {
      _reload();
    }
  }

  Future<void> _reload() async {
    final request = ++_request;
    setState(() {
      // 返回只核实上下文，不销毁同一旅程的时间线及已选日期
      // 事件页面自身负责返回后的分页和目标日期刷新
      _loading = _trip == null;
      _error = null;
    });
    try {
      final open = await widget.repository.listOpen();
      Trip? trip;
      var fellBack = false;
      final selectedId = widget.tripId ?? widget.selection.tripId;
      if (selectedId != null) {
        try {
          trip = await widget.repository.getById(selectedId);
        } on TripNotFoundException {
          // 失效选择与普通读取错误不同，只有明确不存在时才安全回退
          fellBack = true;
        }
      }
      if (trip == null && widget.tripId == null && open.length == 1) {
        trip = open.single;
      }
      if (trip == null && widget.tripId == null && open.isEmpty) {
        final history = await widget.repository.listEnded();
        trip = history.isEmpty ? null : history.first;
      }
      if (!mounted || request != _request) return;
      // 自动回退只是当前展示结果，不升级为用户的明确选择
      // 后续出现新的当前旅程时，未显式选择的两个 Tab 应一起优先展示它
      if (fellBack) widget.selection.tripId = null;
      setState(() {
        _trip = trip;
        _conflict = open.length > 1;
        _fellBack = fellBack;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _choose() async {
    await context.push(
      '/journey-list?select=1&tab=${widget.timeline ? 'timeline' : 'tracks'}',
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.timeline ? '时间轴' : '轨迹'),
        actions: widget.tripId == null
            ? [TextButton(onPressed: _choose, child: const Text('切换旅程'))]
            : null,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _message('旅程暂时没有读取成功', '重新读取', _reload)
          : Column(
              children: [
                if (_conflict)
                  Container(
                    width: double.infinity,
                    color: const Color(0xFFFFF4DF),
                    padding: const EdgeInsets.all(12),
                    child: const Text('检测到多段未结束旅程，请明确选择；可回首页逐一确认并结束多余旅程'),
                  ),
                if (_fellBack)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      trip != null
                          ? '原旅程不存在或已删除，已重新选择可用旅程'
                          : _conflict
                          ? '原旅程不存在或已删除，请重新明确选择'
                          : '原旅程不存在或已删除，当前暂无可用旅程',
                    ),
                  ),
                if (trip == null)
                  Expanded(
                    child: _message(
                      widget.tripId != null
                          ? '这段旅程已不存在或已删除'
                          : _conflict
                          ? '请先选择要查看的旅程'
                          : '还没有可查看的旅程',
                      widget.tripId != null
                          ? '返回旅程列表'
                          : _conflict
                          ? '选择旅程'
                          : '去首页开始旅程',
                      widget.tripId != null
                          ? () => context.go('/journey-list')
                          : _conflict
                          ? _choose
                          : () => context.go('/journeys'),
                    ),
                  )
                else ...[
                  Container(
                    width: double.infinity,
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tripStatusLabel(trip.status),
                          style: const TextStyle(color: AppTheme.muted),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: widget.timeline
                        ? PlaceTimelinePage(
                            key: ValueKey(trip.id),
                            tripRepository: widget.repository,
                            eventRepository: widget.eventRepository,
                            tripId: trip.id,
                            embedded: true,
                            mediaRepository: widget.mediaRepository,
                            thumbnailCache: widget.thumbnailCache,
                            videoCoverCache: widget.videoCoverCache,
                          )
                        : ListView(
                            padding: const EdgeInsets.all(20),
                            children: [
                              const Card(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.route_outlined,
                                        size: 48,
                                        color: AppTheme.primary,
                                      ),
                                      SizedBox(height: 20),
                                      Text(
                                        '轨迹回看尚未接入',
                                        style: TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      SizedBox(height: 12),
                                      Text(
                                        '当前选择与时间轴保持一致。指定旅程的路线、分段里程与回放将在后续接入，当前不展示示意路线。',
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              OutlinedButton.icon(
                                onPressed: () => context.push('/map'),
                                icon: const Icon(Icons.map_outlined),
                                label: const Text('打开当前位置地图'),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                '独立定位工具，不是这段旅程的路线；打开后仍需主动同意服务与授权',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppTheme.muted),
                              ),
                              TextButton(
                                onPressed: () async {
                                  await context.push('/journeys/${trip.id}');
                                  if (mounted) _reload();
                                },
                                child: const Text('查看旅程详情'),
                              ),
                            ],
                          ),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _message(String text, String action, VoidCallback onAction) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}
