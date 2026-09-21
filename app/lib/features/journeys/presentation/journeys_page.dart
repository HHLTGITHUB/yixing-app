import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../data/trip_repository.dart';
import '../domain/trip.dart';

class JourneysPage extends StatefulWidget {
  const JourneysPage({required this.repository, super.key});
  final TripRepository repository;

  @override
  State<JourneysPage> createState() => _JourneysPageState();
}

class _JourneysPageState extends State<JourneysPage> {
  // 保存本次查询，界面重绘时不重复访问磁盘
  late Future<({Trip? current, List<Trip> history})> _trips;

  @override
  void initState() {
    super.initState();
    _trips = _loadTrips();
  }

  Future<({Trip? current, List<Trip> history})> _loadTrips() async {
    final current = await widget.repository.getCurrent();
    final history = await widget.repository.listEnded();
    return (current: current, history: history);
  }

  Future<void> _open(String path) async {
    await context.push(path);
    if (!mounted) return;
    setState(() {
      _trips = _loadTrips();
    });
  }

  Future<void> _createJourney() async {
    final tripId = await context.push<String>('/journeys/new');
    if (!mounted) return;
    setState(() {
      _trips = _loadTrips();
    });
    if (tripId == null) return;

    // 创建页返回旅程 ID 后立即进入详情，返回首页时再刷新一次
    await context.push('/journeys/$tripId');
    if (!mounted) return;
    setState(() {
      _trips = _loadTrips();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('忆行')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            '把沿途的风景，\n慢慢留下',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 12),
          const Text('一次远行，一段散步，都是值得收藏的日子'),
          const SizedBox(height: 28),
          FutureBuilder<({Trip? current, List<Trip> history})>(
            future: _trips,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Column(
                  children: [
                    const Text('旅程暂时没有读取成功'),
                    TextButton(
                      onPressed: () => setState(() {
                        _trips = _loadTrips();
                      }),
                      child: const Text('重新读取'),
                    ),
                  ],
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final current = snapshot.data!.current;
              final history = snapshot.data!.history;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (current == null)
                    FilledButton.icon(
                      onPressed: _createJourney,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('创建一段旅程'),
                    )
                  else ...[
                    Text('当前旅程', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.route_outlined),
                        title: Text(current.title),
                        subtitle: Text(_statusText(current.status)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open('/journeys/${current.id}'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => _open('/journeys/${current.id}'),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      label: Text(
                        current.status == TripStatus.paused ? '继续旅程' : '进入旅程',
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text('当前仅保存旅程信息，尚未记录位置'),
                  const SizedBox(height: 40),
                  Text('走过的日子', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 16),
                  if (history.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 40,
                          horizontal: 24,
                        ),
                        child: Column(
                          children: [
                            Icon(Icons.route_outlined, size: 44),
                            SizedBox(height: 16),
                            Text('还没有已结束的旅程'),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final trip in history)
                      ListTile(
                        leading: const Icon(Icons.route_outlined),
                        title: Text(trip.title),
                        subtitle: const Text('已结束'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open('/journeys/${trip.id}'),
                      ),
                ],
              );
            },
          ),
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
