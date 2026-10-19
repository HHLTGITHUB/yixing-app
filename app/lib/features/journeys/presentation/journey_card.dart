import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/journey_time.dart';
import '../domain/trip.dart';
import '../domain/trip_history.dart';
import '../../media/data/thumbnail_cache.dart';
import 'journey_cover.dart';

/// 首页与轻量列表共用真实摘要，缺结束时间不推测时长
class JourneyCard extends StatelessWidget {
  const JourneyCard({
    required this.trip,
    required this.onTap,
    this.actions,
    this.summary,
    this.thumbnailCache,
    this.expandedCover = false,
    this.onEditCover,
    this.onEditCity,
    super.key,
  });
  final Trip trip;
  final VoidCallback onTap;
  final Widget? actions;
  final TripHistoryItem? summary;
  final ThumbnailCache? thumbnailCache;
  final bool expandedCover;
  final VoidCallback? onEditCover;
  final VoidCallback? onEditCity;

  @override
  Widget build(BuildContext context) {
    final end = trip.endedAt;
    final duration = end == null || end.isBefore(trip.startedAt)
        ? '时长未知'
        : '${end.difference(trip.startedAt).inHours}小时${end.difference(trip.startedAt).inMinutes.remainder(60)}分';
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            if (expandedCover && thumbnailCache != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: SizedBox(
                  height: 144,
                  width: double.infinity,
                  child: JourneyCover(item: summary, cache: thumbnailCache!),
                ),
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              minVerticalPadding: 8,
              leading: expandedCover
                  ? null
                  : thumbnailCache != null
                  ? SizedBox(
                      width: 62,
                      height: 70,
                      child: JourneyCover(
                        item: summary,
                        cache: thumbnailCache!,
                      ),
                    )
                  : Container(
                      width: 62,
                      height: 70,
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.landscape_outlined, color: AppTheme.muted),
                          SizedBox(height: 4),
                          Text(
                            '无封面',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
              title: Text(
                trip.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${formatJourneyDateTime(trip.startedAt, trip.timeZone)} · ${trip.cityName ?? '未标注城市'}\n${tripStatusLabel(trip.status)} · $duration',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.muted,
                    height: 1.6,
                  ),
                ),
              ),
              trailing: const Icon(Icons.chevron_right, color: AppTheme.muted),
              onTap: onTap,
            ),
            if (summary case final item?)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text('${item.events} 地点事件'),
                    if (item.food > 0) Text('${item.food} 餐厅'),
                    if (item.sights > 0) Text('${item.sights} 景点'),
                    Text('${item.media} 素材'),
                  ],
                ),
              ),
            if (onEditCover != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onEditCover,
                  icon: const Icon(Icons.image_outlined, size: 18),
                  label: Text(summary?.coverId == null ? '选择封面' : '更换封面'),
                ),
              ),
            if (onEditCity != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: ValueKey('edit-city-${trip.id}'),
                  onPressed: onEditCity,
                  icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                  label: Text(trip.cityName == null ? '标注城市' : '修改城市'),
                ),
              ),
            ?actions,
          ],
        ),
      ),
    );
  }
}

/// 列表和上下文仅描述旅程状态，不据此宣称正在采集
String tripStatusLabel(TripStatus status) => switch (status) {
  TripStatus.active => '进行中',
  TripStatus.paused => '已暂停',
  TripStatus.ended => '已结束',
};
