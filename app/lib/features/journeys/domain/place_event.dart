enum PlaceCategory { sight, food, stay, other }

enum PlaceEventSource { auto, manual }

enum PlaceEventConfirmation { suggested, confirmed }

/// 地点事件保留来源和坐标等已有元数据，编辑文字时不会覆盖这些字段
final class PlaceEvent {
  const PlaceEvent({
    required this.id,
    required this.tripId,
    required this.placeName,
    required this.category,
    required this.source,
    required this.confirmation,
    required this.coordinateSystem,
    required this.arrivedAt,
    required this.version,
    required this.updatedAt,
    this.latitude,
    this.longitude,
    this.departedAt,
    this.memo,
    this.review,
  });

  final String id;
  final String tripId;
  final String placeName;
  final PlaceCategory category;
  final PlaceEventSource source;
  final PlaceEventConfirmation confirmation;
  final double? latitude;
  final double? longitude;
  final String coordinateSystem;
  final DateTime arrivedAt;
  final DateTime? departedAt;
  final String? memo;
  final String? review;
  final int version;
  final DateTime updatedAt;

  factory PlaceEvent.fromRow(Map<String, Object?> row) => PlaceEvent(
    id: row['id'] as String,
    tripId: row['trip_id'] as String,
    placeName: row['place_name'] as String,
    category: switch (row['category']) {
      'SIGHT' => PlaceCategory.sight,
      'FOOD' => PlaceCategory.food,
      'STAY' => PlaceCategory.stay,
      'OTHER' => PlaceCategory.other,
      _ => throw const FormatException('未知地点分类'),
    },
    source: switch (row['source']) {
      'AUTO' => PlaceEventSource.auto,
      'MANUAL' => PlaceEventSource.manual,
      _ => throw const FormatException('未知地点来源'),
    },
    confirmation: switch (row['confirmation']) {
      'SUGGESTED' => PlaceEventConfirmation.suggested,
      'CONFIRMED' => PlaceEventConfirmation.confirmed,
      _ => throw const FormatException('未知确认状态'),
    },
    latitude: (row['latitude'] as num?)?.toDouble(),
    longitude: (row['longitude'] as num?)?.toDouble(),
    coordinateSystem: row['coordinate_system'] as String,
    arrivedAt: DateTime.fromMillisecondsSinceEpoch(
      row['arrived_at'] as int,
      isUtc: true,
    ),
    departedAt: switch (row['departed_at']) {
      final int value => DateTime.fromMillisecondsSinceEpoch(
        value,
        isUtc: true,
      ),
      _ => null,
    },
    memo: row['memo'] as String?,
    review: row['review'] as String?,
    version: row['version'] as int,
    updatedAt: DateTime.fromMillisecondsSinceEpoch(
      row['updated_at'] as int,
      isUtc: true,
    ),
  );
}

/// 新增和编辑只接受表单负责的字段
final class PlaceEventInput {
  const PlaceEventInput({
    required this.placeName,
    required this.category,
    required this.arrivedAt,
    this.departedAt,
    this.memo,
    this.review,
  });

  final String placeName;
  final PlaceCategory category;
  final DateTime arrivedAt;
  final DateTime? departedAt;
  final String? memo;
  final String? review;
}

/// 同日分页游标同时包含时间和 ID，避免相同时间的记录遗漏
final class PlaceEventCursor {
  const PlaceEventCursor({required this.arrivedAt, required this.id});

  final DateTime arrivedAt;
  final String id;
}

final class PlaceEventPage {
  const PlaceEventPage({required this.items, this.nextCursor});

  final List<PlaceEvent> items;
  final PlaceEventCursor? nextCursor;
}

String placeCategoryLabel(PlaceCategory category) => switch (category) {
  PlaceCategory.sight => '景点',
  PlaceCategory.food => '吃饭',
  PlaceCategory.stay => '住宿',
  PlaceCategory.other => '其他',
};
