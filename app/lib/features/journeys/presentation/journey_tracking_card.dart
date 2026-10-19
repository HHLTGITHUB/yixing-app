import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../tracking/data/tracking_repository.dart';
import '../domain/journey_time.dart';
import '../domain/trip.dart';

/// 采集摘要单独刷新，不重建记录页或重复查询地点事件
class JourneyTrackingCard extends StatefulWidget {
  const JourneyTrackingCard({
    required this.trip,
    required this.repository,
    required this.submitting,
    required this.startRequestedAt,
    required this.onStart,
    super.key,
  });

  final Trip trip;
  final TrackingRepository? repository;
  final bool submitting;
  final DateTime? startRequestedAt;
  final VoidCallback onStart;

  @override
  State<JourneyTrackingCard> createState() => JourneyTrackingCardState();
}

class JourneyTrackingCardState extends State<JourneyTrackingCard> {
  TrackingSummary? _summary;
  Object? _error;
  bool _loading = true;
  // 每次读取的代数，桥接迟到结果不能覆盖更新后的旅程
  int _request = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_loading && (ModalRoute.of(context)?.isCurrent ?? true)) refresh();
    });
  }

  @override
  void didUpdateWidget(JourneyTrackingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id ||
        oldWidget.repository != widget.repository) {
      _summary = null;
      refresh();
    }
  }

  /// 旅程操作完成后由详情页刷新，自动轮询也只更新本卡片
  Future<void> refresh() async {
    final repository = widget.repository;
    final tripId = widget.trip.id;
    final request = ++_request;
    if (repository == null) {
      _loading = false;
      return;
    }
    setState(() => _loading = true);
    try {
      final summary = await repository.summary(tripId);
      if (!mounted || request != _request || widget.trip.id != tripId) return;
      setState(() {
        _summary = summary;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request || widget.trip.id != tripId) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    ++_request;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final summary = _summary;
    final supported = TrackingRepository.isSupported;
    final waiting =
        widget.startRequestedAt != null &&
        DateTime.now().difference(widget.startRequestedAt!) <
            const Duration(seconds: 30);
    final String state;
    if (trip.status == TripStatus.ended) {
      state = '旅程已结束';
    } else if (trip.status == TripStatus.paused) {
      state = '旅程已暂停';
    } else if (widget.repository == null) {
      state = '位置未开始记录';
    } else if (_error != null) {
      state = '轨迹摘要读取失败，请稍后重试';
    } else if (summary == null) {
      state = '正在读取采集状态';
    } else if (summary.statusError != null) {
      state = '采集状态无法确认，请稍后重试';
    } else if (!supported) {
      state = '当前平台可查看摘要和手动记录';
    } else if (waiting || (summary.running && summary.state == 'STARTING')) {
      state = '正在启动或等待首个位置';
    } else if (!summary.enabled) {
      state = '位置未开始记录';
    } else if (summary.running && summary.state == 'RECORDING') {
      state = '正在记录';
    } else {
      state = '记录中断，请在前台确认继续';
    }
    final canStart =
        supported &&
        !_loading &&
        widget.repository != null &&
        trip.status == TripStatus.active &&
        summary != null &&
        _error == null &&
        summary.statusError == null &&
        !summary.running &&
        !waiting;
    final retry = _error != null || summary?.statusError != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.route_outlined, color: AppTheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_loading && summary == null)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (widget.repository == null) ...[
              const SizedBox(height: 8),
              const Text(
                '当前支持手动地点记录，尚未采集位置',
                style: TextStyle(color: AppTheme.muted),
              ),
            ],
            if (summary != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('已保存点数'),
                      Text('  ${_error == null ? summary.count : '—'}'),
                    ],
                  ),
                  Text('记录段数  ${_error == null ? summary.segments : '—'}'),
                ],
              ),
              if (summary.lastAt != null)
                Text(
                  '最后保存：${formatJourneyDateTime(DateTime.fromMillisecondsSinceEpoch(summary.lastAt!, isUtc: true), trip.timeZone)}',
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              if (summary.error != null && !summary.running)
                Text('中断原因：${summary.error}'),
              if (summary.statusError != null)
                Text('状态查询失败：${summary.statusError}'),
            ],
            if (!supported && widget.repository != null)
              const Text(
                '当前平台仅支持查看轨迹摘要，轨迹采集暂仅支持 Android',
                style: TextStyle(fontSize: 12, color: AppTheme.muted),
              ),
            if (canStart) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: widget.submitting ? null : widget.onStart,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(summary.enabled ? '确认继续记录' : '开始记录轨迹'),
              ),
            ],
            if (retry)
              TextButton(
                onPressed: _loading ? null : refresh,
                child: const Text('重试读取采集状态'),
              ),
          ],
        ),
      ),
    );
  }
}
