import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';

class PlaceTimelinePage extends StatefulWidget {
  const PlaceTimelinePage({
    required this.tripRepository,
    required this.eventRepository,
    required this.tripId,
    super.key,
  });

  final TripRepository tripRepository;
  final PlaceEventRepository eventRepository;
  final String tripId;

  @override
  State<PlaceTimelinePage> createState() => _PlaceTimelinePageState();
}

class _PlaceTimelinePageState extends State<PlaceTimelinePage> {
  Trip? _trip;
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

  Future<void> _loadOverview({JourneyDate? preferredDate}) async {
    final request = ++_overviewRequest;
    ++_loadMoreRequest;
    setState(() {
      _loadingOverview = true;
      _overviewError = null;
      _loadingMore = false;
      _loadMoreError = null;
    });
    try {
      final trip = await widget.tripRepository.getById(widget.tripId);
      final dates = await widget.eventRepository.listDates(widget.tripId);
      if (!mounted || request != _overviewRequest) return;
      final previousDate = _selectedDate;
      final selectedDate = switch (preferredDate) {
        final value? when dates.contains(value) => value,
        _ when previousDate != null && dates.contains(previousDate) =>
          previousDate,
        _ when dates.isNotEmpty => dates.first,
        _ => null,
      };
      setState(() {
        _trip = trip;
        _dates = dates;
        _selectedDate = selectedDate;
        _events = const [];
        _nextCursor = null;
        _loadingOverview = false;
        _listError = null;
        _loadMoreError = null;
      });
      if (selectedDate != null) await _loadDate(selectedDate);
    } catch (error) {
      if (!mounted || request != _overviewRequest) return;
      setState(() {
        _loadingOverview = false;
        _overviewError = error;
      });
    }
  }

  Future<void> _loadDate(JourneyDate date) async {
    final request = ++_dateRequest;
    ++_loadMoreRequest;
    setState(() {
      _selectedDate = date;
      _loadingDate = true;
      _listError = null;
      _loadMoreError = null;
      _loadingMore = false;
      _events = const [];
      _nextCursor = null;
    });
    try {
      final page = await widget.eventRepository.listByDate(widget.tripId, date);
      if (!mounted || request != _dateRequest || _selectedDate != date) return;
      setState(() {
        _events = page.items;
        _nextCursor = page.nextCursor;
        _loadingDate = false;
      });
    } catch (error) {
      if (!mounted || request != _dateRequest || _selectedDate != date) return;
      setState(() {
        _loadingDate = false;
        _listError = error;
      });
    }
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
      if (!mounted ||
          request != _loadMoreRequest ||
          _selectedDate != selectedDate) {
        return;
      }
      setState(() {
        _events = [..._events, ...page.items];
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_trip == null ? '地点时间线' : '${_trip!.title} · 地点'),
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
            ? () => context.go('/journeys')
            : _loadOverview,
      );
    }
    final trip = _trip!;
    if (_dates.isEmpty) {
      return _MessageState(
        icon: Icons.location_on_outlined,
        message: '还没有地点记录\n可以补记旅途中到过的一站',
        actionLabel: journeyTimeZoneOffset(trip.timeZone) == null
            ? null
            : '补记这一站',
        onAction: journeyTimeZoneOffset(trip.timeZone) == null
            ? null
            : _addEvent,
      );
    }

    return Column(
      children: [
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
                onSelected: (_) => _loadDate(date),
              );
            },
          ),
        ),
        Expanded(child: _buildEventList(trip)),
      ],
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
            ? () => context.go('/journeys')
            : () => _loadDate(_selectedDate!),
      );
    }
    if (_loadMoreError is TripNotFoundException ||
        _loadMoreError is PlaceEventTripNotFoundException) {
      return _MessageState(
        message: '这段旅程已不存在或已删除',
        actionLabel: '返回旅程列表',
        onAction: () => context.go('/journeys'),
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
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      itemCount: _events.length + extraCount,
      itemBuilder: (context, index) {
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
  });

  final PlaceEvent event;
  final String timeZone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = _eventPreview(event);
    return Card(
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
                      event.source == PlaceEventSource.manual ? '手动记录' : '自动记录',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('到达 ${formatJourneyDateTime(event.arrivedAt, timeZone)}'),
              Text(
                event.departedAt == null
                    ? '离开时间未填写'
                    : '离开 ${formatJourneyDateTime(event.departedAt!, timeZone)}',
              ),
              if (preview != null) ...[
                const SizedBox(height: 8),
                Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ],
          ),
        ),
      ),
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
