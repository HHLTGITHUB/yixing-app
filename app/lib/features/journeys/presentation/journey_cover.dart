import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../media/data/thumbnail_cache.dart';
import '../../media/presentation/photo_thumbnail.dart';
import '../domain/trip_history.dart';

/// 首页、历史与旅记共用稳定封面，继续使用 E02 可释放的缩略图需求
class JourneyCover extends StatelessWidget {
  const JourneyCover({required this.item, required this.cache, super.key});
  final TripHistoryItem? item;
  final ThumbnailCache cache;

  @override
  Widget build(BuildContext context) {
    final media = item?.cover;
    if (media != null) {
      // 新投影明确重校验文件，普通重建与追加分页仍复用当前需求
      return PhotoThumbnail(
        key: ObjectKey(item),
        media: media,
        cache: cache,
        revalidateFileState: true,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.pale,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.landscape_outlined, color: AppTheme.muted),
          const SizedBox(height: 4),
          Flexible(
            child: Text(
              item?.coverId == null ? '无封面' : '封面已失效',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
          ),
        ],
      ),
    );
  }
}
