import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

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
    super.key,
  });

  final TripRepository tripRepository;
  final PlaceEventRepository eventRepository;
  final String tripId;
  final String eventId;

  @override
  State<PlaceEventDetailPage> createState() => _PlaceEventDetailPageState();
}

class _PlaceEventDetailPageState extends State<PlaceEventDetailPage> {
  late Future<({Trip trip, PlaceEvent event})> _record;
  PlaceEvent? _currentEvent;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _record = _load();
  }

  Future<({Trip trip, PlaceEvent event})> _load() async {
    final trip = await widget.tripRepository.getById(widget.tripId);
    final event = await widget.eventRepository.getById(
      widget.tripId,
      widget.eventId,
    );
    if (mounted) _currentEvent = event;
    return (trip: trip, event: event);
  }

  Future<void> _edit() async {
    final event = await context.push<PlaceEvent>(
      '/journeys/${widget.tripId}/events/${widget.eventId}/edit',
    );
    if (!mounted || event == null) return;
    setState(() {
      _currentEvent = event;
      _record = _load();
    });
  }

  Future<void> _confirmDelete() async {
    if (_deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条地点记录？'),
        content: const Text('删除后不会再出现在时间线中'),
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
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deleted = await widget.eventRepository.delete(
        widget.tripId,
        widget.eventId,
      );
      if (!mounted) return;
      context.pop(deleted);
    } on PlaceEventRepositoryException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _deleting = false);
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
          title: const Text('这一站'),
          actions: [
            if (snapshot.data?.event.source == PlaceEventSource.manual)
              IconButton(
                onPressed: _deleting ? null : _edit,
                tooltip: '编辑地点记录',
                icon: const Icon(Icons.edit_outlined),
              ),
            if (snapshot.hasData)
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
                  ? () => context.go('/journeys')
                  : () => setState(() => _record = _load()),
              child: Text(tripWasRemoved ? '返回旅程列表' : '重新读取'),
            ),
          ],
        ),
      );
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    final trip = snapshot.data!.trip;
    final event = snapshot.data!.event;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
      children: [
        Text(event.placeName, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 24),
        _DetailLine(label: '分类', value: placeCategoryLabel(event.category)),
        _DetailLine(
          label: '来源',
          value: event.source == PlaceEventSource.manual ? '手动记录' : '自动记录',
        ),
        _DetailLine(
          label: '到达时间',
          value: formatJourneyDateTime(event.arrivedAt, trip.timeZone),
        ),
        _DetailLine(
          label: '离开时间',
          value: event.departedAt == null
              ? '未填写'
              : formatJourneyDateTime(event.departedAt!, trip.timeZone),
        ),
        _DetailLine(label: '备忘录', value: event.memo ?? '未填写'),
        _DetailLine(label: '个人评价', value: event.review ?? '未填写'),
        if (_deleting) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Text(value),
        ],
      ),
    );
  }
}
