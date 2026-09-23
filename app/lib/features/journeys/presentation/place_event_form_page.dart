import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../data/place_event_repository.dart';
import '../data/trip_repository.dart';
import '../domain/journey_time.dart';
import '../domain/place_event.dart';
import '../domain/trip.dart';

class PlaceEventFormPage extends StatefulWidget {
  const PlaceEventFormPage({
    required this.tripRepository,
    required this.eventRepository,
    required this.tripId,
    this.eventId,
    this.clock,
    super.key,
  });

  final TripRepository tripRepository;
  final PlaceEventRepository eventRepository;
  final String tripId;
  final String? eventId;
  // 正式页面使用系统时间，测试可注入时钟复现跨日回拨
  final DateTime Function()? clock;

  @override
  State<PlaceEventFormPage> createState() => _PlaceEventFormPageState();
}

class _PlaceEventFormPageState extends State<PlaceEventFormPage> {
  final TextEditingController _placeNameController = TextEditingController();
  final TextEditingController _memoController = TextEditingController();
  final TextEditingController _reviewController = TextEditingController();
  late final String _eventId;
  late Future<({Trip trip, PlaceEvent? event})> _record;
  Trip? _trip;
  PlaceEvent? _originalEvent;
  PlaceCategory _category = PlaceCategory.other;
  JourneyDate? _arrivalDate;
  TimeOfDay? _arrivalTime;
  JourneyDate? _departureDate;
  TimeOfDay? _departureTime;
  DateTime? _initialArrivalUtc;
  _FormSnapshot? _initialSnapshot;
  bool _saving = false;
  bool _allowPop = false;
  String? _errorText;

  bool get _editing => widget.eventId != null;

  @override
  void initState() {
    super.initState();
    // 同一表单的保存和重试始终复用一个稳定事件 ID
    _eventId = widget.eventId ?? widget.eventRepository.newEventId();
    _record = _load();
  }

  Future<({Trip trip, PlaceEvent? event})> _load() async {
    final trip = await widget.tripRepository.getById(widget.tripId);
    final event = widget.eventId == null
        ? null
        : await widget.eventRepository.getById(widget.tripId, widget.eventId!);
    if (event != null && event.source != PlaceEventSource.manual) {
      throw const PlaceEventValidationException('自动识别记录暂不支持编辑');
    }
    if (mounted && journeyTimeZoneOffset(trip.timeZone) != null) {
      _initializeForm(trip, event);
    }
    return (trip: trip, event: event);
  }

  void _initializeForm(Trip trip, PlaceEvent? event) {
    _trip = trip;
    _originalEvent = event;
    _placeNameController.text = event?.placeName ?? '';
    _memoController.text = event?.memo ?? '';
    _reviewController.text = event?.review ?? '';
    _category = event?.category ?? PlaceCategory.other;

    final initialArrival = event?.arrivedAt ?? _newEventArrival(trip);
    _initialArrivalUtc = initialArrival;
    final arrivalWall = journeyWallTime(initialArrival, trip.timeZone);
    _arrivalDate = JourneyDate(
      arrivalWall.year,
      arrivalWall.month,
      arrivalWall.day,
    );
    _arrivalTime = TimeOfDay(
      hour: arrivalWall.hour,
      minute: arrivalWall.minute,
    );
    if (event?.departedAt case final departedAt?) {
      final departureWall = journeyWallTime(departedAt, trip.timeZone);
      _departureDate = JourneyDate(
        departureWall.year,
        departureWall.month,
        departureWall.day,
      );
      _departureTime = TimeOfDay(
        hour: departureWall.hour,
        minute: departureWall.minute,
      );
    }
    _initialSnapshot = _snapshot();
  }

  DateTime _newEventArrival(Trip trip) {
    final now = (widget.clock ?? DateTime.now)().toUtc();
    final upperBound = trip.status == TripStatus.ended && trip.endedAt != null
        ? trip.endedAt!
        : now;
    return upperBound.isBefore(trip.startedAt) ? trip.startedAt : upperBound;
  }

  @override
  void dispose() {
    _placeNameController.dispose();
    _memoController.dispose();
    _reviewController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime({required bool departure}) async {
    final trip = _trip;
    if (trip == null) return;
    final currentDate = departure
        ? _departureDate ?? _arrivalDate!
        : _arrivalDate!;
    final currentTime = departure
        ? _departureTime ?? _arrivalTime!
        : _arrivalTime!;
    final firstWall = journeyWallTime(trip.startedAt, trip.timeZone);
    final now = (widget.clock ?? DateTime.now)().toUtc();
    final lastUtc = trip.status == TripStatus.ended && trip.endedAt != null
        ? trip.endedAt!
        : now;
    final lastWall = journeyWallTime(lastUtc, trip.timeZone);
    final firstDate = DateTime(firstWall.year, firstWall.month, firstWall.day);
    final lastDate = DateTime(lastWall.year, lastWall.month, lastWall.day);
    if (lastDate.isBefore(firstDate)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('设备时间早于旅程开始时间，请校正系统时间后重试')));
      return;
    }
    final initialDate = DateTime(
      currentDate.year,
      currentDate.month,
      currentDate.day,
    );
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate.isBefore(firstDate)
          ? firstDate
          : initialDate.isAfter(lastDate)
          ? lastDate
          : initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: currentTime,
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      final date = JourneyDate(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
      );
      if (departure) {
        _departureDate = date;
        _departureTime = pickedTime;
      } else {
        _arrivalDate = date;
        _arrivalTime = pickedTime;
      }
    });
  }

  void _clearDeparture() {
    setState(() {
      _departureDate = null;
      _departureTime = null;
    });
  }

  Future<void> _save() async {
    if (_saving || _trip == null) return;
    final trip = _trip!;
    final arrival = _selectedUtc(
      _arrivalDate!,
      _arrivalTime!,
      trip.timeZone,
      original: _originalEvent?.arrivedAt ?? _initialArrivalUtc,
    );
    final departure = _departureDate == null || _departureTime == null
        ? null
        : _selectedUtc(
            _departureDate!,
            _departureTime!,
            trip.timeZone,
            original: _originalEvent?.departedAt,
          );
    final input = PlaceEventInput(
      placeName: _placeNameController.text,
      category: _category,
      arrivedAt: arrival,
      departedAt: departure,
      memo: _memoController.text,
      review: _reviewController.text,
    );
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      final event = _editing
          ? await widget.eventRepository.update(widget.tripId, _eventId, input)
          : await widget.eventRepository.create(widget.tripId, _eventId, input);
      if (!mounted) return;
      _closeWithResult(event);
    } on PlaceEventRepositoryException catch (error) {
      if (!mounted) return;
      setState(() => _errorText = error.message);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _requestClose() async {
    if (_saving) return;
    if (!_isDirty) {
      _closeWithResult(null);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        content: const Text('返回后，本次填写的内容不会保存'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续填写'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('放弃修改'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) _closeWithResult(null);
  }

  void _closeWithResult(PlaceEvent? event) {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.pop(event);
    });
  }

  bool get _isDirty {
    final initial = _initialSnapshot;
    return initial != null && initial != _snapshot();
  }

  _FormSnapshot _snapshot() => _FormSnapshot(
    placeName: _placeNameController.text,
    category: _category,
    arrivalDate: _arrivalDate,
    arrivalTime: _arrivalTime,
    departureDate: _departureDate,
    departureTime: _departureTime,
    memo: _memoController.text,
    review: _reviewController.text,
  );

  @override
  Widget build(BuildContext context) {
    return PopScope<PlaceEvent?>(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestClose();
      },
      child: FutureBuilder<({Trip trip, PlaceEvent? event})>(
        future: _record,
        builder: (context, snapshot) => Scaffold(
          appBar: AppBar(
            leading: IconButton(
              onPressed: _requestClose,
              tooltip: '返回',
              icon: const Icon(Icons.close),
            ),
            title: Text(_editing ? '编辑这一站' : '补记这一站'),
          ),
          body: _buildBody(snapshot),
        ),
      ),
    );
  }

  Widget _buildBody(AsyncSnapshot<({Trip trip, PlaceEvent? event})> snapshot) {
    if (snapshot.hasError) {
      final tripWasRemoved =
          snapshot.error is TripNotFoundException ||
          snapshot.error is PlaceEventTripNotFoundException;
      final message = switch (snapshot.error) {
        final PlaceEventRepositoryException error => error.message,
        _ => '地点表单暂时没有读取成功',
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tripWasRemoved ? '这段旅程已不存在或已删除' : message,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: tripWasRemoved
                    ? () => context.go('/journeys')
                    : () => setState(() => _record = _load()),
                child: Text(tripWasRemoved ? '返回旅程列表' : '重新读取'),
              ),
            ],
          ),
        ),
      );
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }
    final trip = snapshot.data!.trip;
    if (journeyTimeZoneOffset(trip.timeZone) == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('该旅程时区暂不支持新增或编辑时间，可返回时间线按 UTC 查看'),
        ),
      );
    }
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        12,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 32,
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errorText != null) ...[
            Text(
              _errorText!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const Key('place-name-field'),
            controller: _placeNameController,
            readOnly: _saving,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: '地点名称',
              hintText: '比如：西湖边、街角小店',
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<PlaceCategory>(
            initialValue: _category,
            decoration: const InputDecoration(labelText: '分类'),
            items: [
              for (final category in PlaceCategory.values)
                DropdownMenuItem(
                  value: category,
                  child: Text(placeCategoryLabel(category)),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _category = value);
                  },
          ),
          const SizedBox(height: 12),
          _TimeField(
            label: '到达日期和时间',
            value: _formatSelection(_arrivalDate!, _arrivalTime!),
            onTap: _saving ? null : () => _pickDateTime(departure: false),
          ),
          const SizedBox(height: 12),
          _TimeField(
            label: '离开日期和时间',
            value: _departureDate == null || _departureTime == null
                ? '未填写'
                : _formatSelection(_departureDate!, _departureTime!),
            onTap: _saving ? null : () => _pickDateTime(departure: true),
            onClear: _departureDate == null || _departureTime == null || _saving
                ? null
                : _clearDeparture,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('memo-field'),
            controller: _memoController,
            readOnly: _saving,
            maxLength: 5000,
            minLines: 3,
            maxLines: 7,
            decoration: const InputDecoration(
              labelText: '备忘录（可选）',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('review-field'),
            controller: _reviewController,
            readOnly: _saving,
            maxLength: 2000,
            minLines: 3,
            maxLines: 7,
            decoration: const InputDecoration(
              labelText: '个人评价（可选）',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('save-place-event'),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_editing ? '保存修改' : '保存这一站'),
          ),
        ],
      ),
    );
  }
}

class _TimeField extends StatelessWidget {
  const _TimeField({
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: Row(
        children: [
          Expanded(child: Text(value)),
          if (onClear != null)
            IconButton(
              onPressed: onClear,
              tooltip: '清空离开时间',
              icon: const Icon(Icons.clear),
            ),
          TextButton(onPressed: onTap, child: const Text('选择')),
        ],
      ),
    );
  }
}

final class _FormSnapshot {
  const _FormSnapshot({
    required this.placeName,
    required this.category,
    required this.arrivalDate,
    required this.arrivalTime,
    required this.departureDate,
    required this.departureTime,
    required this.memo,
    required this.review,
  });

  final String placeName;
  final PlaceCategory category;
  final JourneyDate? arrivalDate;
  final TimeOfDay? arrivalTime;
  final JourneyDate? departureDate;
  final TimeOfDay? departureTime;
  final String memo;
  final String review;

  @override
  bool operator ==(Object other) =>
      other is _FormSnapshot &&
      placeName == other.placeName &&
      category == other.category &&
      arrivalDate == other.arrivalDate &&
      arrivalTime == other.arrivalTime &&
      departureDate == other.departureDate &&
      departureTime == other.departureTime &&
      memo == other.memo &&
      review == other.review;

  @override
  int get hashCode => Object.hash(
    placeName,
    category,
    arrivalDate,
    arrivalTime,
    departureDate,
    departureTime,
    memo,
    review,
  );
}

DateTime _selectedUtc(
  JourneyDate date,
  TimeOfDay time,
  String timeZone, {
  DateTime? original,
}) {
  if (original != null) {
    // 未改动时间控件时保留旧记录可能存在的秒和毫秒
    final wall = journeyWallTime(original, timeZone);
    if (wall.year == date.year &&
        wall.month == date.month &&
        wall.day == date.day &&
        wall.hour == time.hour &&
        wall.minute == time.minute) {
      return original.toUtc();
    }
  }
  // 表单墙上时间必须按旅程时区换算，不能使用设备 toLocal
  return journeyWallTimeToUtc(date, time.hour, time.minute, timeZone);
}

String _formatSelection(JourneyDate date, TimeOfDay time) =>
    '${formatJourneyDate(date)} '
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';
