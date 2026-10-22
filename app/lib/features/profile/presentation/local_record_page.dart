import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../data/local_record_repository.dart';
import '../../media/data/local_media_cleanup.dart';
import '../domain/local_record_summary.dart';

class LocalRecordPage extends StatefulWidget {
  const LocalRecordPage({
    required this.repository,
    this.cleanup,
    this.backupAvailable = false,
    super.key,
  });

  final bool backupAvailable;

  final LocalMediaCleanup? cleanup;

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
  bool _cleaning = false;
  String? _cleanupNotice;

  Future<void> _retryCleanup() async {
    if (_cleaning) return;
    setState(() => _cleaning = true);
    final result = await widget.cleanup!.run();
    if (!mounted) return;
    setState(() {
      _cleaning = false;
      _cleanupNotice = result.message;
    });
    await _loadSummary(refresh: true);
  }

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
    await context.push('/journey-list?tab=me');
    if (!mounted) return;
    await _loadSummary(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('本机记录')),
      body: SafeArea(child: _buildBody(context)),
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
      padding: const EdgeInsets.all(AppTheme.spacing),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (widget.cleanup != null) ...[
          const Text('分批检查已删除记录的关联文件；使用中或暂未确认的文件会保留，可再次重试'),
          const SizedBox(height: 8),
          Text(
            _cleanupNotice ??
                widget.cleanup!.lastResult?.message ??
                '已删除记录的文件可在这里重试清理，共享文件会保留',
          ),
          OutlinedButton.icon(
            onPressed: _cleaning ? null : _retryCleanup,
            icon: const Icon(Icons.cleaning_services_outlined),
            label: Text(_cleaning ? '正在清理' : '重试文件清理'),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _openJourneys,
          icon: const Icon(Icons.route_outlined),
          label: const Text('查看旅程'),
        ),
        if (widget.backupAvailable)
          OutlinedButton.icon(
            onPressed: () => context.push('/backup'),
            icon: const Icon(Icons.save_alt),
            label: const Text('本地备份'),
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
