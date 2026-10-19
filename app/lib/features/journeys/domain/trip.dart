enum TripStatus { active, paused, ended }

/// 与接口契约中的旅程摘要对应，本地时间从 UTC 毫秒读取
final class Trip {
  const Trip({
    required this.id,
    required this.title,
    required this.status,
    required this.startedAt,
    required this.timeZone,
    required this.updatedAt,
    this.endedAt,
    this.cityName,
  });

  final String id;
  final String title;
  final TripStatus status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String timeZone;
  final DateTime updatedAt;
  // 用户为整段旅程手动标注的单城市标签，未知和旧记录保持 null
  final String? cityName;

  factory Trip.fromRow(Map<String, Object?> row) {
    final status = switch (row['status']) {
      'ACTIVE' => TripStatus.active,
      'PAUSED' => TripStatus.paused,
      'ENDED' => TripStatus.ended,
      _ => throw const FormatException('未知旅程状态'),
    };
    return Trip(
      id: row['id'] as String,
      title: row['title'] as String,
      status: status,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        row['started_at'] as int,
        isUtc: true,
      ),
      endedAt: switch (row['ended_at']) {
        final int value => DateTime.fromMillisecondsSinceEpoch(
          value,
          isUtc: true,
        ),
        _ => null,
      },
      timeZone: row['time_zone'] as String,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row['updated_at'] as int,
        isUtc: true,
      ),
      cityName: row['city_name'] as String?,
    );
  }
}
