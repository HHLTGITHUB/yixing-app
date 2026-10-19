import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../media/data/media_repository.dart';
import '../../media/data/thumbnail_cache.dart';
import '../../media/domain/image_media.dart';
import '../../media/presentation/photo_thumbnail.dart';
import '../../media/data/video_cover_cache.dart';
import '../../media/domain/video_media.dart';
import '../../media/presentation/video_cover.dart';

import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';
import '../domain/trip_history.dart';
import 'journey_card.dart';
import 'journey_cover.dart';
import 'cover_selection_page.dart';
import 'trip_city_editor.dart';

class PlaceTimelinePage extends StatefulWidget {
  const PlaceTimelinePage({
    required this.tripRepository,
    required this.eventRepository,
    required this.tripId,
    this.embedded = false,
    this.mediaRepository,
    this.thumbnailCache,
    this.videoCoverCache,
    super.key,
  });

  final TripRepository tripRepository;
  final PlaceEventRepository eventRepository;
  final String tripId;
  // Tab 已展示旅程上下文，嵌入时只省去重复 AppBar
  final bool embedded;
  final MediaRepository? mediaRepository;
  final ThumbnailCache? thumbnailCache;
  final VideoCoverCache? videoCoverCache;

  @override
  State<PlaceTimelinePage> createState() => _PlaceTimelinePageState();
}

class _PlaceTimelinePageState extends State<PlaceTimelinePage> {
  final _scroll = ScrollController();
  late final _fallbackCache = ThumbnailCache.local();
  Map<String, EventImageSummary> _summaries = {};
  Map<String, EventVideoSummary> _videoSummaries = {};
  late final _fallbackVideoCache = VideoCoverCache.production();
  bool _mediaError = false;
  Trip? _trip;
  TripHistoryItem? _historyItem;
  bool _coverError = false;
  List<JourneyDate> _dates = const [];
  JourneyDate? _selectedDate;
  List<PlaceEvent> _events = const [];
  PlaceEventCursor? _nextCursor;
  Object? _overviewError;
  Object? _listError;
  Object? _loadMoreError;
  bool _loadingOverview = true;
  bool _loadingDate = false;
  bool _loadingMore = false;
  int _overviewRequest = 0;
  int _dateRequest = 0;
  // 日期切换和刷新都会递增，旧分页结果不得再更新当前列表
  int _loadMoreRequest = 0;

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  @override
  void didUpdateWidget(covariant PlaceTimelinePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.eventRepository != widget.eventRepository ||
        oldWidget.mediaRepository != widget.mediaRepository) {
      ++_dateRequest;
      _selectedDate = null;
      _events = [];
      _summaries = {};
      _videoSummaries = {};
      _loadOverview();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // 媒体摘要失败单独显示，不把事件读取成功误报为没有照片
  Future<
    ({
      Map<String, EventImageSummary> summaries,
      Map<String, EventVideoSummary> videos,
      bool failed,
    })
  >
  _readSummaries(List<PlaceEvent> events) async {
    if (widget.mediaRepository == null) {
      return (
        summaries: <String, EventImageSummary>{},
        videos: <String, EventVideoSummary>{},
        failed: false,
      );
    }
    try {
      return (
        summaries: await widget.mediaRepository!.imageSummaries(
          widget.tripId,
          events.map((e) => e.id).toList(),
        ),
        videos: await widget.mediaRepository!.videoSummaries(
          widget.tripId,
          events.map((e) => e.id).toList(),
        ),
        failed: false,
      );
    } catch (_) {
      return (
        summaries: <String, EventImageSummary>{},
        videos: <String, EventVideoSummary>{},
        failed: true,
      );
    }
  }

  Future<void> _loadOverview({
    JourneyDate? preferredDate,
    bool preservePosition = false,
  }) async {
    final request = ++_overviewRequest;
    ++_dateRequest;
    final previousCount = _events.length;
    final previousOffset = _scroll.hasClients ? _scroll.offset : 0.0;
    ++_loadMoreRequest;
    setState(() {
      _loadingOverview = _trip == null || !preservePosition;
      _overviewError = null;
      _loadingMore = false;
      _loadMoreError = null;
    });
    try {
      final trip = await widget.tripRepository.getById(widget.tripId);
      final dates = await widget.eventRepository.listDates(widget.tripId);
      dates.sort();
      TripHistoryItem? historyItem;
      var coverError = false;
      try {
        historyItem = (await widget.tripRepository.history.summaries([
          widget.tripId,
        ]))[widget.tripId];
      } catch (_) {
        coverError = true;
      }
      if (!mounted || request != _overviewRequest) return;
      final previousDate = _selectedDate;
      final selectedDate = switch (preferredDate) {
        final value? when dates.contains(value) => value,
        _ when previousDate != null && dates.contains(previousDate) =>
          previousDate,
        _ when dates.isNotEmpty => dates.last,
        _ => null,
      };
      setState(() {
        _trip = trip;
        _historyItem = historyItem;
        _coverError = coverError;
        _dates = dates;
        _selectedDate = selectedDate;
        if (!preservePosition) {
          _events = const [];
          _nextCursor = null;
        }
        _loadingOverview = false;
        _listError = null;
        _loadMoreError = null;
      });
      if (selectedDate != null) {
        await _loadDate(
          selectedDate,
          retainCount: preservePosition && previousDate == selectedDate
              ? previousCount
              : 0,
          retainOffset: preservePosition && previousDate == selectedDate
              ? previousOffset
              : 0,
        );
      }
    } catch (error) {
      if (!mounted || request != _overviewRequest) return;
      setState(() {
        _loadingOverview = false;
        _overviewError = error;
      });
    }
  }

  Future<void> _loadDate(
    JourneyDate date, {
    int retainCount = 0,
    double retainOffset = 0,
  }) async {
    final request = ++_dateRequest;
    ++_loadMoreRequest;
    setState(() {
      _selectedDate = date;
      _loadingDate = retainCount == 0;
      _listError = null;
      _loadMoreError = null;
      _loadingMore = false;
      if (retainCount == 0) {
        _events = const [];
        _summaries = {};
        _videoSummaries = {};
        _nextCursor = null;
      }
    });
    try {
      var page = await widget.eventRepository.listByDate(widget.tripId, date);
      final events = [...page.items];
      // 返回时重读已经加载的页数，保留长列表尾部位置并处理列表缩短
      while (events.length < retainCount && page.nextCursor != null) {
        page = await widget.eventRepository.listByDate(
          widget.tripId,
          date,
          after: page.nextCursor,
        );
        events.addAll(page.items);
        if (!mounted || request != _dateRequest) return;
      }
      final summaries = <String, EventImageSummary>{};
      final videos = <String, EventVideoSummary>{};
      var mediaFailed = false;
      for (var start = 0; start < events.length; start += 50) {
        final read = await _readSummaries(events.skip(start).take(50).toList());
        summaries.addAll(read.summaries);
        videos.addAll(read.videos);
        mediaFailed |= read.failed;
      }
      if (!mounted || request != _dateRequest || _selectedDate != date) return;
      setState(() {
        _events = events;
        _summaries = summaries;
        _videoSummaries = videos;
        _mediaError = mediaFailed;
        _nextCursor = page.nextCursor;
        _loadingDate = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == _dateRequest && _scroll.hasClients) {
          _scroll.jumpTo(
            retainOffset.clamp(0, _scroll.position.maxScrollExtent),
          );
        }
      });
    } catch (error) {
      if (!mounted || request != _dateRequest || _selectedDate != date) return;
      setState(() {
        _loadingDate = false;
        _listError = error;
      });
    }
  }

  /// 主动日期选择优先于尚未返回的概览及偏移恢复
  void _selectDate(JourneyDate date) {
    ++_overviewRequest;
    _loadDate(date);
  }

  Future<void> _loadMore() async {
    final selectedDate = _selectedDate;
    final cursor = _nextCursor;
    if (_loadingMore || selectedDate == null || cursor == null) return;
    final request = ++_loadMoreRequest;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await widget.eventRepository.listByDate(
        widget.tripId,
        selectedDate,
        after: cursor,
      );
      final media = await _readSummaries(page.items);
      if (!mounted ||
          request != _loadMoreRequest ||
          _selectedDate != selectedDate) {
        return;
      }
      setState(() {
        final ids = _events.map((e) => e.id).toSet();
        _events = [..._events, ...page.items.where((e) => ids.add(e.id))];
        _summaries.addAll(media.summaries);
        _videoSummaries.addAll(media.videos);
        _mediaError |= media.failed;
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted ||
          request != _loadMoreRequest ||
          _selectedDate != selectedDate) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _loadMoreError = error;
      });
    }
  }

  Future<void> _addEvent() async {
    final trip = _trip;
    if (trip == null) return;
    if (journeyTimeZoneOffset(trip.timeZone) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该旅程时区暂不支持补记时间，可继续按 UTC 查看')),
      );
      return;
    }
    final event = await context.push<PlaceEvent>(
      '/journeys/${widget.tripId}/events/new',
    );
    if (!mounted || event == null) return;
    // 保存后按旅程时区定位到事件新的到达日期
    await _loadOverview(
      preferredDate: journeyDateFromUtc(event.arrivedAt, trip.timeZone),
    );
  }

  Future<void> _openEvent(PlaceEvent event) async {
    final result = await context.push<PlaceEvent>(
      '/journeys/${widget.tripId}/events/${event.id}',
    );
    if (!mounted) return;
    final trip = _trip;
    await _loadOverview(
      preferredDate: result == null || trip == null
          ? null
          : journeyDateFromUtc(result.arrivedAt, trip.timeZone),
      preservePosition: true,
    );
  }

  Future<void> _openPhoto(ImageMedia media) async {
    await context.push(
      '/journeys/${media.tripId}/events/${media.eventId}/photos/${media.id}',
    );
    if (mounted) await _loadOverview(preservePosition: true);
  }

  Future<void> _openVideo(VideoMedia media) async {
    await context.push(
      '/journeys/${media.tripId}/events/${media.eventId}/videos/${media.id}',
    );
    if (mounted) await _loadOverview(preservePosition: true);
  }

  Future<void> _editCover() async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CoverSelectionPage(
          tripId: widget.tripId,
          repository: widget.tripRepository.history,
          cache: widget.thumbnailCache ?? _fallbackCache,
          selectedId: _historyItem?.coverId,
        ),
      ),
    );
    if (mounted) await _loadOverview(preservePosition: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              leading: BackButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/journey-list');
                  }
                },
              ),
              title: const Text('旅记'),
              actions: [
                TextButton(
                  onPressed: () =>
                      context.push('/journeys/${widget.tripId}/tracks'),
                  child: const Text('轨迹'),
                ),
              ],
            ),
      floatingActionButton: _overviewError == null && _trip != null
          ? FloatingActionButton.extended(
              onPressed: _addEvent,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('补记这一站'),
            )
          : null,
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loadingOverview) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_overviewError != null) {
      final tripWasRemoved =
          _overviewError is TripNotFoundException ||
          _overviewError is PlaceEventTripNotFoundException;
      return _MessageState(
        message: tripWasRemoved ? '这段旅程已不存在或已删除' : '地点时间线暂时没有读取成功',
        actionLabel: tripWasRemoved ? '返回旅程列表' : '重新读取',
        onAction: tripWasRemoved
            ? () => context.go('/journey-list')
            : _loadOverview,
      );
    }
    final trip = _trip!;
    if (_dates.isEmpty) {
      return Column(
        children: [
          _coverHeader(),
          Expanded(
            child: _MessageState(
              icon: Icons.location_on_outlined,
              message: '还没有地点记录\n可以补记旅途中到过的一站',
              actionLabel: journeyTimeZoneOffset(trip.timeZone) == null
                  ? null
                  : '补记这一站',
              onAction: journeyTimeZoneOffset(trip.timeZone) == null
                  ? null
                  : _addEvent,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        _coverHeader(),
        if (!widget.embedded)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${tripStatusLabel(trip.status)} · ${_dates.length} 个记录日',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (journeyTimeZoneOffset(trip.timeZone) == null)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text('该旅程时区暂不支持换算，以下日期和时间按 UTC 展示'),
          ),
        SizedBox(
          height: 64,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            scrollDirection: Axis.horizontal,
            itemCount: _dates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final date = _dates[index];
              return ChoiceChip(
                label: Text(formatJourneyDate(date)),
                selected: date == _selectedDate,
                onSelected: (_) => _selectDate(date),
              );
            },
          ),
        ),
        Expanded(child: _buildEventList(trip)),
      ],
    );
  }

  Future<void> _editCity() async {
    if (_trip == null) return;
    // 共用编辑入口保持同一 tripId，重读时保留日期与滚动上下文
    await editTripCity(context, widget.tripRepository, _trip!);
    if (mounted) await _loadOverview(preservePosition: true);
  }

  /// 空旅记同样提供封面入口，读取失败不能被当作用户未选择
  Widget _coverHeader() {
    // 同一旅程的两个编辑操作并列，给长时间线保留有效视口
    final actionStyle = TextButton.styleFrom(
      textStyle: const TextStyle(fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: JourneyCover(
              item: _historyItem,
              cache: widget.thumbnailCache ?? _fallbackCache,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _trip?.cityName ?? '未标注城市',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_coverError) const Text('封面信息暂不可用'),
                Wrap(
                  children: [
                    TextButton.icon(
                      style: actionStyle,
                      onPressed: _coverError
                          ? () => _loadOverview(preservePosition: true)
                          : _editCover,
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: Text(
                        _coverError
                            ? '重试封面信息'
                            : _historyItem?.coverId == null
                            ? '选择封面'
                            : '更换封面',
                      ),
                    ),
                    TextButton.icon(
                      style: actionStyle,
                      onPressed: _editCity,
                      icon: const Icon(
                        Icons.edit_location_alt_outlined,
                        size: 18,
                      ),
                      label: Text(_trip?.cityName == null ? '标注城市' : '修改城市'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEventList(Trip trip) {
    if (_loadingDate) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_listError != null) {
      final tripWasRemoved =
          _listError is TripNotFoundException ||
          _listError is PlaceEventTripNotFoundException;
      return _MessageState(
        message: tripWasRemoved ? '这段旅程已不存在或已删除' : '这一天的地点暂时没有读取成功',
        actionLabel: tripWasRemoved ? '返回旅程列表' : '重试',
        onAction: tripWasRemoved
            ? () => context.go('/journey-list')
            : () => _loadDate(_selectedDate!),
      );
    }
    if (_loadMoreError is TripNotFoundException ||
        _loadMoreError is PlaceEventTripNotFoundException) {
      return _MessageState(
        message: '这段旅程已不存在或已删除',
        actionLabel: '返回旅程列表',
        onAction: () => context.go('/journey-list'),
      );
    }
    if (_events.isEmpty) {
      return _MessageState(
        message: '这一天还没有地点记录',
        actionLabel: '补记这一站',
        onAction: _addEvent,
      );
    }

    final extraCount = _nextCursor != null || _loadMoreError != null ? 1 : 0;
    return ListView.builder(
      key: const Key('journal-event-list'),
      controller: _scroll,
      scrollCacheExtent: const ScrollCacheExtent.pixels(120),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
      itemCount: _events.length + extraCount + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatJourneyDate(_selectedDate!)} · 时间记录',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_mediaError)
                  TextButton(
                    onPressed: () => _loadOverview(preservePosition: true),
                    child: const Text('照片摘要暂未读取，点此重试'),
                  ),
              ],
            ),
          );
        }
        index--;
        if (index == _events.length + extraCount) {
          return Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(
              _nextCursor != null
                  ? '还有地点待加载'
                  : trip.status == TripStatus.ended
                  ? '本次旅程已结束 · 这一天的记录已读完'
                  : '这一天的记录已读完',
              style: const TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          );
        }
        if (index == _events.length) {
          if (_loadMoreError != null) {
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton(
                onPressed: _loadMore,
                child: const Text('继续加载失败，点此重试'),
              ),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton(
              onPressed: _loadingMore ? null : _loadMore,
              child: _loadingMore
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('继续加载'),
            ),
          );
        }
        final event = _events[index];
        return _EventCard(
          event: event,
          timeZone: trip.timeZone,
          onTap: () => _openEvent(event),
          summary: _summaries[event.id],
          mediaError:
              widget.mediaRepository != null &&
              !_summaries.containsKey(event.id),
          cache: widget.thumbnailCache ?? _fallbackCache,
          onPhoto: _openPhoto,
          videos: _videoSummaries[event.id],
          videoCache: widget.videoCoverCache ?? _fallbackVideoCache,
          onVideo: _openVideo,
        );
      },
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({
    required this.event,
    required this.timeZone,
    required this.onTap,
    required this.summary,
    required this.mediaError,
    required this.cache,
    required this.onPhoto,
    required this.videos,
    required this.videoCache,
    required this.onVideo,
  });

  final PlaceEvent event;
  final String timeZone;
  final VoidCallback onTap;
  final EventImageSummary? summary;
  final bool mediaError;
  final ThumbnailCache cache;
  final Future<void> Function(ImageMedia) onPhoto;
  final EventVideoSummary? videos;
  final VideoCoverCache videoCache;
  final Future<void> Function(VideoMedia) onVideo;

  @override
  Widget build(BuildContext context) {
    final preview = _eventPreview(event);
    final wall = journeyWallTime(event.arrivedAt, timeZone);
    final time =
        '${wall.hour.toString().padLeft(2, '0')}:${wall.minute.toString().padLeft(2, '0')}';
    return Row(
      key: ValueKey('journal-event-${event.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 49,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              children: [
                Text(
                  time,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                const Icon(Icons.circle, color: AppTheme.primary, size: 10),
                Container(
                  width: 2,
                  height: 78,
                  margin: const EdgeInsets.only(top: 8),
                  color: const Color(0xFFE0E7EF),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            event.placeName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Chip(label: Text(placeCategoryLabel(event.category))),
                        Chip(
                          label: Text(
                            event.source == PlaceEventSource.manual
                                ? '手动记录'
                                : '自动记录',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '到达 ${formatJourneyDateTime(event.arrivedAt, timeZone)}',
                    ),
                    Text(
                      event.departedAt == null
                          ? '离开时间未填写'
                          : '离开 ${formatJourneyDateTime(event.departedAt!, timeZone)}',
                    ),
                    if (preview != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    if (summary case final images?) ...[
                      const SizedBox(height: 12),
                      Text(
                        images.count == 0 ? '还没有照片' : '共 ${images.count} 张照片',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                        ),
                      ),
                      if (images.preview.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (var i = 0; i < images.preview.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(
                                child: AspectRatio(
                                  aspectRatio: 1,
                                  child: PhotoThumbnail(
                                    key: ValueKey(
                                      'journal-photo-${images.preview[i].id}',
                                    ),
                                    media: images.preview[i],
                                    cache: cache,
                                    onTap: () => onPhoto(images.preview[i]),
                                  ),
                                ),
                              ),
                            ],
                            for (var i = images.preview.length; i < 3; i++) ...[
                              const SizedBox(width: 6),
                              const Expanded(child: SizedBox()),
                            ],
                          ],
                        ),
                      ],
                    ],
                    if (videos case final videoSummary?) ...[
                      const SizedBox(height: 8),
                      Text(
                        '共 ${videoSummary.count} 段视频',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.muted,
                        ),
                      ),
                      for (final video in videoSummary.preview)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            width: 160,
                            height: 110,
                            child: VideoCover(
                              key: ValueKey('journal-video-${video.id}'),
                              media: video,
                              cache: videoCache,
                              onTap: () => onVideo(video),
                            ),
                          ),
                        ),
                    ],
                    if (mediaError)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          '照片数量未读取',
                          style: TextStyle(fontSize: 12, color: AppTheme.muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.message,
    this.icon = Icons.info_outline,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

String? _eventPreview(PlaceEvent event) {
  final value = event.memo ?? event.review;
  if (value == null) return null;
  final singleLine = value.replaceAll(RegExp(r'\s+'), ' ');
  return singleLine.characters.length <= 80
      ? singleLine
      : '${singleLine.characters.take(80)}…';
}
