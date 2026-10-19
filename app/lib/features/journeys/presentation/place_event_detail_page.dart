import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../media/data/image_import_service.dart';
import '../../media/data/media_repository.dart';
import '../../media/data/thumbnail_cache.dart';
import '../../media/presentation/event_photo_section.dart';
import '../../media/presentation/event_video_section.dart';
import '../../media/data/video_import_service.dart';
import '../../media/data/video_cover_cache.dart';
import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';

class PlaceEventDetailPage extends StatefulWidget {
  const PlaceEventDetailPage({
    required this.tripRepository,
    required this.eventRepository,
    required this.tripId,
    required this.eventId,
    this.mediaRepository,
    this.imageImportService,
    this.thumbnailCache,
    this.videoImportService,
    this.videoCoverCache,
    super.key,
  });

  final TripRepository tripRepository;
  final PlaceEventRepository eventRepository;
  final String tripId;
  final String eventId;
  final MediaRepository? mediaRepository;
  final ImageImportService? imageImportService;
  final ThumbnailCache? thumbnailCache;
  final VideoImportService? videoImportService;
  final VideoCoverCache? videoCoverCache;

  @override
  State<PlaceEventDetailPage> createState() => _PlaceEventDetailPageState();
}

class _PlaceEventDetailPageState extends State<PlaceEventDetailPage> {
  late Future<({Trip trip, PlaceEvent event})> _record;
  PlaceEvent? _currentEvent;
  bool _deleting = false;
  // 同一页面切换目标时，旧读取、编辑及删除不能影响新事件
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _record = _load();
  }

  @override
  void didUpdateWidget(covariant PlaceEventDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventId != widget.eventId ||
        oldWidget.tripRepository != widget.tripRepository ||
        oldWidget.eventRepository != widget.eventRepository) {
      _generation++;
      _currentEvent = null;
      _deleting = false;
      _record = _load();
    }
  }

  Future<({Trip trip, PlaceEvent event})> _load() async {
    final generation = _generation;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    final tripRepository = widget.tripRepository;
    final eventRepository = widget.eventRepository;
    final trip = await tripRepository.getById(tripId);
    final event = await eventRepository.getById(tripId, eventId);
    if (mounted && generation == _generation) _currentEvent = event;
    return (trip: trip, event: event);
  }

  Future<void> _edit() async {
    final generation = _generation;
    final event = await context.push<PlaceEvent>(
      '/journeys/${widget.tripId}/events/${widget.eventId}/edit',
    );
    if (!mounted || generation != _generation || event == null) return;
    setState(() {
      _currentEvent = event;
      _record = _load();
    });
  }

  Future<void> _confirmDelete() async {
    if (_deleting) return;
    final generation = _generation;
    final tripId = widget.tripId;
    final eventId = widget.eventId;
    final repository = widget.eventRepository;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条地点记录？'),
        content: Text(
          repository.cleanup == null
              ? '删除后不会再出现在时间线中，当前没有恢复入口，本次操作不会清理磁盘空间'
              : '删除后无法恢复。仅本应用保存且不再使用的照片、视频及缩略图会清理；系统相册原件不受影响。使用中或清理失败的文件稍后重试',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || generation != _generation) return;
    setState(() => _deleting = true);
    try {
      final deleted = await repository.delete(tripId, eventId);
      if (!mounted || generation != _generation) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '记录已删除。${repository.cleanup?.lastResult?.message ?? ''}',
          ),
        ),
      );
      context.pop(deleted);
    } on PlaceEventRepositoryException catch (error) {
      if (!mounted || generation != _generation) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _deleting = false);
      }
    }
  }

  void _goBack() => context.pop(_currentEvent);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({Trip trip, PlaceEvent event})>(
      future: _record,
      builder: (context, snapshot) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            onPressed: _goBack,
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
          ),
          title: const Text('地点事件'),
          actions: [
            if (snapshot.connectionState == ConnectionState.done &&
                snapshot.data?.event.source == PlaceEventSource.manual)
              IconButton(
                onPressed: _deleting ? null : _edit,
                tooltip: '编辑地点记录',
                icon: const Icon(Icons.edit_outlined),
              ),
            if (snapshot.connectionState == ConnectionState.done &&
                snapshot.hasData)
              IconButton(
                onPressed: _deleting ? null : _confirmDelete,
                tooltip: '删除地点记录',
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: _buildBody(snapshot),
      ),
    );
  }

  Widget _buildBody(AsyncSnapshot<({Trip trip, PlaceEvent event})> snapshot) {
    if (snapshot.hasError) {
      final tripWasRemoved =
          snapshot.error is TripNotFoundException ||
          snapshot.error is PlaceEventTripNotFoundException;
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tripWasRemoved ? '这段旅程已不存在或已删除' : '地点详情暂时没有读取成功'),
            TextButton(
              onPressed: tripWasRemoved
                  ? () => context.go('/journey-list')
                  : () => setState(() => _record = _load()),
              child: Text(tripWasRemoved ? '返回旅程列表' : '重新读取'),
            ),
          ],
        ),
      );
    }
    // FutureBuilder 在切换 Future 时会暂留旧 data，等待期间不展示旧目标
    if (snapshot.connectionState != ConnectionState.done || !snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    final trip = snapshot.data!.trip;
    final event = snapshot.data!.event;
    return CustomScrollView(
      key: const Key('place-event-detail-scroll'),
      scrollCacheExtent: const ScrollCacheExtent.pixels(120),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          sliver: SliverToBoxAdapter(
            child: _PlaceCard(trip: trip, event: event),
          ),
        ),
        if (widget.mediaRepository != null && widget.imageImportService != null)
          EventPhotoSection(
            tripId: widget.tripId,
            eventId: widget.eventId,
            repository: widget.mediaRepository!,
            importService: widget.imageImportService!,
            thumbnailCache: widget.thumbnailCache,
          ),
        if (widget.mediaRepository != null &&
            widget.videoImportService != null &&
            widget.videoCoverCache != null)
          EventVideoSection(
            tripId: widget.tripId,
            eventId: widget.eventId,
            repository: widget.mediaRepository!,
            importService: widget.videoImportService!,
            cache: widget.videoCoverCache!,
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          sliver: SliverToBoxAdapter(
            child: _TextSection(
              title: '备忘录',
              value: event.memo ?? '未填写',
              icon: Icons.notes_rounded,
              color: AppTheme.primary,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
          sliver: SliverToBoxAdapter(
            child: _TextSection(
              title: '个人评价',
              value: event.review ?? '未填写',
              icon: Icons.format_quote_rounded,
              color: const Color(0xFFE65C83),
            ),
          ),
        ),
        if (_deleting)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
      ],
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({required this.trip, required this.event});

  final Trip trip;
  final PlaceEvent event;

  @override
  Widget build(BuildContext context) {
    final departedAt = event.departedAt;
    final duration = departedAt?.difference(event.arrivedAt);
    // 时长只来自保存的到离时间，未填写离开时间时不推测停留时长
    final durationText = duration == null
        ? '尚未确定'
        : duration.inMinutes < 1
        ? '不足 1 分钟'
        : duration.inMinutes < 60
        ? '${duration.inMinutes} 分钟'
        : '${duration.inHours} 小时${duration.inMinutes % 60 == 0 ? '' : ' ${duration.inMinutes % 60} 分钟'}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    event.placeName,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.pale,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    placeCategoryLabel(event.category),
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '${event.source == PlaceEventSource.manual ? '手动记录' : '自动记录'} · ${event.confirmation == PlaceEventConfirmation.confirmed ? '已确认' : '待确认'}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, color: Color(0xFFEDF1F5)),
            ),
            // 窄屏及大字号时换行，保留完整日期和旅程时区
            _TimeLine(
              label: '到达时间',
              value: formatJourneyDateTime(event.arrivedAt, trip.timeZone),
              icon: Icons.login_rounded,
              color: AppTheme.primary,
            ),
            const SizedBox(height: 12),
            _TimeLine(
              label: '离开时间',
              value: departedAt == null
                  ? '未填写'
                  : formatJourneyDateTime(departedAt, trip.timeZone),
              icon: Icons.logout_rounded,
              color: const Color(0xFF8B80DB),
            ),
            const SizedBox(height: 12),
            _TimeLine(
              label: '停留时长',
              value: durationText,
              icon: Icons.timer_outlined,
              color: const Color(0xFFE65C83),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeLine extends StatelessWidget {
  const _TimeLine({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        SizedBox(
          width: 72 * MediaQuery.textScalerOf(context).scale(1),
          child: Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppTheme.muted),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _TextSection extends StatelessWidget {
  const _TextSection({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(width: 8),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SizedBox(
              width: double.infinity,
              child: Text(value, style: const TextStyle(height: 1.5)),
            ),
          ),
        ),
      ],
    );
  }
}
