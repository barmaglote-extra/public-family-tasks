import 'package:flutter_test/flutter_test.dart';
import 'package:tasks/utils/date_utils.dart';

void main() {
  group('getISOWeekNumber', () {
    test('matches ISO-8601 at year boundaries', () {
      expect(getISOWeekNumber(DateTime(2021, 1, 1)), 53); // Fri, belongs to 2020-W53
      expect(getISOWeekNumber(DateTime(2021, 1, 4)), 1);
      expect(getISOWeekNumber(DateTime(2024, 12, 30)), 1); // Mon, 2025-W01
      expect(getISOWeekNumber(DateTime(2026, 1, 1)), 1); // Thu
      expect(getISOWeekNumber(DateTime(2026, 12, 31)), 53); // 2026 has 53 weeks
      expect(getISOWeekNumber(DateTime(2027, 1, 3)), 53); // Sun, still 2026-W53
    });
  });

  group('periodFor', () {
    test('daily is the day itself', () {
      final p = periodFor('daily', DateTime(2026, 3, 29, 15, 30));
      expect(p.start, DateTime(2026, 3, 29));
      expect(p.end, DateTime(2026, 3, 29));
    });

    test('weekly is Monday..Sunday, also across months/years', () {
      final p = periodFor('weekly', DateTime(2027, 1, 1)); // Friday
      expect(p.start, DateTime(2026, 12, 28));
      expect(p.end, DateTime(2027, 1, 3));
      final sunday = periodFor('weekly', DateTime(2026, 6, 14)); // Sunday
      expect(sunday.start, DateTime(2026, 6, 8));
    });

    test('monthly and yearly', () {
      final m = periodFor('monthly', DateTime(2028, 2, 15));
      expect(m.start, DateTime(2028, 2, 1));
      expect(m.end, DateTime(2028, 2, 29));
      final y = periodFor('yearly', DateTime(2026, 7, 1));
      expect(y.start, DateTime(2026, 1, 1));
      expect(y.end, DateTime(2026, 12, 31));
    });
  });

  test('addDays always lands on midnight of the next calendar day', () {
    var day = DateTime(2026, 1, 1);
    for (var i = 0; i < 365; i++) {
      final next = addDays(day, 1);
      expect(next.hour, 0);
      expect(next.difference(day).inHours, inInclusiveRange(23, 25));
      day = next;
    }
    expect(day, DateTime(2027, 1, 1));
  });

  test('parseFormDate accepts picker and display formats', () {
    expect(parseFormDate('2026-05-07'), DateTime(2026, 5, 7));
    expect(parseFormDate('07.05.2026'), DateTime(2026, 5, 7));
    expect(parseFormDate(''), isNull);
    expect(parseFormDate('abc'), isNull);
  });
}
