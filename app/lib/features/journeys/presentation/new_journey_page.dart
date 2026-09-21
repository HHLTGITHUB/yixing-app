import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/trip_repository.dart';

class NewJourneyPage extends StatefulWidget {
  const NewJourneyPage({required this.repository, super.key});

  final TripRepository repository;

  @override
  State<NewJourneyPage> createState() => _NewJourneyPageState();
}

class _NewJourneyPageState extends State<NewJourneyPage> {
  // 旅程名称需要在保存失败后继续保留
  final TextEditingController _titleController = TextEditingController();
  bool _isSaving = false;
  String? _errorText;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      // 当前阶段没有时区插件，按工程约定先保存固定 IANA 时区
      final trip = await widget.repository.create(
        _titleController.text,
        timeZone: 'Asia/Shanghai',
      );
      if (!mounted) return;
      context.pop(trip.id);
    } on OpenTripExistsException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已有未结束的旅程，已为你打开')));
      context.pop(error.trip.id);
    } on TripRepositoryException catch (error) {
      if (!mounted) return;
      setState(() => _errorText = error.message);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('这次，想去哪儿')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _titleController,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: '给旅程起个名字',
                hintText: '比如：周末去看海',
                errorText: _errorText,
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
            ),
            const SizedBox(height: 12),
            const Text('当前仅保存旅程信息，尚未记录位置'),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _isSaving ? null : _create,
              child: _isSaving
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('创建旅程'),
            ),
          ],
        ),
      ),
    );
  }
}
