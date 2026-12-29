import 'package:flutter_test/flutter_test.dart';
import 'package:ping_chat/daily_limit.dart';

void main() {
  test('knows when Firebase starts the day again', () {
    DateTime after(String now) => DailyLimit.resetsAfter(DateTime.parse(now));
    // Winter: midnight in California is 9 am in Lagos.
    expect(after('2026-12-29T18:30:00Z'), DateTime.utc(2026, 12, 30, 8));
    expect(after('2026-12-30T07:59:00Z'), DateTime.utc(2026, 12, 30, 8));
    expect(after('2026-12-30T08:00:00Z'), DateTime.utc(2026, 12, 31, 8));
    // Summer: one hour earlier.
    expect(after('2027-07-01T12:00:00Z'), DateTime.utc(2027, 7, 2, 7));
    // The days the clocks change: 14 March and 7 November 2027.
    expect(after('2027-03-14T01:00:00Z'), DateTime.utc(2027, 3, 14, 8));
    expect(after('2027-03-15T01:00:00Z'), DateTime.utc(2027, 3, 15, 7));
    expect(after('2027-11-07T01:00:00Z'), DateTime.utc(2027, 11, 7, 7));
    expect(after('2027-11-08T01:00:00Z'), DateTime.utc(2027, 11, 8, 8));
  });
}
