import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/local_record_repository.dart';
import '../domain/local_record_summary.dart';

class LocalRecordPage extends StatefulWidget {
  const LocalRecordPage({required this.repository, super.key});

  final LocalRecordRepository repository;

  @override
  State<LocalRecordPage> createState() => _LocalRecordPageState();
}

class _LocalRecordPageState extends State<LocalRecordPage> {
  LocalRecordSummary? _summary;
  Object? _error;
  bool _loading = true;
  // 避免较早的读取响应覆盖最近一次概览
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary({bool refresh = false}) async {
    final requestId = ++_requestId;
    if (refresh && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // 每次打开本页、重试或从旅程列表返回时读取当前统计
      final summary = await widget.repository.readSummary();
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _summary = summary;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _openJourneys() async {
    await context.push('/journeys');
    if (!mounted) return;
    await _loadSummary(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('本机记录')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('本机记录暂时没有读取成功'),
              TextButton(
                onPressed: () => _loadSummary(refresh: true),
                child: const Text('重新读取'),
              ),
            ],
          ),
        ),
      );
    }

    final summary = _summary!;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('记录概览', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (summary.tripCount == 0 && summary.placeEventCount == 0) ...[
          const Text('还没有本机记录'),
          const SizedBox(height: 8),
        ],
        _CountRow(label: '未删除旅程', count: summary.tripCount),
        _CountRow(label: '未结束旅程', count: summary.openTripCount),
        _CountRow(label: '已结束旅程', count: summary.endedTripCount),
        _CountRow(label: '未删除地点记录', count: summary.placeEventCount),
        const SizedBox(height: 20),
        const Text('旅程列表最多显示最近 50 段已结束旅程'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _openJourneys,
          icon: const Icon(Icons.route_outlined),
          label: const Text('查看旅程'),
        ),
      ],
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text('$count', style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}
