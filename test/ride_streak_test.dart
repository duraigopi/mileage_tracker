import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/utils/ride_streak.dart';

void main() {
  final now = DateTime(2026, 9, 18, 9);
  OdometerEntry on(int day) =>
      OdometerEntry(date: DateTime(2026, 9, day, 8), reading: day * 10);

  // The unbounded search made the Analytics tab hang in these two cases.
  test('no entries gives 0', () {
    expect(currentRideStreak([], now), 0);
  });

  test('only an advance entry gives 0', () {
    expect(currentRideStreak([on(19)], now), 0);
  });

  test('counts consecutive days ending today', () {
    expect(currentRideStreak([on(18), on(17), on(16), on(14)], now), 3);
  });

  test('today without an entry yet does not end the streak', () {
    expect(currentRideStreak([on(17), on(16)], now), 2);
  });

  test('a streak that ended before yesterday is not current', () {
    expect(currentRideStreak([on(16), on(15)], now), 0);
  });
}
