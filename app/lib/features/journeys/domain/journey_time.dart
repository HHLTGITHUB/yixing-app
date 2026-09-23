/// 旅程日期只保存年月日，不受设备当前时区影响
final class JourneyDate implements Comparable<JourneyDate> {
  const JourneyDate(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  @override
  int compareTo(JourneyDate other) {
    final yearResult = year.compareTo(other.year);
    if (yearResult != 0) return yearResult;
    final monthResult = month.compareTo(other.month);
    if (monthResult != 0) return monthResult;
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      other is JourneyDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// 当前只支持无需夏令时规则的两个已确认时区
Duration? journeyTimeZoneOffset(String timeZone) => switch (timeZone) {
  'Asia/Shanghai' => const Duration(hours: 8),
  'UTC' => Duration.zero,
  _ => null,
};

/// 按旅程时区计算归属日期，未知时区明确回退到 UTC
JourneyDate journeyDateFromUtc(DateTime value, String timeZone) {
  final offset = journeyTimeZoneOffset(timeZone) ?? Duration.zero;
  final zoned = value.toUtc().add(offset);
  return JourneyDate(zoned.year, zoned.month, zoned.day);
}

/// 将旅程墙上时间转换为 UTC，调用前必须确认时区受支持
DateTime journeyWallTimeToUtc(
  JourneyDate date,
  int hour,
  int minute,
  String timeZone,
) {
  final offset = journeyTimeZoneOffset(timeZone);
  if (offset == null) {
    throw ArgumentError.value(timeZone, 'timeZone', '暂不支持该旅程时区');
  }
  return DateTime.utc(
    date.year,
    date.month,
    date.day,
    hour,
    minute,
  ).subtract(offset);
}

/// 得到旅程日期对应的 UTC 左闭右开查询边界
({DateTime start, DateTime end}) journeyDateUtcRange(
  JourneyDate date,
  String timeZone,
) {
  final start = journeyWallTimeToUtc(date, 0, 0, timeZone);
  return (start: start, end: start.add(const Duration(days: 1)));
}

/// 将 UTC 时间转成不依赖设备时区的旅程墙上时间
DateTime journeyWallTime(DateTime value, String timeZone) {
  final offset = journeyTimeZoneOffset(timeZone) ?? Duration.zero;
  final zoned = value.toUtc().add(offset);
  return DateTime.utc(
    zoned.year,
    zoned.month,
    zoned.day,
    zoned.hour,
    zoned.minute,
  );
}

/// 页面统一使用旅程时区展示，未知时区会标明 UTC 兜底
String formatJourneyDateTime(DateTime value, String timeZone) {
  final offset = journeyTimeZoneOffset(timeZone);
  final zoned = value.toUtc().add(offset ?? Duration.zero);
  final text =
      '${zoned.year}-${_twoDigits(zoned.month)}-${_twoDigits(zoned.day)} '
      '${_twoDigits(zoned.hour)}:${_twoDigits(zoned.minute)}';
  return offset == null ? '$text UTC（旅程时区：$timeZone）' : text;
}

String formatJourneyDate(JourneyDate date) =>
    '${date.year}-${_twoDigits(date.month)}-${_twoDigits(date.day)}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');
