import 'package:flutter/material.dart';

import '../data/trip_repository.dart';
import '../domain/trip.dart';

class JourneyDetailPage extends StatefulWidget {
  const JourneyDetailPage({
    required this.repository,
    required this.tripId,
    super.key,
  });

  final TripRepository repository;
  final String tripId;

  @override
  State<JourneyDetailPage> createState() => _JourneyDetailPageState();
}

class _JourneyDetailPageState extends State<JourneyDetailPage> {
  late Future<Trip> _trip;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _trip = widget.repository.getById(widget.tripId);
  }

  Future<void> _changeStatus(Future<Trip> Function() operation) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      final trip = await operation();
      if (!mounted) return;
      setState(() {
        _trip = Future.value(trip);
      });
    } on TripRepositoryException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _confirmEnd() async {
    if (_isSubmitting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('结束这段旅程？'),
        content: const Text('结束后不能继续或暂停'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认结束'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _changeStatus(() => widget.repository.end(widget.tripId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Trip>(
      future: _trip,
      builder: (context, snapshot) {
        final trip = snapshot.data;
        return Scaffold(
          appBar: AppBar(
            title: Text(trip?.status == TripStatus.ended ? '旅程摘要' : '当前旅程'),
          ),
          body: _buildBody(context, snapshot),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, AsyncSnapshot<Trip> snapshot) {
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('旅程暂时没有读取成功'),
            TextButton(
              onPressed: () => setState(() {
                _trip = widget.repository.getById(widget.tripId);
              }),
              child: const Text('重新读取'),
            ),
          ],
        ),
      );
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final trip = snapshot.data!;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(trip.title, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 24),
        _DetailRow(label: '状态', value: _statusText(trip.status)),
        _DetailRow(
          label: '开始时间',
          value: _formatTripTime(trip.startedAt, trip.timeZone),
        ),
        if (trip.endedAt != null)
          _DetailRow(
            label: '结束时间',
            value: _formatTripTime(trip.endedAt!, trip.timeZone),
          ),
        const SizedBox(height: 16),
        const Text('当前仅保存旅程信息，尚未记录位置'),
        if (trip.status != TripStatus.ended) ...[
          const SizedBox(height: 32),
          if (trip.status == TripStatus.active)
            FilledButton.icon(
              onPressed: _isSubmitting
                  ? null
                  : () => _changeStatus(
                      () => widget.repository.pause(widget.tripId),
                    ),
              icon: const Icon(Icons.pause_rounded),
              label: const Text('暂停旅程'),
            )
          else
            FilledButton.icon(
              onPressed: _isSubmitting
                  ? null
                  : () => _changeStatus(
                      () => widget.repository.resume(widget.tripId),
                    ),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('继续旅程'),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _isSubmitting ? null : _confirmEnd,
            icon: const Icon(Icons.stop_rounded),
            label: const Text('结束旅程'),
          ),
        ],
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 88, child: Text(label)),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

String _statusText(TripStatus status) => switch (status) {
  TripStatus.active => '进行中',
  TripStatus.paused => '已暂停',
  TripStatus.ended => '已结束',
};

/// 当前只创建 Asia/Shanghai 旅程，按旅程时区展示保存的 UTC 时间
String _formatTripTime(DateTime value, String timeZone) {
  final isShanghai = timeZone == 'Asia/Shanghai';
  final zoned = isShanghai
      ? value.toUtc().add(const Duration(hours: 8))
      : value.toUtc();
  String twoDigits(int number) => number.toString().padLeft(2, '0');
  final text =
      '${zoned.year}-${twoDigits(zoned.month)}-'
      '${twoDigits(zoned.day)} ${twoDigits(zoned.hour)}:'
      '${twoDigits(zoned.minute)}';
  return isShanghai ? '$text ($timeZone)' : '$text UTC (旅程时区: $timeZone)';
}
