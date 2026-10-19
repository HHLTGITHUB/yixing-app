import '../../media/domain/image_media.dart';
import 'trip.dart';
import 'journey_time.dart';

enum TripHistoryPeriod { all, week, month, year }

/// 历史条件保存日历日期，查询按每段旅程时区转换后再分页
final class TripHistoryFilter {
  const TripHistoryFilter({
    this.search = '',
    this.startDate,
    this.endDate,
    this.period = TripHistoryPeriod.all,
    this.referenceTime,
    this.cityName,
    this.unmarkedCity = false,
  });
  final String search;
  final JourneyDate? startDate;
  final JourneyDate? endDate;
  final TripHistoryPeriod period;
  // 相对日期在一次重读时固定，跨午夜的后续分页不会悄悄改变查询条件
  final DateTime? referenceTime;
  final String? cityName;
  final bool unmarkedCity;
  bool get isActive =>
      search.trim().isNotEmpty ||
      startDate != null ||
      endDate != null ||
      period != TripHistoryPeriod.all ||
      cityName != null ||
      unmarkedCity;
}

/// 同时间旅程按稳定 ID 升序，游标与排序使用相同二元组
final class TripHistoryCursor {
  const TripHistoryCursor(this.startedAt, this.id);
  final int startedAt;
  final String id;
}

/// 每页批量取得真实计数及封面元数据，列表不逐卡片访问数据库
final class TripHistoryItem {
  const TripHistoryItem({
    required this.trip,
    required this.events,
    required this.food,
    required this.sights,
    required this.media,
    this.coverId,
    this.cover,
  });
  final Trip trip;
  final int events;
  final int food;
  final int sights;
  final int media;
  final String? coverId;
  final ImageMedia? cover;
}

final class TripHistoryPage {
  const TripHistoryPage(this.items, this.nextCursor);
  final List<TripHistoryItem> items;
  final TripHistoryCursor? nextCursor;
}

final class TripHistoryStatistics {
  const TripHistoryStatistics({
    required this.trips,
    required this.events,
    required this.cities,
  });
  final int trips;
  final int events;
  final int cities;
}
