/// A single weekly local-time interval, supporting windows that cross midnight.
///
/// PRD §15.3 requires that the overnight opening is **not** modelled as
/// unrelated independent daily booleans: one interval represents the whole
/// permission, beginning on [startWeekday] at [startMinute] and ending on the
/// following day at [endMinute] when it crosses midnight.
///
/// All times are local civil time in the owning rule's timezone (PRD §4.4).
class WeeklyInterval {
  WeeklyInterval({
    required this.startWeekday,
    required this.startMinute,
    required this.endMinute,
  }) {
    if (startWeekday < DateTime.monday || startWeekday > DateTime.sunday) {
      throw ArgumentError.value(
          startWeekday, 'startWeekday', 'must be 1 (Monday) to 7 (Sunday)');
    }
    _checkMinute(startMinute, 'startMinute');
    _checkMinute(endMinute, 'endMinute');
    if (startMinute == endMinute) {
      throw ArgumentError(
          'A weekly interval must not have equal start and end minutes; '
          'model an all-day permission as two intervals.');
    }
  }

  /// 1 = Monday … 7 = Sunday (matches `DateTime.monday` … `DateTime.sunday`).
  final int startWeekday;

  /// Minutes after local midnight, 0–1439.
  final int startMinute;

  /// Minutes after local midnight, 0–1439. When `<= startMinute`, the interval
  /// crosses midnight and ends on the following weekday.
  final int endMinute;

  static void _checkMinute(int value, String name) {
    if (value < 0 || value > 1439) {
      throw ArgumentError.value(value, name, 'must be 0–1439 minutes');
    }
  }

  bool get crossesMidnight => endMinute <= startMinute;

  /// Weekday on which the interval ends (the day after [startWeekday] when it
  /// crosses midnight).
  int get endWeekday =>
      crossesMidnight ? (startWeekday == DateTime.sunday ? DateTime.monday : startWeekday + 1) : startWeekday;

  /// Start is inclusive; end is exclusive. `Thursday 21:00` is the first
  /// permitted minute and `Friday 09:00` is the first prohibited minute again.
  bool covers(int weekday, int minute) {
    if (!crossesMidnight) {
      return weekday == startWeekday && minute >= startMinute && minute < endMinute;
    }
    if (weekday == startWeekday && minute >= startMinute) return true;
    if (weekday == endWeekday && minute < endMinute) return true;
    return false;
  }

  factory WeeklyInterval.fromJson(Map<String, dynamic> json) {
    final weekday = weekdayFromWire(json['weekday']);
    if (weekday == null) {
      throw FormatException('Unknown weekday "${json['weekday']}"');
    }
    return WeeklyInterval(
      startWeekday: weekday,
      startMinute: parseLocalTime(json['start']),
      endMinute: parseLocalTime(json['end']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'weekday': weekdayWireName(startWeekday),
        'start': formatLocalTime(startMinute),
        'end': formatLocalTime(endMinute),
      };

  /// Human label, e.g. `Thu 21:00–09:00`.
  String get label =>
      '${weekdayShortName(startWeekday)} ${formatLocalTime(startMinute)}–'
      '${formatLocalTime(endMinute)}';

  @override
  String toString() => label;
}

/// Parses `"HH:mm"` (or an `H:mm` variant) into minutes after midnight.
int parseLocalTime(Object? value) {
  if (value is! String) {
    throw FormatException('Expected a "HH:mm" string, got $value');
  }
  final parts = value.split(':');
  if (parts.length != 2) {
    throw FormatException('Expected "HH:mm", got "$value"');
  }
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    throw FormatException('Invalid local time "$value"');
  }
  return hour * 60 + minute;
}

/// Formats minutes after midnight as `"HH:mm"`.
String formatLocalTime(int minutes) {
  final hour = (minutes ~/ 60).toString().padLeft(2, '0');
  final minute = (minutes % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Maps a `DateTime` weekday constant to its lowercase wire name.
String weekdayWireName(int weekday) => switch (weekday) {
      DateTime.monday => 'monday',
      DateTime.tuesday => 'tuesday',
      DateTime.wednesday => 'wednesday',
      DateTime.thursday => 'thursday',
      DateTime.friday => 'friday',
      DateTime.saturday => 'saturday',
      DateTime.sunday => 'sunday',
      _ => throw ArgumentError.value(weekday, 'weekday', 'must be 1–7'),
    };

/// Parses a wire weekday name into the `DateTime` constant, or null.
int? weekdayFromWire(Object? value) {
  if (value is! String) return null;
  return switch (value.toLowerCase()) {
    'monday' || 'mon' => DateTime.monday,
    'tuesday' || 'tue' => DateTime.tuesday,
    'wednesday' || 'wed' => DateTime.wednesday,
    'thursday' || 'thu' => DateTime.thursday,
    'friday' || 'fri' => DateTime.friday,
    'saturday' || 'sat' => DateTime.saturday,
    'sunday' || 'sun' => DateTime.sunday,
    _ => null,
  };
}

String weekdayShortName(int weekday) => switch (weekday) {
      DateTime.monday => 'Mon',
      DateTime.tuesday => 'Tue',
      DateTime.wednesday => 'Wed',
      DateTime.thursday => 'Thu',
      DateTime.friday => 'Fri',
      DateTime.saturday => 'Sat',
      DateTime.sunday => 'Sun',
      _ => throw ArgumentError.value(weekday, 'weekday', 'must be 1–7'),
    };
