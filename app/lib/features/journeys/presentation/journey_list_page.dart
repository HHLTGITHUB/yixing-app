import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../media/data/thumbnail_cache.dart';
import '../data/trip_repository.dart';
import '../domain/trip.dart';
import '../domain/trip_history.dart';
import '../domain/journey_time.dart';
import 'cover_selection_page.dart';
import 'journey_card.dart';
import 'trip_selection.dart';
import 'trip_city_editor.dart';

/// 图 05 独立历史页，选择模式沿用显式 ID 返回约定
class JourneyListPage extends StatefulWidget {
  const JourneyListPage({
    required this.repository,
    required this.selection,
    this.selectOnly = false,
    this.thumbnailCache,
    super.key,
  });
  final TripRepository repository;
  final TripSelection selection;
  final bool selectOnly;
  final ThumbnailCache? thumbnailCache;
  @override
  State<JourneyListPage> createState() => _JourneyListPageState();
}

class _JourneyListPageState extends State<JourneyListPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final _cache = widget.thumbnailCache ?? ThumbnailCache.local();
  List<TripHistoryItem> _items = [];
  TripHistoryCursor? _cursor;
  TripHistoryStatistics? _statistics;
  DateTimeRange? _range;
  DateTime _queryTime = DateTime.now().toUtc();
  List<String> _cities = [];
  String? _cityName;
  bool _unmarkedCity = false;
  String _time = '全部';
  bool _loading = true, _loadingMore = false, _opening = false;
  Object? _error, _moreError;
  // 每次条件/重读使所有旧分页、偏移恢复失效
  int _generation = 0, _moreGeneration = 0, _retainCount = 0;
  double _retainOffset = 0;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_selectionChanged);
    _reload();
  }

  @override
  void dispose() {
    widget.selection.removeListener(_selectionChanged);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _selectionChanged() {
    if (!_opening && (ModalRoute.of(context)?.isCurrent ?? true)) _reload();
  }

  TripHistoryFilter get _filter => TripHistoryFilter(
    search: _search.text,
    startDate: _range == null
        ? null
        : JourneyDate(
            _range!.start.year,
            _range!.start.month,
            _range!.start.day,
          ),
    endDate: _range == null
        ? null
        : JourneyDate(_range!.end.year, _range!.end.month, _range!.end.day),
    period: switch (_time) {
      '近一周' => TripHistoryPeriod.week,
      '本月' => TripHistoryPeriod.month,
      '今年' => TripHistoryPeriod.year,
      _ => TripHistoryPeriod.all,
    },
    referenceTime: _queryTime,
    cityName: _cityName,
    unmarkedCity: _unmarkedCity,
  );

  Future<void> _reload({bool reset = false}) async {
    final generation = ++_generation;
    ++_moreGeneration;
    if (reset) {
      _retainCount = 0;
      _retainOffset = 0;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else if (_error == null) {
      _retainCount = _items.length;
      _retainOffset = _scroll.hasClients ? _scroll.offset : _retainOffset;
    }
    _queryTime = DateTime.now().toUtc();
    final filter = _filter;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _error = null;
      _moreError = null;
      if (reset) {
        _items = [];
        _cursor = null;
        _statistics = null;
      }
    });
    try {
      var page = await widget.repository.history.list(filter: filter);
      if (!mounted || generation != _generation) return;
      final items = [...page.items];
      while (items.length < _retainCount && page.nextCursor != null) {
        if (!mounted || generation != _generation) return;
        page = await widget.repository.history.list(
          filter: filter,
          after: page.nextCursor,
        );
        items.addAll(page.items);
      }
      if (!mounted || generation != _generation) return;
      final stats = await widget.repository.history.statistics(filter);
      if (!mounted || generation != _generation) return;
      final cities = await widget.repository.history.cities();
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = items;
        _cursor = page.nextCursor;
        _statistics = stats;
        _cities = cities;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation && _scroll.hasClients) {
          _scroll.jumpTo(
            _retainOffset.clamp(0, _scroll.position.maxScrollExtent),
          );
        }
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = error;
        _statistics = null;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _cursor == null) return;
    final generation = _generation, more = ++_moreGeneration;
    final filter = _filter;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    try {
      final page = await widget.repository.history.list(
        filter: filter,
        after: _cursor,
      );
      if (!mounted || generation != _generation || more != _moreGeneration) {
        return;
      }
      setState(() {
        final ids = _items.map((e) => e.trip.id).toSet();
        _items = [..._items, ...page.items.where((e) => ids.add(e.trip.id))];
        _cursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation || more != _moreGeneration) {
        return;
      }
      setState(() {
        _loadingMore = false;
        _moreError = error;
      });
    }
  }

  Future<void> _open(Trip trip, {String? tab}) async {
    if (_opening) return;
    _opening = true;
    widget.selection.select(trip.id);
    if (widget.selectOnly) {
      context.pop(trip.id);
      return;
    }
    await context.push('/journeys/${trip.id}${tab == null ? '' : '/$tab'}');
    if (!mounted) return;
    widget.selection.refresh();
    _opening = false;
    await _reload();
  }

  Future<void> _editCover(TripHistoryItem item) async {
    if (_opening) return;
    _opening = true;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CoverSelectionPage(
          tripId: item.trip.id,
          repository: widget.repository.history,
          cache: _cache,
          selectedId: item.coverId,
        ),
      ),
    );
    if (!mounted) return;
    widget.selection.refresh();
    _opening = false;
    await _reload();
  }

  Future<void> _editCity(Trip trip) async {
    if (_opening) return;
    _opening = true;
    // 共用编辑入口保存后重读当前条件，城市变化可能使本旅程退出筛选
    await editTripCity(context, widget.repository, trip);
    if (!mounted) return;
    widget.selection.refresh();
    _opening = false;
    await _reload();
  }

  void _timeChanged(String value) {
    setState(() {
      _time = value;
      _range = null;
    });
    _reload(reset: true);
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      initialDateRange: _range,
      helpText: '按旅程开始日期筛选',
    );
    if (!mounted || picked == null) return;
    setState(() {
      _range = picked;
      _time = '自定日期';
    });
    _reload(reset: true);
  }

  void _clear() {
    _search.clear();
    setState(() {
      _range = null;
      _time = '全部';
      _cityName = null;
      _unmarkedCity = false;
    });
    _reload(reset: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _reload,
            child: ListView.builder(
              key: PageStorageKey(
                widget.selectOnly ? 'journey-list-select' : 'journey-list',
              ),
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
              itemCount: (_error == null ? _items.length : 0) + 2,
              itemBuilder: (context, index) {
                if (index == 0) return _header(context);
                if (_error != null || index == _items.length + 1) {
                  return _footer();
                }
                final item = _items[index - 1];
                final trip = item.trip;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: JourneyCard(
                    key: ValueKey('history-${trip.id}'),
                    trip: trip,
                    summary: item,
                    thumbnailCache: _cache,
                    expandedCover: !widget.selectOnly,
                    onTap: () => _open(trip),
                    onEditCover: widget.selectOnly
                        ? null
                        : () => _editCover(item),
                    onEditCity: widget.selectOnly
                        ? null
                        : () => _editCity(trip),
                    actions: widget.selectOnly
                        ? null
                        : Row(
                            children: [
                              Expanded(
                                child: TextButton.icon(
                                  key: ValueKey('journey-${trip.id}-timeline'),
                                  onPressed: () => _open(trip, tab: 'journal'),
                                  icon: const Icon(Icons.menu_book_outlined),
                                  label: const Text('旅记'),
                                ),
                              ),
                              Expanded(
                                child: TextButton.icon(
                                  key: ValueKey('journey-${trip.id}-tracks'),
                                  onPressed: () => _open(trip, tab: 'tracks'),
                                  icon: const Icon(Icons.route_outlined),
                                  label: const Text('轨迹'),
                                ),
                              ),
                            ],
                          ),
                  ),
                );
              },
            ),
          ),
        ),
        if (_loading && _items.isNotEmpty)
          const Positioned(
            top: 12,
            right: 24,
            child: SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
      ],
    ),
  );

  Widget _header(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        widget.selectOnly ? '选择旅程' : '过往旅程',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      if (!widget.selectOnly)
        const Text('回看每一段保存在本机的旅行', style: TextStyle(color: AppTheme.muted)),
      const SizedBox(height: 16),
      TextField(
        key: const Key('history-search'),
        controller: _search,
        decoration: InputDecoration(
          hintText: '搜索旅程名称、城市或地点',
          filled: true,
          fillColor: const Color(0xFFEFF4F8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空搜索',
                  onPressed: () {
                    _search.clear();
                    _reload(reset: true);
                  },
                  icon: const Icon(Icons.close),
                ),
        ),
        onChanged: (_) => _reload(reset: true),
      ),
      const SizedBox(height: 12),
      if (_statistics case final stats? when !widget.selectOnly) ...[
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: AppTheme.primary,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${stats.trips}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text('段旅程', style: TextStyle(color: Colors.white)),
                  ],
                ),
              ),
              const SizedBox(
                height: 32,
                child: VerticalDivider(color: Colors.white38),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${stats.events}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text('地点事件', style: TextStyle(color: Colors.white)),
                  ],
                ),
              ),
              const SizedBox(
                height: 32,
                child: VerticalDivider(color: Colors.white38),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${stats.cities}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Text('城市标签', style: TextStyle(color: Colors.white)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (!widget.selectOnly)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '按开始日期 · 各旅程时区，未知时区按 UTC',
                  style: TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final value in ['全部', '近一周', '本月', '今年'])
                      ChoiceChip(
                        label: Text(value),
                        selected: _time == value,
                        onSelected: (_) => _timeChanged(value),
                      ),
                    ActionChip(
                      label: Text(
                        _time == '自定日期'
                            ? '${_dateLabel(_range!.start)}—${_dateLabel(_range!.end)}'
                            : '自定日期',
                      ),
                      onPressed: _pickRange,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButton<({String? city, bool unmarked})>(
                  key: const Key('history-city-filter'),
                  isExpanded: true,
                  value: (city: _cityName, unmarked: _unmarkedCity),
                  items: [
                    const DropdownMenuItem(
                      value: (city: null, unmarked: false),
                      child: Text('全部城市'),
                    ),
                    const DropdownMenuItem(
                      value: (city: null, unmarked: true),
                      child: Text('未标注城市'),
                    ),
                    for (final city in _cities)
                      DropdownMenuItem(
                        value: (city: city, unmarked: false),
                        child: Text(
                          city == '全部城市' || city == '未标注城市'
                              ? '$city（手动标签）'
                              : city,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (_cityName != null && !_cities.contains(_cityName))
                      DropdownMenuItem(
                        value: (city: _cityName, unmarked: false),
                        child: Text(
                          '$_cityName（已无有效旅程）',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _cityName = value.city;
                      _unmarkedCity = value.unmarked;
                    });
                    _reload(reset: true);
                  },
                ),
                if (_filter.isActive)
                  TextButton(onPressed: _clear, child: const Text('清空全部条件')),
              ],
            ),
          ),
        ),
      const SizedBox(height: 12),
      if (_statistics case final stats?) ...[
        Text(
          '共 ${stats.trips} 段可查看旅程 · ${stats.events} 个地点事件',
          key: const Key('history-total'),
          style: const TextStyle(color: AppTheme.muted),
        ),
        const Text(
          '按旅程开始时间由新到旧排序',
          style: TextStyle(color: AppTheme.muted, fontSize: 12),
        ),
      ],
      if (_loading && _items.isNotEmpty) const LinearProgressIndicator(),
      const SizedBox(height: 16),
    ],
  );

  Widget _footer() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      children: [
        if (_error != null) ...[
          const Text('旅程暂时没有读取成功'),
          TextButton(onPressed: _reload, child: const Text('重新读取')),
        ] else if (_loading)
          const CircularProgressIndicator()
        else if (_items.isEmpty) ...[
          Text(_filter.isActive ? '没有符合条件的旅程' : '还没有旅程，请返回首页开始旅程'),
          if (_filter.isActive)
            TextButton(onPressed: _clear, child: const Text('清空条件')),
        ] else if (_moreError != null) ...[
          const Text('更多旅程暂时没有读取成功'),
          TextButton(onPressed: _loadMore, child: const Text('重试加载更多')),
        ] else if (_loadingMore)
          const CircularProgressIndicator()
        else if (_cursor != null)
          TextButton(onPressed: _loadMore, child: const Text('加载更多旅程'))
        else
          const Text('已显示全部匹配旅程', style: TextStyle(color: AppTheme.muted)),
      ],
    ),
  );
}

String _dateLabel(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
