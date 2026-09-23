/// 一次 SQLite 查询得到的本机记录数量
final class LocalRecordSummary {
  const LocalRecordSummary({
    required this.tripCount,
    required this.openTripCount,
    required this.endedTripCount,
    required this.placeEventCount,
  });

  final int tripCount;
  final int openTripCount;
  final int endedTripCount;
  final int placeEventCount;

  factory LocalRecordSummary.fromRow(Map<String, Object?> row) =>
      LocalRecordSummary(
        tripCount: row['trip_count'] as int,
        openTripCount: row['open_trip_count'] as int,
        endedTripCount: row['ended_trip_count'] as int,
        placeEventCount: row['place_event_count'] as int,
      );
}
