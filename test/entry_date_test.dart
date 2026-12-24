import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/utils/entry_date.dart';

void main() {
  group('entry date bounds', () {
    test('latest selectable date is tomorrow', () {
      expect(latestEntryDate(), todayStart().add(const Duration(days: 1)));
    });

    test('today and earlier are not advance entries', () {
      expect(isAdvanceEntryDate(DateTime.now()), isFalse);
      expect(isAdvanceEntryDate(todayStart()), isFalse);
      expect(isAdvanceEntryDate(todayStart().add(const Duration(hours: 23))), isFalse);
      expect(isAdvanceEntryDate(todayStart().subtract(const Duration(days: 1))), isFalse);
    });

    test('tomorrow is an advance entry', () {
      expect(isAdvanceEntryDate(latestEntryDate()), isTrue);
      expect(isAdvanceEntryDate(latestEntryDate().add(const Duration(hours: 9))), isTrue);
    });

    test('tomorrowStart is the exclusive end of today', () {
      expect(tomorrowStart().isAfter(todayStart()), isTrue);
      expect(tomorrowStart().difference(todayStart()), const Duration(days: 1));
    });
  });

  test('the next period opens the day before it starts', () {
    final january = DateTime(2027, 1, 1);
    expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 31, 9)), isTrue);
    expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 30, 23)), isFalse);
  });

  group('advance rules', () {
    final friday = DateTime(2026, 12, 25, 18);

    test('days off are skipped', () {
      final monday = DateTime(2026, 12, 28);
      expect(latestEntryDate(now: friday, daysOff: {6, 7}), monday);
      expect(latestEntryDate(now: DateTime(2026, 12, 26), daysOff: {6, 7}), monday);
      expect(latestEntryDate(now: DateTime(2026, 12, 24), daysOff: {6, 7}), DateTime(2026, 12, 25));
      expect(latestEntryDate(now: friday), DateTime(2026, 12, 26));
      expect(latestEntryDate(now: friday, daysOff: {7}), DateTime(2026, 12, 26));
      expect(latestEntryDate(now: friday, daysOff: {1, 2, 3, 4, 5, 6, 7}), DateTime(2026, 12, 26));
    });

    test('the next month opens on the 30th', () {
      final january = DateTime(2027, 1);
      expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 30), nextMonthFrom: 30), isTrue);
      expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 29), nextMonthFrom: 30), isFalse);
      expect(canViewPeriodStarting(DateTime(2027, 2), now: DateTime(2026, 12, 31), nextMonthFrom: 30), isFalse);
    });

    test('a period with an entry in it can always be opened', () {
      final now = DateTime(2026, 12, 24);
      final entry = DateTime(2027, 2, 1, 6);
      expect(canViewPeriodStarting(DateTime(2027, 2), now: now, lastEntry: entry), isTrue);
      expect(canViewPeriodStarting(DateTime(2027, 3), now: now, lastEntry: entry), isFalse);
    });

    test('the day the next month opens can be changed', () {
      final january = DateTime(2027, 1);
      expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 25), nextMonthFrom: 25), isTrue);
      expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 24), nextMonthFrom: 25), isFalse);
      expect(canViewPeriodStarting(january, now: DateTime(2026, 12, 30)), isFalse);
    });

    test('advance times always land before the limit', () {
      TimeOfDay at(int h, int m) => advanceEntryTime(TimeOfDay(hour: h, minute: m), before: 8 * 60);
      expect(at(17, 53), const TimeOfDay(hour: 5, minute: 53));
      expect(at(21, 2), const TimeOfDay(hour: 7, minute: 0));
      expect(at(8, 0), const TimeOfDay(hour: 7, minute: 0));
      expect(at(6, 10), const TimeOfDay(hour: 6, minute: 10));
    });
  });
}
