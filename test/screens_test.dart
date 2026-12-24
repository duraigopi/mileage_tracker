import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mileage_app/main.dart';
import 'package:mileage_app/models/fuel_entry.dart';
import 'package:mileage_app/models/maintenance_entry.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/providers/bike_provider.dart';
import 'package:mileage_app/services/csv_service.dart';
import 'package:mileage_app/utils/note_suggestion.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_database.dart';

void main() {
  final db = FakeDatabase();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final yesterday = DateTime(now.year, now.month, now.day - 1, 12);

  OdometerEntry odo(DateTime date, double reading, {String? note}) =>
      OdometerEntry(date: date, reading: reading, note: note);
  FuelEntry fuel(DateTime date, {double cost = 500, String? note}) => FuelEntry(
      date: date, odometerReading: 24400, liters: 5, pricePerLiter: 100, totalCost: cost, note: note);
  MaintenanceEntry service(DateTime date, String category, {int? days}) =>
      MaintenanceEntry(date: date, category: category, cost: 50, reminderDays: days);

  setUpAll(loadRoboto);

  setUp(() {
    db.install();
    PackageInfo.setMockInitialValues(
        appName: 'RideLog', packageName: 'x', version: '1', buildNumber: '1', buildSignature: '');
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> launch(WidgetTester t, {Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues({'notification_rationale_shown': true, ...prefs});
    // Tall enough that nothing has to be scrolled into view
    t.view.physicalSize = const Size(900, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MyApp());
    await settle(t);
  }

  Future<void> openForm(WidgetTester t, String label) async {
    await t.tap(find.byType(FloatingActionButton));
    await settle(t);
    await t.tap(find.text(label).last);
    await settle(t);
  }

  Future<void> saveReading(WidgetTester t, String text) async {
    await openForm(t, 'Odometer\nReading');
    await t.enterText(find.byType(TextField).first, text);
    await t.pump();
    await t.tap(find.text('Save Reading'));
    await settle(t);
  }

  Future<void> goTo(WidgetTester t, String tab) async {
    await t.tap(find.text(tab).last);
    await settle(t);
  }

  Future<void> leaveAndReturn(WidgetTester t) async {
    for (final state in const [
      AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
      AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(t);
  }

  group('odometer form', () {
    testWidgets('accepts the full reading', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      await saveReading(t, '24430.5');
      expect(db.insertedValues.last, contains(24430.5));
    });

    testWidgets('keeps the first reading as typed', (t) async {
      db.seed();
      await launch(t);
      await saveReading(t, '22875');
      expect(db.insertedValues.single, contains(22875.0));
    });

    testWidgets('still accepts just the last digits', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      await saveReading(t, '4305');
      expect(db.insertedValues.last, contains(24430.5));
    });
  });

  group('saving', () {
    testWidgets('asks before saving a jump that is probably a typo', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      await saveReading(t, '420.0');
      expect(find.text('Is this reading right?'), findsOneWidget);
      expect(db.insertedValues, isEmpty);
      await t.tap(find.text('Save anyway'));
      await settle(t);
      expect(db.insertedValues.last, contains(25420.0));
    });

    testWidgets('a failed reading keeps the form open and says so', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      db.failWrites = true;
      await saveReading(t, '430.5');
      expect(find.textContaining('Reading saved'), findsNothing);
      expect(find.textContaining("Couldn't save"), findsOneWidget);
      db.failWrites = false;
      await t.tap(find.text('Save Reading'));
      await settle(t);
      expect(db.insertedValues.last, contains(24430.5));
      expect(find.text('Save Reading'), findsNothing);
    });

    for (final (form, field, value) in [
      ('Fuel\nEntry', 'Amount', '500'),
      ('Maintenance', 'Cost', '50'),
    ]) {
      Future<void> fill(WidgetTester t, String odometer) async {
        await openForm(t, form);
        final amount = find.byWidgetPredicate((w) =>
            w is TextField && (w.decoration?.labelText ?? '').startsWith(field));
        final reading = find.byWidgetPredicate((w) =>
            w is TextField && (w.decoration?.labelText ?? '').startsWith('Odometer'));
        await t.enterText(amount, value);
        await t.enterText(reading, odometer);
        await t.pump();
      }

      final save = find.byWidgetPredicate((w) =>
          w is Text && (w.data ?? '').startsWith('Save ')).last;

      testWidgets('$form takes the last digits of the odometer', (t) async {
        db.seed(odometer: [odo(yesterday, 24420.8)]);
        await launch(t);
        await fill(t, '430.5');
        await t.tap(save);
        await settle(t);
        expect(db.insertedValues.last, contains(24430.5));
      });

      testWidgets('$form stays open when saving fails', (t) async {
        db.seed(odometer: [odo(yesterday, 24420.8)]);
        await launch(t);
        await fill(t, '24430.5');
        db.failWrites = true;
        await t.tap(save);
        await settle(t);
        expect(find.textContaining("Couldn't save"), findsOneWidget);
        expect(save, findsOneWidget);
      });
    }

    testWidgets('a failed delete says so', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      await t.tap(find.text('24,420.8 km').last);
      await settle(t);
      db.failWrites = true;
      await t.tap(find.byIcon(Icons.delete_outline).first);
      await settle(t);
      await t.tap(find.text('Delete').last);
      await settle(t);
      expect(find.textContaining("Couldn't delete"), findsOneWidget);
    });
  });

  group('automatic entries', () {
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final quiet = <String, Object>{
      'entry_note_rules': NoteRule.encode(const [NoteRule(note: 'Office Parking', entryNumber: 2)]),
    };

    testWidgets("the day's start is added with the first new reading", (t) async {
      db.seed(odometer: [
        odo(yesterday, 24400, note: 'My Home'),
        odo(yesterday.add(const Duration(minutes: 5)), 24420.8, note: 'Office Parking'),
      ]);
      await launch(t, prefs: quiet);
      await saveReading(t, '430.5');
      expect(db.insertedValues, hasLength(2));
      expect(db.insertedValues.first, containsAll([24420.8, 'My Home']));
      expect(db.insertedValues.last, containsAll([24430.5, 'Office Parking']));
    });

    testWidgets('saving the prefilled reading adds only that', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t, prefs: quiet);
      await openForm(t, 'Odometer\nReading');
      await t.tap(find.text('Save Reading'));
      await settle(t);
      expect(db.insertedValues.single, contains(24420.8));
    });

    testWidgets('a typed note is not replaced', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8, note: 'My Home')]);
      await launch(t, prefs: quiet);
      await openForm(t, 'Odometer\nReading');
      await t.enterText(find.byType(TextField).at(1), 'Beach');
      await t.enterText(find.byType(TextField).first, '430.5');
      await t.pump();
      await t.tap(find.text('Save Reading'));
      await settle(t);
      expect(db.insertedValues.last, contains('Beach'));
    });

    testWidgets('opening the app adds the start once a day', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8, note: 'My Home')]);
      await launch(t, prefs: {'entry_day_start': 'onOpen'});
      expect(db.insertedValues.single, containsAll([24420.8, 'My Home']));
      // The fake database does not keep the entry, as if it had been deleted
      await leaveAndReturn(t);
      expect(db.insertedValues, hasLength(1));
    });

    testWidgets('opening the app adds nothing by default', (t) async {
      db.seed(odometer: [odo(yesterday, 24420.8)]);
      await launch(t);
      expect(db.insertedValues, isEmpty);
    });

    testWidgets('the evening entry can add the next one', (t) async {
      db.seed(odometer: [odo(today, 24420.8, note: 'My Home')]);
      await launch(t, prefs: {'entry_advance_offer_from': 0, 'entry_days_off': ''});
      await openForm(t, 'Odometer\nReading');
      await t.enterText(find.byType(TextField).first, '430.5');
      await t.tap(find.textContaining('Also add entry for'));
      await t.pump();
      await t.tap(find.text('Save Reading'));
      await settle(t);
      expect(db.insertedValues, hasLength(2));
      final next = db.insertedValues.last;
      expect(next, containsAll([24430.5, 'My Home']));
      final date = next.whereType<String>().map(DateTime.tryParse).nonNulls.first;
      expect(DateUtils.isSameDay(date, tomorrow), isTrue);
      expect(date.hour, lessThan(8));
    });

    testWidgets('an advance copy follows a later reading', (t) async {
      db.seed(odometer: [odo(today, 24420.8), odo(tomorrow.add(const Duration(hours: 6)), 24420.8)]);
      await launch(t, prefs: quiet);
      await saveReading(t, '430.5');
      expect(find.text('Higher than a later entry'), findsNothing);
      expect(db.insertedValues.single, contains(24430.5));
      expect(db.updatedValues.single, contains(24430.5));
    });
  });

  group('going away', () {
    final back = DateTime(now.year, now.month, now.day + 40);

    /// Types [date] into the open date picker.
    Future<void> chooseDate(WidgetTester t, DateTime date) async {
      await t.tap(find.byTooltip('Switch to input'));
      await settle(t);
      await t.enterText(
        find.descendant(of: find.byType(DatePickerDialog), matching: find.byType(TextField)),
        '${date.month}/${date.day}/${date.year}',
      );
      await t.tap(find.text('OK'));
      await settle(t);
    }

    DateTime dateOf(List<Object?> values) =>
        values.whereType<String>().map(DateTime.tryParse).nonNulls.first;

    testWidgets('Home adds the entry for the return day', (t) async {
      db.seed(odometer: [odo(today, 24420.8, note: 'My Home')]);
      await launch(t);
      await t.tap(find.byTooltip('Going away'));
      await settle(t);
      await chooseDate(t, back);
      expect(db.insertedValues.single, containsAll([24420.8, 'My Home']));
      expect(DateUtils.isSameDay(dateOf(db.insertedValues.single), back), isTrue);
      expect(dateOf(db.insertedValues.single).hour, lessThan(8));
      expect(find.textContaining('Entry added for'), findsOneWidget);
    });

    testWidgets('nothing is added when no day is picked', (t) async {
      db.seed(odometer: [odo(today, 24420.8)]);
      await launch(t);
      await t.tap(find.byTooltip('Going away'));
      await settle(t);
      await t.tap(find.text('Cancel'));
      await settle(t);
      expect(db.insertedValues, isEmpty);
    });

    testWidgets('a failed save says so', (t) async {
      db.seed(odometer: [odo(today, 24420.8)]);
      await launch(t);
      db.failWrites = true;
      await t.tap(find.byTooltip('Going away'));
      await settle(t);
      await chooseDate(t, back);
      expect(find.textContaining("Couldn't save"), findsOneWidget);
    });

    testWidgets('a planned return is shown on Home and opens its entry', (t) async {
      db.seed(odometer: [odo(back, 24420.8), odo(today, 24420.8)]);
      await launch(t);
      expect(find.byTooltip('Going away'), findsNothing);
      // Both are part of the odometer card
      expect(
        find.ancestor(of: find.textContaining('Back on'), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'ScrollAnimated')),
        findsOneWidget,
      );
      await t.tap(find.textContaining('Back on'));
      await settle(t);
      expect(find.text('Edit Odometer Reading'), findsOneWidget);
    });

    testWidgets('the next day is not offered in the form while a return is planned', (t) async {
      db.seed(odometer: [odo(back, 24420.8), odo(today, 24420.8)]);
      await launch(t, prefs: {'entry_advance_offer_from': 0, 'entry_auto_advance': true});
      await openForm(t, 'Odometer\nReading');
      expect(find.textContaining('Also add entry for'), findsNothing);
      expect(find.textContaining('Going away'), findsNothing);
    });

    testWidgets('it can be hidden in Settings, and needs a reading', (t) async {
      db.seed(odometer: [odo(today, 24420.8)]);
      await launch(t, prefs: {'entry_offer_break': false});
      expect(find.byTooltip('Going away'), findsNothing);
      await t.pumpWidget(const SizedBox());
      db.seed(fuel: [fuel(today)]);
      await launch(t);
      expect(find.byTooltip('Going away'), findsNothing);
    });

    testWidgets('the date of a new entry is still limited', (t) async {
      db.seed(odometer: [odo(today, 24420.8)]);
      await launch(t);
      await openForm(t, 'Odometer\nReading');
      await t.tap(find.byIcon(Icons.calendar_today).last);
      await settle(t);
      await chooseDate(t, back);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('the return day can be changed afterwards', (t) async {
      final later = DateTime(back.year, back.month, back.day + 5);
      db.seed(odometer: [odo(back.add(const Duration(hours: 6)), 24420.8, note: 'Back'), odo(today, 24420.8)]);
      await launch(t);
      await t.tap(find.text('Back'));
      await settle(t);
      await t.tap(find.byIcon(Icons.calendar_today).last);
      await settle(t);
      await chooseDate(t, later);
      expect(find.byType(DatePickerDialog), findsNothing);
      await t.tap(find.textContaining('Update'));
      await settle(t);
      expect(DateUtils.isSameDay(dateOf(db.updatedValues.single), later), isTrue);
    });

    testWidgets('every advance copy follows a later reading', (t) async {
      db.seed(odometer: [
        odo(today, 24420.8),
        odo(DateTime(now.year, now.month, now.day + 1, 6), 24420.8),
        odo(back, 24420.8),
      ]);
      await launch(t, prefs: {'entry_advance_offer_from': 1439});
      await saveReading(t, '430.5');
      expect(find.text('Higher than a later entry'), findsNothing);
      expect(db.updatedValues, hasLength(2));
      expect(db.updatedValues, everyElement(contains(24430.5)));
    });

    testWidgets('History can be opened up to the return day', (t) async {
      final month = DateTime(now.year, now.month + 3, 5);
      db.seed(odometer: [odo(today, 100), odo(month, 100, note: 'Back again')]);
      await launch(t, prefs: {'entry_next_month_early': false});
      await goTo(t, 'History');
      for (var i = 0; i < 5; i++) {
        await t.tap(find.byIcon(Icons.chevron_right).first);
        await settle(t);
      }
      expect(find.text('Back again'), findsOneWidget);
    });

    testWidgets('advance days do not count towards the longest streak', (t) async {
      db.seed(odometer: [
        for (var d = -1; d <= 3; d++) odo(DateTime(now.year, now.month, now.day + d), 100),
      ]);
      await launch(t);
      final provider = t.element(find.byType(Scaffold).first).read<BikeProvider>();
      expect(provider.longestStreak, 2);
    });

    testWidgets("the odometer card shows the last actual entry's date", (t) async {
      db.seed(odometer: [odo(back, 100), odo(yesterday, 100)]);
      await launch(t);
      expect(find.text(DateFormat('MMM dd').format(yesterday)), findsOneWidget);
    });
  });

  testWidgets('entry settings are saved', (t) async {
    db.seed(odometer: [odo(yesterday, 100, note: 'My Home')]);
    await launch(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.tap(find.text('Entries & Notes'));
    await settle(t);
    await t.tap(find.text('App open'));
    await t.tap(find.text('Create the next entry'));
    await settle(t);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('entry_day_start'), 'onOpen');
    expect(prefs.getBool('entry_auto_advance'), isTrue);
  });

  testWidgets('automatic notes are added, changed and removed as rows', (t) async {
    db.seed(odometer: [
      odo(yesterday, 100, note: 'My Home'),
      odo(yesterday.add(const Duration(minutes: 5)), 110, note: 'Basement'),
      odo(yesterday.add(const Duration(minutes: 9)), 120, note: 'My Home'),
    ]);
    await launch(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    await t.tap(find.text('Entries & Notes'));
    await settle(t);
    Future<List<NoteRule>> saved() async =>
        NoteRule.decode((await SharedPreferences.getInstance()).getString('entry_note_rules') ?? '');
    expect(find.byTooltip('Delete'), findsNothing);

    // Every note used before is offered once, and one has to be picked
    await t.tap(find.text('Add a note'));
    await settle(t);
    expect(find.text('My Home'), findsOneWidget);
    await t.tap(find.text('Save'));
    await settle(t);
    expect(find.text('Your notes'), findsOneWidget);
    await t.tap(find.text('Basement'));
    await t.tap(find.text('2nd'));
    await t.tap(find.text('Sat'));
    await t.pump();
    await t.tap(find.text('Sun'));
    await t.pump();
    await t.tap(find.text('Save'));
    await settle(t);
    expect(find.text('2nd entry • Mon, Tue, Wed, Thu, Fri • All day'), findsOneWidget);
    expect((await saved()).single.note, 'Basement');

    await t.tap(find.text('Basement'));
    await settle(t);
    await t.tap(find.text('My Home'));
    await t.pump();
    await t.tap(find.text('Save'));
    await settle(t);
    expect((await saved()).single.note, 'My Home');

    await t.tap(find.byTooltip('Delete'));
    await settle(t);
    expect(find.text('Delete Automatic Note'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(await saved(), hasLength(1));
    await t.tap(find.byTooltip('Delete'));
    await settle(t);
    await t.tap(find.text('Delete'));
    await settle(t);
    expect(await saved(), isEmpty);
  });

  testWidgets('the reminder status never stays on "Checking"', (t) async {
    db.seed();
    await launch(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
    expect(find.textContaining('Checking'), findsNothing);
  });

  testWidgets('returning to the app refreshes the data', (t) async {
    db.seed(odometer: [odo(yesterday, 100)]);
    await launch(t);
    db.seed(odometer: [odo(yesterday, 100), odo(today, 130)]);
    await leaveAndReturn(t);
    expect(find.textContaining('130.0'), findsWidgets);
  });

  group('editing a reading', () {
    Future<void> edit(WidgetTester t, String text) async {
      await launch(t);
      await t.tap(find.text('24,998.0 km').last);
      await settle(t);
      await t.enterText(find.byType(TextField).first, text);
      await t.pump();
      await t.tap(find.text('Update Reading'));
      await settle(t);
    }

    testWidgets('can move past a thousand', (t) async {
      db.seed(odometer: [odo(yesterday, 24980), odo(today, 24998)]);
      await edit(t, '002.0');
      expect(db.updatedValues.single, contains(25002.0));
    });

    testWidgets('asks before saving below an earlier entry', (t) async {
      db.seed(odometer: [odo(yesterday, 24980), odo(today, 24998)]);
      await edit(t, '24100.0');
      expect(find.text('Lower than an earlier entry'), findsOneWidget);
      expect(db.updatedValues, isEmpty);
      await t.tap(find.text('Save anyway'));
      await settle(t);
      expect(db.updatedValues.single, contains(24100.0));
    });
  });

  group('home', () {
    testWidgets('shows maintenance and its reminder without other entries', (t) async {
      db.seed(maintenance: [service(now.subtract(const Duration(days: 90)), 'Air Checkup', days: 60)]);
      await launch(t);
      expect(find.text('Air Checkup Due'), findsOneWidget);
    });

    testWidgets("today's summary agrees with today's distance", (t) async {
      db.seed(odometer: [odo(yesterday, 100), odo(today, 130)]);
      await launch(t);
      final card = find.ancestor(of: find.text("Today's Summary"), matching: find.byType(Column)).first;
      expect(find.descendant(of: card, matching: find.text('30.0 km')), findsOneWidget);
    });

    testWidgets('spending bars follow new data', (t) async {
      final lastMonth = DateTime(now.year, now.month - 1, 15);
      db.seed(fuel: [fuel(today), fuel(lastMonth, cost: 1000)]);
      await launch(t);
      double bar() => t.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).last.value!;
      expect(bar(), 0.5);
      db.seed(fuel: [fuel(today, cost: 1000), fuel(lastMonth, cost: 1000)]);
      t.element(find.byType(FloatingActionButton)).read<BikeProvider>().loadData();
      await settle(t);
      expect(bar(), 1.0);
    });

    testWidgets('lists every maintenance category', (t) async {
      db.seed(maintenance: [for (final c in MaintenanceCategory.all) service(yesterday, c)]);
      await launch(t);
      for (final c in MaintenanceCategory.all) {
        expect(find.text(c), findsOneWidget);
      }
    });

    testWidgets('suggests a backup once there is enough to lose', (t) async {
      db.seed(odometer: [for (var i = 0; i < 60; i++) odo(yesterday, 100.0 + i)]);
      await launch(t);
      expect(find.text('Back up your data'), findsOneWidget);
    });

    testWidgets('a failed load is not shown as an empty app', (t) async {
      db.seed(odometer: [odo(yesterday, 100)]);
      db.failQueries = true;
      await launch(t);
      expect(find.text('Welcome to RideLog'), findsNothing);
      db.failQueries = false;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(find.text('Current Odometer'), findsOneWidget);
    });
  });

  group('fuel and maintenance forms', () {
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 9);
    String odometerField(WidgetTester t, int index) =>
        t.widgetList<TextField>(find.byType(TextField)).elementAt(index).controller!.text;

    testWidgets('fuel prefill ignores an advance entry', (t) async {
      db.seed(odometer: [odo(yesterday, 100), odo(tomorrow, 180)]);
      await launch(t);
      await openForm(t, 'Fuel\nEntry');
      expect(odometerField(t, 0), '100.0');
    });

    testWidgets('maintenance prefill ignores an advance entry', (t) async {
      db.seed(odometer: [odo(yesterday, 100), odo(tomorrow, 180)]);
      await launch(t);
      await openForm(t, 'Maintenance');
      final texts = t.widgetList<TextField>(find.byType(TextField)).map((f) => f.controller?.text);
      expect(texts, contains('100.0'));
    });

    testWidgets('a free service can be saved', (t) async {
      db.seed(odometer: [odo(yesterday, 100)]);
      await launch(t);
      await openForm(t, 'Maintenance');
      await t.enterText(find.byType(TextField).first, '0');
      await t.tap(find.textContaining('Save').last);
      await settle(t);
      expect(db.insertedValues, hasLength(1));
    });
  });

  group('history', () {
    testWidgets('search covers every month', (t) async {
      db.seed(odometer: [
        odo(yesterday, 200),
        odo(DateTime(now.year, now.month - 3, 5), 100, note: 'Temple trip'),
      ]);
      await launch(t);
      await goTo(t, 'History');
      await t.tap(find.byTooltip('Search'));
      await settle(t);
      await t.enterText(find.byType(TextField), 'temple');
      await settle(t);
      expect(find.text('Temple trip'), findsOneWidget);
    });

    testWidgets('fuel filter does not claim a day had 0 km', (t) async {
      db.seed(odometer: [odo(today, 200)], fuel: [fuel(today)]);
      await launch(t);
      await goTo(t, 'History');
      await t.tap(find.text('Fuel'));
      await settle(t);
      expect(find.text('0.0 km'), findsNothing);
    });
  });

  group('app lock', () {
    testWidgets('covers Settings when returning to the app', (t) async {
      db.seed(odometer: [odo(yesterday, 100)]);
      await launch(t);
      await t.tap(find.byTooltip('Settings'));
      await settle(t);
      expect(find.text('Export Data').hitTestable(), findsOneWidget);
      await (await SharedPreferences.getInstance()).setBool('fingerprint_enabled', true);
      await leaveAndReturn(t);
      expect(find.text('Export Data').hitTestable(), findsNothing);
    });

    testWidgets('cancelling the prompt does not bring it straight back', (t) async {
      var prompts = 0;
      const channel = MethodChannel('plugins.flutter.io/local_auth');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'authenticate') prompts++;
        return false;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      db.seed(odometer: [odo(yesterday, 100)]);
      await launch(t, prefs: {'fingerprint_enabled': true});
      expect(prompts, 1);

      // The prompt only takes focus, so the app never goes to the background
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(prompts, 1);

      await leaveAndReturn(t);
      expect(prompts, 2);
    });

    for (final enabled in [true, false]) {
      testWidgets('recent apps preview is ${enabled ? 'hidden' : 'shown'} with the lock ${enabled ? 'on' : 'off'}', (t) async {
        final calls = <Object?>[];
        const channel = MethodChannel('ridelog/privacy');
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.arguments);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        db.seed();
        await launch(t, prefs: {'fingerprint_enabled': enabled});
        expect(calls, [enabled]);
      });
    }

    testWidgets('back does not reach the screens underneath', (t) async {
      db.seed(odometer: [odo(yesterday, 100)]);
      await launch(t, prefs: {'fingerprint_enabled': true});
      final calls = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Exit RideLog?'), findsNothing);
      expect(calls, contains('SystemNavigator.pop'));
    });

    testWidgets('never shows entries before unlocking', (t) async {
      db.seed(odometer: [odo(yesterday, 100)]);
      SharedPreferences.setMockInitialValues(
          {'notification_rationale_shown': true, 'fingerprint_enabled': true});
      await t.pumpWidget(const MyApp());
      for (var i = 0; i < 10; i++) {
        expect(find.byType(FloatingActionButton).hitTestable(), findsNothing);
        await t.pump(const Duration(milliseconds: 100));
      }
      await settle(t);
    });
  });

  testWidgets('a planned return fits the odometer card on a narrow phone', (t) async {
    db.seed(odometer: [odo(DateTime(now.year + 1, 9, 30), 999999.9), odo(today, 999999.9), odo(yesterday, 100)]);
    SharedPreferences.setMockInitialValues({'notification_rationale_shown': true});
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(const MyApp());
    await settle(t);
    expect(find.textContaining('Back on'), findsOneWidget);
  });

  for (final scale in [1.0, 1.3, 1.5, 2.0]) {
    testWidgets('nothing overflows on a narrow phone at ${scale}x text', (t) async {
      db.seed(
        odometer: [
          for (var i = 0; i < 12; i++)
            odo(today.subtract(Duration(hours: 9 * i)), 24420.8 - i * 128.5, note: 'Office to home, long way round'),
        ],
        fuel: [fuel(today, note: 'Highway pump near the office'), fuel(yesterday, cost: 12500)],
        maintenance: [for (final c in MaintenanceCategory.all) service(today, c, days: 0)],
      );
      SharedPreferences.setMockInitialValues({'notification_rationale_shown': true});
      t.view.physicalSize = const Size(360, 760);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(const MyApp());
      await settle(t);

      Future<void> scrollThrough() async {
        for (var i = 0; i < 8; i++) {
          await t.drag(find.byType(Scrollable).first, const Offset(0, -400), warnIfMissed: false);
          await settle(t);
        }
        await t.drag(find.byType(Scrollable).first, const Offset(0, 5000), warnIfMissed: false);
        await settle(t);
      }

      // Large text pushes things below the fold, where they are not built yet
      Future<void> scrollToAndTap(String text) async {
        await t.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
        await Scrollable.ensureVisible(t.element(find.text(text).first), alignment: 0.5);
        await settle(t);
        expect(find.text(text).first.hitTestable(), findsOneWidget);
        await t.tap(find.text(text).first);
        await settle(t);
      }

      // An overflow is reported as an exception, which fails the test
      await scrollThrough();
      await goTo(t, 'Analytics');
      for (final tab in ['Distance', 'Fuel', 'Expenses']) {
        await scrollToAndTap(tab);
        await scrollThrough();
      }
      await goTo(t, 'History');
      await scrollThrough();
      await goTo(t, 'Home');
      await t.tap(find.byTooltip('Settings'));
      await settle(t);
      await scrollThrough();
      await scrollToAndTap('Entries & Notes');
      await scrollThrough();
      await scrollToAndTap('Add a note');
      await scrollThrough();
      await t.pageBack();
      await settle(t);
      await t.pageBack();
      await settle(t);
      await t.pageBack();
      await settle(t);
      for (final form in ['Odometer\nReading', 'Fuel\nEntry', 'Maintenance']) {
        await openForm(t, form);
        await t.tap(find.byIcon(Icons.close).last);
        await settle(t);
      }
    });
  }

  for (final saved in [24420.8, 1e23]) {
    testWidgets('huge numbers do not overflow the screen, over a saved $saved', (t) async {
      db.seed(odometer: [odo(yesterday, saved)]);
      SharedPreferences.setMockInitialValues({'notification_rationale_shown': true});
      t.view.physicalSize = const Size(360, 760);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(const MyApp());
      await settle(t);
      for (final form in ['Odometer\nReading', 'Fuel\nEntry', 'Maintenance']) {
        await openForm(t, form);
        for (var i = 0; i < find.byType(TextField).evaluate().length; i++) {
          for (final digits in [5, 6, 7, 8, 12, 20, 46]) {
            await t.enterText(find.byType(TextField).at(i), '9' * digits);
            await t.pump();
          }
        }
        Navigator.of(t.element(find.byIcon(Icons.close).last)).pop();
        await settle(t);
      }
    });
  }

  testWidgets('Analytics opens with a huge saved reading', (t) async {
    // Used to hang in the chart, which cannot space an axis this long
    db.seed(odometer: [odo(now, 1e46), odo(yesterday, 24420.8)]);
    await launch(t);
    await goTo(t, 'Analytics');
    expect(find.byType(BarChart), findsOneWidget);
    expect(t.widget<BarChart>(find.byType(BarChart)).data.maxY, lessThan(2e6));
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('a first reading above the meter limit is refused', (t) async {
    db.seed(maintenance: [service(today, 'Other')]);
    await launch(t);
    await saveReading(t, '9999999');
    expect(find.textContaining("can't be more than"), findsOneWidget);
    expect(db.insertedValues, isEmpty);
  });

  testWidgets('replacing data on import is a single transaction', (t) async {
    db.seed(odometer: [odo(yesterday, 100)]);
    await launch(t);
    db.statements.clear();
    final provider = t.element(find.byType(FloatingActionButton)).read<BikeProvider>();
    await t.runAsync(() => provider.importData(
        CsvImportData(odometer: [odo(yesterday, 500)]), replaceExisting: true));
    await settle(t);
    expect(db.statements.where((s) => s.startsWith('BEGIN')), hasLength(1));
    expect(db.statements.where((s) => s.startsWith('DELETE')), hasLength(3));
    expect(db.statements.where((s) => s.startsWith('INSERT')), hasLength(1));
  });
}
