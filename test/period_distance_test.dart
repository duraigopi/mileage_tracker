import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/utils/ride_distance.dart';

void main() {
  OdometerEntry at(int day, int hour, double reading) =>
      OdometerEntry(date: DateTime(2026, 9, day, hour), reading: reading);
  double days(List<OdometerEntry> entries, int first, int last) =>
      distanceInPeriod(
          entries, DateTime(2026, 9, first), DateTime(2026, 9, last + 1));

  test('counts km ridden since the last reading before the period', () {
    final entries = [at(6, 20, 100), at(7, 9, 120), at(8, 9, 150)];
    expect(days(entries, 7, 13), 50);
  });

  test('daily distances add up to the period distance', () {
    final entries = [
      at(6, 20, 100), at(7, 9, 120), at(7, 20, 130), at(8, 9, 150), at(8, 20, 155),
    ];
    expect(days(entries, 7, 7) + days(entries, 8, 8), days(entries, 7, 8));
  });

  test('a single reading is measured from the one before the period', () {
    expect(days([at(6, 20, 100), at(7, 9, 120)], 7, 13), 20);
  });

  test('without earlier readings, measures from the first in the period', () {
    expect(days([at(7, 9, 120), at(8, 9, 150)], 7, 13), 30);
    expect(days([at(7, 9, 120)], 7, 13), 0);
  });

  test('readings after the period are ignored', () {
    expect(days([at(7, 9, 120), at(8, 9, 150), at(14, 9, 900)], 7, 13), 30);
  });

  test('an empty period is 0', () {
    expect(days([at(1, 9, 120)], 7, 13), 0);
  });

  test('a reading below the earlier maximum is never negative', () {
    expect(days([at(6, 9, 200), at(7, 9, 120)], 7, 13), 0);
  });
}
