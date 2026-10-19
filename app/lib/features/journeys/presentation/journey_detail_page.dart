import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';
import '../../tracking/data/tracking_repository.dart';
import 'journey_tracking_card.dart';
import '../../media/data/media_repository.dart';
import '../../media/domain/video_media.dart';

class JourneyDetailPage extends StatefulWidget {
  const JourneyDetailPage({
    required this.repository,
    required this.tripId,
    this.eventRepository,
    this.trackingRepository,
    this.mediaRepository,
    super.key,
  });

  final TripRepository repository;
  final String tripId;
  final PlaceEventRepository? eventRepository;
  final TrackingRepository? trackingRepository;
  final MediaRepository? mediaRepository;

  @override
  State<JourneyDetailPage> createState() => _JourneyDetailPageState();
}

class _JourneyDetailPageState extends State<JourneyDetailPage> {
  Future<Trip>? _trip;
  bool _isSubmitting = false;
  DateTime? _startRequestedAt;
  final _trackingKey = GlobalKey<JourneyTrackingCardState>();
  // 地点概览只在进入、子页返回和重试时查询，正文控制器跨刷新保留位置
  final _scrollController = ScrollController();
  ({int total, List<PlaceEvent> recent})? _events;
  Object? _eventError;
  bool _loadingEvents = true;
  bool _tripMissing = false;
  int _eventRequest = 0;
  MediaCounts? _mediaCounts;
  Map<String, MediaCounts> _eventMedia = {};
  bool _mediaFailed = false;

  @override
  void initState() {
    super.initState();
    _loadEvents();
  }

  @override
  void didUpdateWidget(JourneyDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.repository != widget.repository) {
      _trip = null;
      _tripMissing = false;
      _events = null;
      _mediaCounts = null;
      _eventMedia = {};
      _mediaFailed = false;
      _startRequestedAt = null;
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      _loadEvents();
    } else if (oldWidget.eventRepository != widget.eventRepository ||
        oldWidget.mediaRepository != widget.mediaRepository) {
      _events = null;
      _loadEvents();
    }
  }

  @override
  void dispose() {
    ++_eventRequest;
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    final repository = widget.eventRepository;
    final tripId = widget.tripId;
    final request = ++_eventRequest;
    setState(() {
      _loadingEvents = true;
      _eventError = null;
    });
    if (repository == null) {
      setState(() => _loadingEvents = false);
      return;
    }
    try {
      final events = await repository.overview(tripId);
      MediaCounts? counts;
      final eventMedia = <String, MediaCounts>{};
      var mediaFailed = false;
      if (widget.mediaRepository case final media?) {
        try {
          counts = await media.tripCounts(tripId);
          final ids = events.recent.map((e) => e.id).toList();
          final images = await media.imageSummaries(tripId, ids);
          final videos = await media.videoSummaries(tripId, ids);
          for (final id in ids) {
            eventMedia[id] = MediaCounts(
              images: images[id]!.count,
              videos: videos[id]!.count,
            );
          }
        } catch (_) {
          counts = null;
          mediaFailed = true;
        }
      }
      if (!mounted || request != _eventRequest || widget.tripId != tripId) {
        return;
      }
      setState(() {
        _events = events;
        _mediaCounts = counts;
        _eventMedia = eventMedia;
        _mediaFailed = mediaFailed;
        _loadingEvents = false;
      });
    } catch (error) {
      if (!mounted || request != _eventRequest || widget.tripId != tripId) {
        return;
      }
      setState(() {
        _eventError = error;
        _loadingEvents = false;
        if (error is PlaceEventTripNotFoundException) _tripMissing = true;
      });
    }
  }

  /// 补记、编辑、详情和时间线返回后重读，保留原页和同一旅程的滚动位置
  Future<void> _openEvents(String path) async {
    if (_isSubmitting) return;
    final tripId = widget.tripId;
    await context.push(path);
    if (!mounted || widget.tripId != tripId) return;
    setState(() {
      _trip = null;
    });
    _loadEvents();
    _trackingKey.currentState?.refresh();
  }

  Future<void> _changeStatus(Future<Trip> Function() operation) async {
    if (_isSubmitting) return;
    final tripId = widget.tripId;
    setState(() => _isSubmitting = true);
    try {
      final trip = await operation();
      if (!mounted || widget.tripId != tripId) return;
      // 旅程事务已提交，立即按数据库事实展示，再处理独立的原生服务
      setState(() {
        _trip = Future.value(trip);
        if (trip.status != TripStatus.active) _startRequestedAt = null;
      });
      final tracking = widget.trackingRepository;
      if (tracking != null) {
        try {
          if (trip.status == TripStatus.active) {
            if (TrackingRepository.isSupported &&
                await tracking.isEnabled(trip.id)) {
              if (!mounted || widget.tripId != tripId) return;
              setState(() => _startRequestedAt = DateTime.now());
              await tracking.start(trip.id);
            }
          } else {
            await tracking.stop(trip.id);
          }
        } catch (error) {
          if (mounted && widget.tripId == tripId) {
            setState(() => _startRequestedAt = null);
            final action = trip.status == TripStatus.active
                ? '继续'
                : trip.status == TripStatus.paused
                ? '暂停'
                : '结束';
            _message('旅程已$action，轨迹服务处理失败：${_errorText(error)}');
          }
        } finally {
          if (mounted && widget.tripId == tripId) {
            _trackingKey.currentState?.refresh();
          }
        }
      }
    } catch (error) {
      if (!mounted || widget.tripId != tripId) return;
      if (error is TripNotFoundException) setState(() => _tripMissing = true);
      _message(_errorText(error));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// 三个确认操作共用提交锁，防止快速点击叠加对话框和业务请求
  Future<bool> _confirm(String title, String content, String action) async {
    if (_isSubmitting) return false;
    setState(() => _isSubmitting = true);
    try {
      return await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(title),
              content: Text(content),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(action),
                ),
              ],
            ),
          ) ==
          true;
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _startTracking() async {
    final tracking = widget.trackingRepository;
    final tripId = widget.tripId;
    if (tracking == null || !TrackingRepository.isSupported || _isSubmitting) {
      return;
    }
    // 开启和中断恢复都要求用户明确确认，页面导航本身不启动服务
    final confirmed = await _confirm(
      '开始记录轨迹？',
      '开始后，离开页面或锁屏仍会记录位置并保存在本机，直到你暂停或结束旅程。',
      '开始记录',
    );
    if (!confirmed || !mounted || widget.tripId != tripId) return;
    setState(() {
      _isSubmitting = true;
      _startRequestedAt = DateTime.now();
    });
    try {
      await tracking.start(tripId);
    } catch (error) {
      if (mounted && widget.tripId == tripId) {
        setState(() => _startRequestedAt = null);
        _message('轨迹未开始：${_errorText(error)}');
      }
    } finally {
      if (mounted && widget.tripId == tripId) {
        _trackingKey.currentState?.refresh();
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _confirmEnd() async {
    final tripId = widget.tripId;
    // 结束仍提交旅程事务，不能仅停止服务
    final confirmed = await _confirm('结束这段旅程？', '结束后不能继续或暂停', '确认结束');
    if (confirmed && mounted && widget.tripId == tripId) {
      await _changeStatus(() => widget.repository.end(tripId));
    }
  }

  Future<void> _confirmDelete(Trip trip) async {
    // 保留既有删除语义及明确确认
    final confirmed = await _confirm(
      '删除这段旅程？',
      widget.repository.cleanup == null
          ? '“${trip.title}”及其地点和文字记录将不再显示。\n\n当前没有恢复入口，本次操作不会清理磁盘空间。'
          : '“${trip.title}”及其地点和文字记录将不再显示。\n\n删除后无法恢复。本应用保存且不再使用的照片、视频及缩略图会清理，系统相册原件不受影响；使用中或失败文件可稍后重试。',
      '删除旅程',
    );
    if (!confirmed || !mounted || widget.tripId != trip.id) return;
    setState(() => _isSubmitting = true);
    try {
      await widget.repository.deleteEnded(trip.id);
      if (!mounted) return;
      _message('旅程已删除。${widget.repository.cleanup?.lastResult?.message ?? ''}');
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/journey-list');
      }
    } catch (error) {
      if (mounted) _message(_errorText(error));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _message(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  void _goBack() {
    if (_isSubmitting) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/journey-list');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Trip>(
    key: ValueKey(widget.tripId),
    // 在构建帧创建并订阅读取，快速失败也由 FutureBuilder 接管
    future: _trip ??= widget.repository.getById(widget.tripId),
    builder: (context, snapshot) {
      final trip = _tripMissing || snapshot.hasError ? null : snapshot.data;
      return PopScope(
        canPop: !_isSubmitting,
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: _isSubmitting ? null : _goBack,
              tooltip: '返回',
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(trip?.status == TripStatus.ended ? '旅程摘要' : '当前旅程'),
          ),
          body: _buildBody(snapshot),
          bottomNavigationBar: trip == null ? null : _buildActions(trip),
        ),
      );
    },
  );

  Widget _buildBody(AsyncSnapshot<Trip> snapshot) {
    if (_tripMissing || snapshot.hasError) {
      final removed = _tripMissing || snapshot.error is TripNotFoundException;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(removed ? '这段旅程已不存在或已删除' : '旅程暂时没有读取成功'),
              TextButton(
                onPressed: removed
                    ? () => context.go('/journey-list')
                    : () => setState(() {
                        _trip = null;
                        _loadEvents();
                      }),
                child: Text(removed ? '返回旅程列表' : '重新读取'),
              ),
            ],
          ),
        ),
      );
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    final trip = snapshot.data!;
    final recent = _eventError == null ? _events?.recent : null;
    final latest = recent?.firstOrNull;
    return ListView(
      key: PageStorageKey('record-${trip.id}'),
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          key: const Key('journey-map-placeholder'),
          color: const Color(0xFFE8EEF1),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: [
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.map_outlined, size: 28, color: AppTheme.muted),
                  SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      '旅程地图暂未接入',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                onPressed: _isSubmitting ? null : () => _openEvents('/map'),
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('查看当前位置'),
              ),
              const Text(
                '当前位置工具，不是本旅程路线',
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppTheme.spacing),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                trip.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  Text(
                    _statusText(trip.status),
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '开始 ${formatJourneyDateTime(trip.startedAt, trip.timeZone)}',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
              if (trip.status == TripStatus.ended) ...[
                const SizedBox(height: 6),
                const Text(
                  '结束时间',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                Text(
                  trip.endedAt == null
                      ? '未知'
                      : formatJourneyDateTime(trip.endedAt!, trip.timeZone),
                ),
              ],
              const SizedBox(height: 16),
              // 摘要组件自行刷新，正文和地点概览保持原位
              JourneyTrackingCard(
                key: _trackingKey,
                trip: trip,
                repository: widget.trackingRepository,
                submitting: _isSubmitting,
                startRequestedAt: _startRequestedAt,
                onStart: _startTracking,
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            color: AppTheme.primary,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              '当前地点未识别',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '自动地点识别暂未接入，可手动补记',
                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                      ),
                      if (latest != null) ...[
                        const Divider(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '最近地点记录',
                                    style: TextStyle(
                                      color: AppTheme.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    latest.placeName,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (latest.source == PlaceEventSource.manual)
                              TextButton(
                                onPressed: _isSubmitting
                                    ? null
                                    : () => _openEvents(
                                        '/journeys/${trip.id}/events/${latest.id}/edit',
                                      ),
                                child: const Text('修正'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: _Statistic(
                      icon: Icons.route_outlined,
                      label: '已走里程',
                      value: '—',
                      hint: '暂不可用',
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Statistic(
                      key: const Key('event-statistic'),
                      icon: Icons.location_on_outlined,
                      label: '地点事件',
                      value: _eventError == null && _events != null
                          ? '${_events!.total}'
                          : '—',
                      hint: _eventError != null
                          ? '读取失败'
                          : _events != null
                          ? '有效记录'
                          : _loadingEvents
                          ? '读取中'
                          : '暂不可用',
                      color: const Color(0xFF7866ED),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Statistic(
                      icon: Icons.photo_outlined,
                      label: '本机素材',
                      value: _mediaCounts == null
                          ? '—'
                          : '${_mediaCounts!.total}',
                      hint: _mediaFailed
                          ? '读取失败'
                          : _mediaCounts == null
                          ? '暂未接入'
                          : '${_mediaCounts!.images} 照片 / ${_mediaCounts!.videos} 视频',
                      color: Color(0xFFF34B72),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                '地点事件',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                '最近 5 条 · 按到达时间倒序',
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
              const SizedBox(height: 12),
              if (_loadingEvents && _events == null)
                const Center(child: CircularProgressIndicator())
              else if (_eventError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        const Text('地点记录读取失败，数量暂时无法确认'),
                        TextButton(
                          onPressed: _loadEvents,
                          child: const Text('重试读取地点记录'),
                        ),
                      ],
                    ),
                  ),
                )
              else if (recent == null)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('地点记录暂不可用，仍可通过时间线查看和补记'),
                  ),
                )
              else if (recent.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.add_location_alt_outlined,
                          color: AppTheme.muted,
                          size: 32,
                        ),
                        SizedBox(height: 8),
                        Text('还没有地点记录'),
                        Text(
                          '手动补记，让这一路留下更多记忆',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              else
                for (final event in recent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _EventCard(
                      key: ValueKey('record-event-${event.id}'),
                      event: event,
                      timeZone: trip.timeZone,
                      mediaCounts: _eventMedia[event.id],
                      onTap: _isSubmitting
                          ? null
                          : () => _openEvents(
                              '/journeys/${trip.id}/events/${event.id}',
                            ),
                    ),
                  ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () => _openEvents('/journeys/${trip.id}/events'),
                icon: const Icon(Icons.format_list_bulleted),
                label: const Text('查看地点时间线'),
              ),
              const SizedBox(height: 4),
              const Text(
                '查看全部地点记录',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActions(Trip trip) => Material(
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            if (trip.status != TripStatus.ended) ...[
              Expanded(
                child: FilledButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => _changeStatus(
                          () => trip.status == TripStatus.active
                              ? widget.repository.pause(trip.id)
                              : widget.repository.resume(trip.id),
                        ),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.background,
                    foregroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 56),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        trip.status == TripStatus.active
                            ? Icons.pause
                            : Icons.play_arrow,
                      ),
                      Text(
                        trip.status == TripStatus.active ? '暂停旅程' : '继续旅程',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _isSubmitting ? null : _confirmEnd,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF14245),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 56),
                  ),
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text('结束旅程'),
                ),
              ),
            ] else
              Expanded(
                flex: 3,
                child: OutlinedButton.icon(
                  onPressed: _isSubmitting ? null : () => _confirmDelete(trip),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('删除旅程'),
                ),
              ),
            const SizedBox(width: 10),
            SizedBox(
              width: 76,
              child: FilledButton(
                onPressed: _isSubmitting
                    ? null
                    : () => _openEvents('/journeys/${trip.id}/events/new'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 56),
                ),
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add),
                    Text('手动补记', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// 三项统计共用相同层级，未知能力保持破折号而非假零
class _Statistic extends StatelessWidget {
  const _Statistic({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    required this.color,
    super.key,
  });
  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final Color color;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: Column(
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppTheme.muted),
          ),
          Text(
            hint,
            style: const TextStyle(fontSize: 11, color: AppTheme.muted),
          ),
        ],
      ),
    ),
  );
}

/// 最近地点卡只展示真实元数据，不从无离开时间的记录推断当前停留
class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.timeZone,
    required this.onTap,
    this.mediaCounts,
    super.key,
  });
  final PlaceEvent event;
  final String timeZone;
  final VoidCallback? onTap;
  final MediaCounts? mediaCounts;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 48,
              height: 56,
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.photo_outlined, color: AppTheme.muted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.placeName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    formatJourneyDateTime(event.arrivedAt, timeZone),
                    style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                  Text(
                    event.departedAt == null
                        ? '离开时间未填写'
                        : '离开 ${formatJourneyDateTime(event.departedAt!, timeZone)}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        placeCategoryLabel(event.category),
                        style: const TextStyle(color: AppTheme.primary),
                      ),
                      Text(
                        event.source == PlaceEventSource.manual
                            ? '手动记录'
                            : '自动记录',
                      ),
                      Text(
                        event.confirmation == PlaceEventConfirmation.confirmed
                            ? '已确认'
                            : '待确认',
                      ),
                    ],
                  ),
                  Text(
                    mediaCounts?.label ?? '媒体数量未读取',
                    style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              event.confirmation == PlaceEventConfirmation.confirmed
                  ? Icons.check_circle
                  : Icons.help_outline,
              color: event.confirmation == PlaceEventConfirmation.confirmed
                  ? AppTheme.primary
                  : AppTheme.muted,
              size: 20,
            ),
          ],
        ),
      ),
    ),
  );
}

String _statusText(TripStatus status) => switch (status) {
  TripStatus.active => '进行中',
  TripStatus.paused => '已暂停',
  TripStatus.ended => '已结束',
};

String _errorText(Object error) {
  if (error is PlatformException) return error.message ?? error.code;
  return error.toString();
}
