import 'package:flutter/material.dart';

import '../data/trip_repository.dart';
import '../domain/trip.dart';

/// 历史和旅记共用同一手动标签编辑入口，返回 true 后由调用页重读真实数据
Future<bool?> editTripCity(
  BuildContext context,
  TripRepository repository,
  Trip trip,
) => showDialog<bool>(
  context: context,
  builder: (_) => _CityEditor(repository: repository, trip: trip),
);

class _CityEditor extends StatefulWidget {
  const _CityEditor({required this.repository, required this.trip});
  final TripRepository repository;
  final Trip trip;
  @override
  State<_CityEditor> createState() => _CityEditorState();
}

class _CityEditorState extends State<_CityEditor> {
  late final _text = TextEditingController(text: widget.trip.cityName ?? '');
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save({bool clear = false}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.setCity(
        widget.trip.id,
        clear ? null : _text.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is TripRepositoryException
              ? error.message
              : '城市标签未保存，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('标注旅程城市'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('为整段旅程手动标注一个城市。多城市旅程可留空，不会自动识别或获取位置。'),
            const SizedBox(height: 16),
            TextField(
              key: const Key('trip-city-field'),
              controller: _text,
              enabled: !_saving,
              maxLength: 40,
              decoration: InputDecoration(
                labelText: '城市标签（可留空）',
                errorText: _error,
              ),
              onSubmitted: (_) => _save(),
            ),
            if (_saving) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        if (widget.trip.cityName != null)
          TextButton(
            onPressed: _saving ? null : () => _save(clear: true),
            child: const Text('清除标注'),
          ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('保存城市'),
        ),
      ],
    ),
  );
}
