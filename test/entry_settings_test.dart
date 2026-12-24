import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/providers/entry_settings.dart';
import 'package:mileage_app/utils/note_suggestion.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<EntrySettings> load([Map<String, Object> saved = const {}]) async {
    SharedPreferences.setMockInitialValues(saved);
    final settings = EntrySettings();
    await settings.ready;
    return settings;
  }

  final entry = DateTime(2026, 12, 24, 7, 55);

  test("the day's start is the chosen minutes before the entry, within the day", () async {
    expect((await load()).dayStartFor(entry), DateTime(2026, 12, 24, 7, 25));
    final settings = await load({'entry_day_start_lead': 60});
    expect(settings.dayStartFor(entry), DateTime(2026, 12, 24, 6, 55));
    expect(settings.dayStartFor(DateTime(2026, 12, 24, 0, 10)), DateTime(2026, 12, 24));
  });

  test("the day's start can have a fixed time, if that is before the entry", () async {
    final settings = await load({'entry_day_start_fixed': true, 'entry_day_start_time': 6 * 60});
    expect(settings.dayStartFor(entry), DateTime(2026, 12, 24, 6));
    expect(settings.dayStartFor(DateTime(2026, 12, 24, 5, 40)), DateTime(2026, 12, 24, 5, 10));
  });

  test('days off keep the earlier Monday choice and can be cleared', () async {
    expect((await load()).daysOff, {6, 7});
    expect((await load({'entry_monday_from_friday': false})).daysOff, isEmpty);
    final settings = await load();
    settings.daysOff = {};
    expect(settings.daysOff, isEmpty);
  });

  group('backup', () {
    test('restores every setting, over ones changed since', () async {
      final source = await load({'entry_day_start': 'onOpen'});
      source
        ..noteRules = const [NoteRule(note: 'My Home', entryNumber: 2, days: {1, 2}, from: 60, until: 120)]
        ..daysOff = {}
        ..autoAdvance = true
        ..dayStartLead = 45
        ..nextMonthDay = 25;
      final backup = source.toBackup();

      final target = await load({'entry_advance_time_before': 300, 'entry_day_start_lead': 90});
      expect(await target.restore(backup), backup.length);
      expect(target.toBackup(), backup);
      // and it is saved, not only in memory
      final reopened = EntrySettings();
      await reopened.ready;
      expect(reopened.toBackup(), backup);
    });

    test('values the app cannot use are skipped', () async {
      final settings = await load();
      final before = settings.toBackup();
      final restored = await settings.restore({
        'entry_day_start_lead': '37',
        'entry_next_month_day': '99',
        'entry_advance_time_before': '-5',
        'entry_day_start': 'sometimes',
        'entry_auto_advance': 'maybe',
        'entry_days_off': '89',
        'entry_note_rules': '[{"note":"A","entry":9,"days":[1],"from":0,"until":60}]',
        'entry_unknown': '1',
      });
      expect(restored, 0);
      expect(settings.toBackup(), before);
    });

    test('capitals from a spreadsheet are accepted', () async {
      final settings = await load();
      expect(await settings.restore({'entry_auto_advance': 'TRUE'}), 1);
      expect(settings.autoAdvance, isTrue);
    });
  });
}
