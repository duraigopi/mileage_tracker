import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/utils/note_suggestion.dart';

OdometerEntry entry(DateTime date, double reading, [String? note]) =>
    OdometerEntry(date: date, reading: reading, note: note);

void main() {
  // 2026-09-11 is a Friday, 2026-09-14 the following Monday.
  final friday = DateTime(2026, 9, 11);
  final monday = DateTime(2026, 9, 14);

  group('first entry of the day', () {
    test('picks up Friday note when adding on Monday', () {
      final entries = [
        entry(friday.add(const Duration(hours: 8, minutes: 30)), 4100, 'Office'),
        entry(friday.add(const Duration(hours: 19)), 4135, 'Home'),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 8, minutes: 40)),
      );
      expect(note, 'Office');
    });

    test('still works when the gap is weeks, not a weekend', () {
      final entries = [
        entry(DateTime(2026, 8, 20, 9), 3900, 'Office'),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 9)),
      );
      expect(note, 'Office');
    });

    test('uses the most recent day, not the oldest', () {
      final entries = [
        entry(DateTime(2026, 9, 1, 9), 3800, 'Old route'),
        entry(friday.add(const Duration(hours: 8)), 4100, 'Office'),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 8)),
      );
      expect(note, 'Office');
    });

    test('uses that day first ride, not its last', () {
      final entries = [
        entry(friday.add(const Duration(hours: 8)), 4100, 'Office'),
        entry(friday.add(const Duration(hours: 19)), 4135, 'Home'),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 8)),
      );
      expect(note, 'Office');
    });

    test('yesterday still works', () {
      final entries = [
        entry(monday.subtract(const Duration(hours: 4)), 4100, 'Sunday ride'),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 8)),
      );
      expect(note, 'Sunday ride');
    });

    test('returns null when there is no history at all', () {
      expect(suggestedOdometerNote(entries: [], now: monday), isNull);
    });

    test('returns null when the previous note is blank', () {
      final entries = [
        entry(friday.add(const Duration(hours: 8)), 4100),
        entry(friday.add(const Duration(hours: 19)), 4135, '   '),
      ];
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 8)),
      );
      expect(note, isNull);
    });
  });

  group('later entries the same day', () {
    final entries = [
      entry(monday.add(const Duration(hours: 8)), 4200, 'Office'),
      entry(friday.add(const Duration(hours: 8)), 4100, 'Friday note'),
    ];

    test('no suggestion during the day', () {
      final note = suggestedOdometerNote(
        entries: entries,
        now: monday.add(const Duration(hours: 13)),
      );
      expect(note, isNull);
    });

    String? at(DateTime time, List<NoteRule> rules, {bool startAdded = false}) =>
        suggestedOdometerNote(entries: entries, now: time, rules: rules, startAdded: startAdded);
    DateTime clock(int hour, [int minute = 0]) => monday.add(Duration(hours: hour, minutes: minute));

    test('a rule applies from its start up to its end', () {
      const rules = [NoteRule(note: 'A', from: 10 * 60, until: 17 * 60)];
      expect(at(clock(9, 59), rules), isNull);
      expect(at(clock(10), rules), 'A');
      expect(at(clock(17), rules), isNull);
    });

    test('a rule can run past midnight', () {
      const rules = [NoteRule(note: 'Night', from: 22 * 60, until: 2 * 60)];
      expect(at(clock(23), rules), 'Night');
      expect(at(clock(25), rules), 'Night');
      expect(at(clock(12), rules), isNull);
    });

    test('a rule can be limited to an entry number and to weekdays', () {
      expect(at(clock(9), const [NoteRule(note: 'A', entryNumber: 2)]), 'A');
      expect(at(clock(9), const [NoteRule(note: 'A', entryNumber: 3)]), isNull);
      expect(at(clock(9), const [NoteRule(note: 'A', days: {2})]), isNull);
    });

    test('the first matching rule wins, also over the previous day', () {
      const rules = [NoteRule(note: 'A', entryNumber: 1), NoteRule(note: 'B'), NoteRule(note: 'C')];
      expect(at(clock(9), rules), 'B');
      expect(at(clock(32), rules), 'A');
    });

    test('an entry added together with the day start counts as the second', () {
      const rules = [NoteRule(note: 'A', entryNumber: 2)];
      expect(at(clock(32), rules), 'Office');
      expect(at(clock(32), rules, startAdded: true), 'A');
    });

    test('rules survive saving, and damaged text gives none', () {
      const rule = NoteRule(note: 'A, "b"', entryNumber: 2, days: {1, 5}, from: 60, until: 120);
      final read = NoteRule.decode(NoteRule.encode([rule])).single;
      expect(read.toJson(), rule.toJson());
      expect(NoteRule.decode('oops'), isEmpty);
      expect(NoteRule.decode(''), isEmpty);
    });

    test('an advance entry for tomorrow is not treated as today', () {
      final withAdvance = [
        entry(friday.add(const Duration(hours: 8)), 4100, 'Office'),
        entry(monday.add(const Duration(days: 1, hours: 8)), 4300, 'Tomorrow'),
      ];
      final note = suggestedOdometerNote(
        entries: withAdvance,
        now: monday.add(const Duration(hours: 8)),
      );
      expect(note, 'Office');
    });
  });
}
