// Date helpers for recurring-task periods.
//
// All arithmetic is done on calendar fields (`DateTime(y, m, d + n)`) instead
// of `add(Duration(days: n))`, because 24h steps from local midnight drift by
// one hour (and therefore by one day) across daylight-saving transitions.

/// Local midnight of [date].
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// [date] shifted by [days] calendar days (DST-safe), at local midnight.
DateTime addDays(DateTime date, int days) => DateTime(date.year, date.month, date.day + days);

/// Monday of the ISO week containing [date].
DateTime startOfIsoWeek(DateTime date) => DateTime(date.year, date.month, date.day - (date.weekday - DateTime.monday));

/// ISO-8601 week number (weeks start on Monday, week 1 contains January 4th).
int getISOWeekNumber(DateTime date) {
  // The Thursday of the same ISO week decides which year the week belongs to.
  final thursday = DateTime.utc(date.year, date.month, date.day + (DateTime.thursday - date.weekday));
  final dayOfYear = thursday.difference(DateTime.utc(thursday.year, 1, 1)).inDays;
  return dayOfYear ~/ 7 + 1;
}

/// The recurring-task period ([start], [end] inclusive, both at local
/// midnight) that contains [date] for the given recurrence interval.
({DateTime start, DateTime end}) periodFor(String? interval, DateTime date) {
  switch (interval?.toLowerCase()) {
    case 'weekly':
      final start = startOfIsoWeek(date);
      return (start: start, end: addDays(start, 6));
    case 'monthly':
      return (start: DateTime(date.year, date.month, 1), end: DateTime(date.year, date.month + 1, 0));
    case 'yearly':
      return (start: DateTime(date.year, 1, 1), end: DateTime(date.year, 12, 31));
    case 'daily':
    default:
      final day = dateOnly(date);
      return (start: day, end: day);
  }
}

/// Parses a date typed/picked in a form: `yyyy-MM-dd` (date picker) or
/// `dd.MM.yyyy` (how existing dates are pre-filled). Returns null otherwise.
DateTime? parseFormDate(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  final iso = DateTime.tryParse(value);
  if (iso != null) return iso;
  final match = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$').firstMatch(value);
  if (match == null) return null;
  return DateTime(int.parse(match.group(3)!), int.parse(match.group(2)!), int.parse(match.group(1)!));
}

/// The period that contains "now".
({DateTime start, DateTime end}) currentPeriod(String? interval) => periodFor(interval, DateTime.now());
