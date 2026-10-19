import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../data/trip_repository.dart';
import '../domain/trip.dart';
import '../domain/trip_history.dart';
import '../../media/data/thumbnail_cache.dart';
import 'journey_card.dart';
import 'trip_selection.dart';

typedef _HomeData = ({
  List<Trip> openTrips,
  List<Trip> history,
  int weeklyTrips,
  int events,
  Map<String, TripHistoryItem> summaries,
});

class JourneysPage extends StatefulWidget {
  const JourneysPage({
    required this.repository,
    required this.selection,
    this.thumbnailCache,
    super.key,
  });
  final TripRepository repository;
  final TripSelection selection;
  final ThumbnailCache? thumbnailCache;

  @override
  State<JourneysPage> createState() => _JourneysPageState();
}

class _JourneysPageState extends State<JourneysPage> {
  late Future<_HomeData> _data;
  bool _opening = false;
  late final _cache = widget.thumbnailCache ?? ThumbnailCache.local();

  @override
  void initState() {
    super.initState();
    _data = _load();
    widget.selection.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.selection.removeListener(_refresh);
    super.dispose();
  }

  Future<_HomeData> _load() async {
    final openTrips = await widget.repository.listOpen();
    final history = await widget.repository.listEnded();
    final stats = await widget.repository.homeStatistics();
    final summaries = await widget.repository.history.summaries(
      history.take(2).map((trip) => trip.id).toList(),
    );
    return (
      openTrips: openTrips,
      history: history,
      weeklyTrips: stats.weeklyTrips,
      events: stats.events,
      summaries: summaries,
    );
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _data = _load();
      });
    }
  }

  Future<void> _openTrip(Trip trip) async {
    if (_opening) return;
    _opening = true;
    widget.selection.select(trip.id);
    await context.push('/journeys/${trip.id}');
    _opening = false;
    _refresh();
  }

  Future<void> _createJourney() async {
    if (_opening) return;
    _opening = true;
    final tripId = await context.push<String>('/journeys/new');
    if (!mounted) return;
    if (tripId != null) {
      widget.selection.select(tripId);
      // 创建仅建立旅程信息，沿用原流程立即进入详情
      await context.push('/journeys/$tripId');
    }
    _opening = false;
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            _refresh();
            // 失败由 FutureBuilder 展示，刷新手势自身不向外泄漏异常
            try {
              await _data;
            } catch (_) {}
          },
          child: ListView(
            key: const PageStorageKey('home'),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.location_on_rounded,
                                color: AppTheme.primary,
                                size: 23,
                              ),
                              SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  '位置未获取',
                                  style: TextStyle(
                                    fontSize: 23,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 8),
                          Text(
                            '☀  天气暂未接入',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '打开地图',
                      onPressed: () => context.push('/map'),
                      icon: const Icon(
                        Icons.map_outlined,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppTheme.spacing),
                child: FutureBuilder<_HomeData>(
                  future: _data,
                  builder: (context, snapshot) {
                    // 等待读取时不展示上一轮数值，失败也不冒充真实零
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Card(
                        child: Padding(
                          padding: EdgeInsets.all(40),
                          child: Column(
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 20),
                              Text('正在读取本机旅程…'),
                            ],
                          ),
                        ),
                      );
                    }
                    if (snapshot.hasError) {
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.cloud_off_outlined,
                                color: AppTheme.muted,
                                size: 36,
                              ),
                              const SizedBox(height: 16),
                              const Text('旅程暂时没有读取成功'),
                              const Text(
                                '统计暂不可用，记录不会因此被清空',
                                style: TextStyle(color: AppTheme.muted),
                              ),
                              TextButton(
                                onPressed: _refresh,
                                child: const Text('重新读取'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final data = snapshot.data!;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _mainCard(data.openTrips),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _stat('${data.weeklyTrips}', '本周旅程'),
                            const SizedBox(width: 10),
                            _stat('—', '总里程 km', note: '暂不可用'),
                            const SizedBox(width: 10),
                            _stat('${data.events}', '地点事件'),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                '最近旅程',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                await context.push('/journey-list');
                                _refresh();
                              },
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('全部'),
                                  Icon(Icons.chevron_right, size: 20),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (data.history.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(28),
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.route_outlined,
                                    size: 34,
                                    color: AppTheme.muted,
                                  ),
                                  SizedBox(height: 12),
                                  Text('还没有已结束的旅程'),
                                  SizedBox(height: 6),
                                  Text(
                                    '出发，去走走',
                                    style: TextStyle(color: AppTheme.muted),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        // 首页只放两张真实摘要卡，更多记录走轻量列表
                        for (final trip in data.history.take(2)) ...[
                          JourneyCard(
                            trip: trip,
                            onTap: () => _openTrip(trip),
                            summary: data.summaries[trip.id],
                            thumbnailCache: _cache,
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mainCard(List<Trip> trips) {
    final conflict = trips.length > 1;
    final trip = trips.length == 1 ? trips.single : null;
    final paused = trip?.status == TripStatus.paused;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              conflict
                  ? '请确认当前旅程'
                  : trip == null
                  ? '准备记录新旅程'
                  : paused
                  ? '旅程已暂停'
                  : '当前旅程',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              conflict
                  ? '检测到多段未结束旅程，请逐一确认并结束多余旅程'
                  : trip?.title ?? '一次远行，一段散步，都是值得收藏的日子',
              style: const TextStyle(fontSize: 14, color: AppTheme.muted),
              maxLines: conflict ? null : 2,
              overflow: conflict ? null : TextOverflow.ellipsis,
            ),
            const SizedBox(height: 16),
            if (conflict)
              for (final item in trips)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.title),
                  subtitle: Text(tripStatusLabel(item.status)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openTrip(item),
                )
            else
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: 15,
                    horizontal: 12,
                  ),
                ),
                onPressed: trip == null
                    ? _createJourney
                    : () => _openTrip(trip),
                icon: Icon(
                  paused
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                  size: 27,
                ),
                label: Text(
                  trip == null
                      ? '开始旅程'
                      : paused
                      ? '查看暂停旅程'
                      : '进入旅程',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              trip == null && !conflict
                  ? '创建后进入详情，可手动开启位置记录'
                  : '旅程状态不代表正在采集，请在详情确认记录状态',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.muted,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label, {String? note}) => Expanded(
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppTheme.muted),
            ),
            Text(
              note ?? ' ',
              style: const TextStyle(fontSize: 10, color: AppTheme.muted),
            ),
          ],
        ),
      ),
    ),
  );
}
