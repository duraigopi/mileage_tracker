import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/main.dart';
import 'package:mileage_app/models/fuel_entry.dart';
import 'package:mileage_app/models/maintenance_entry.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/services/csv_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_database.dart';

class _PickedFile extends FilePickerPlatform {
  final String content;
  _PickedFile(this.content);

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    return FilePickerResult([PlatformFile(name: 'b.csv', size: bytes.length, bytes: bytes)]);
  }
}

void main() {
  final db = FakeDatabase();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 0, 1);
  DateTime daysAgo(int days) => DateTime(now.year, now.month, now.day - days, 12);
  OdometerEntry odo(DateTime date, double reading, {String? note}) =>
      OdometerEntry(date: date, reading: reading, note: note);
  FuelEntry fuel(DateTime date, double odometer, double liters, {bool full = false}) => FuelEntry(
      date: date, odometerReading: odometer, liters: liters, pricePerLiter: 100, totalCost: liters * 100, fullTank: full);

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
    t.view.physicalSize = const Size(900, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MyApp());
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await settle(t);
  }

  Future<void> openForm(WidgetTester t, String label) async {
    await tap(t, find.byType(FloatingActionButton));
    await tap(t, find.text(label).last);
  }

  String fieldText(WidgetTester t, int index) =>
      t.widget<TextField>(find.byType(TextField).at(index)).controller!.text;

  group('app lock', () {
    void mockAuth(WidgetTester t, {required bool hasScreenLock, required String code}) {
      const channel = MethodChannel('plugins.flutter.io/local_auth');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isDeviceSupported') return hasScreenLock;
        throw PlatformException(code: code);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    testWidgets('says why it cannot open on a phone without a screen lock', (t) async {
      mockAuth(t, hasScreenLock: false, code: 'PasscodeNotSet');
      db.seed(odometer: [odo(daysAgo(1), 100)]);
      await launch(t, prefs: {'fingerprint_enabled': true});
      expect(find.textContaining('no screen lock').hitTestable(), findsOneWidget);
      expect(find.byType(FloatingActionButton).hitTestable(), findsNothing);
    });

    testWidgets('says so after too many attempts', (t) async {
      mockAuth(t, hasScreenLock: true, code: 'LockedOut');
      db.seed(odometer: [odo(daysAgo(1), 100)]);
      await launch(t, prefs: {'fingerprint_enabled': true});
      expect(find.textContaining('Too many attempts').hitTestable(), findsOneWidget);
    });
  });

  group('importing', () {
    test('impossible values are refused', () {
      const odometer = '$kOdometerSection\nDate,Time,Reading (km),Note\n';
      for (final row in [
        '01-12-2026,10:00,NaN,', '01-12-2026,10:00,Infinity,', '01-12-2026,10:00,-5,',
        '01-12-2026,10:00,9e30,', '01-12-2026,10:00,0,', '01-12-2126,10:00,5,', '01-12-1926,10:00,5,',
      ]) {
        final data = parseCsv('$odometer$row');
        expect(data.odometer, isEmpty, reason: row);
        expect(data.errors, hasLength(1), reason: row);
      }
      expect(parseCsv('${odometer}01-12-2026,10:00,999999.9,').odometer, hasLength(1));

      const fuelHeader = '$kFuelSection\nDate,Time,Odometer (km),Liters,Rate,Amount,Note\n';
      expect(parseCsv('${fuelHeader}01-12-2026,10:00,100,-1,100,500,').errors, hasLength(1));
      // A fill saved before any reading has 0 km
      expect(parseCsv('${fuelHeader}01-12-2026,10:00,0,5,100,500,').fuel, hasLength(1));

      const service = '$kMaintenanceSection\nDate,Time,Category,Cost,Odometer (km),Note,Reminder (days),Reminder (km)\n';
      expect(parseCsv('${service}01-12-2026,10:00,Washing,50,-3,,,').errors, hasLength(1));
      expect(parseCsv('${service}01-12-2026,10:00,Washing,50,,,-3,').errors, hasLength(1));
      expect(parseCsv('${service}01-12-2026,10:00,Washing,0,,,60,1500.5').maintenance, hasLength(1));
    });

    testWidgets('Replace All asks again and can be cancelled', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 100), odo(daysAgo(2), 90)]);
      await launch(t);
      FilePickerPlatform.instance = _PickedFile(buildCsv(odometer: [odo(daysAgo(3), 50)], fuel: [], maintenance: []));
      await tap(t, find.byTooltip('Settings'));
      db.statements.clear();

      await tap(t, find.text('Import Data'));
      await tap(t, find.text('Replace All'));
      expect(find.textContaining('2 entries'), findsOneWidget);
      await tap(t, find.text('Cancel'));
      expect(db.statements.where((s) => s.startsWith('DELETE')), isEmpty);

      await tap(t, find.text('Import Data'));
      await tap(t, find.text('Replace All'));
      await tap(t, find.text('Delete and replace'));
      expect(db.statements.where((s) => s.startsWith('DELETE')), hasLength(3));
    });
  });

  group('deleting', () {
    Future<void> swipe(WidgetTester t) async {
      await t.drag(find.textContaining('24,430.5').first, const Offset(-800, 0));
      await settle(t);
      await tap(t, find.text('Delete').last);
    }

    testWidgets('a swipe that fails keeps the entry and says so', (t) async {
      db.seed(odometer: [odo(today, 24430.5)]);
      await launch(t);
      await tap(t, find.text('History'));
      db.failWrites = true;
      await swipe(t);
      expect(find.textContaining('24,430.5').hitTestable(), findsOneWidget);
      expect(find.textContaining("Couldn't delete"), findsOneWidget);
    });

    testWidgets('a swipe can be undone', (t) async {
      db.seed(odometer: [odo(today, 24430.5, note: 'Office')]);
      await launch(t);
      await tap(t, find.text('History'));
      await swipe(t);
      expect(db.statements.last, startsWith('DELETE'));
      await tap(t, find.text('Undo'));
      // The same id, so nothing takes it for a new entry
      expect(db.insertedValues.single, containsAll([1, 24430.5, 'Office']));
    });

    testWidgets('a delete from the form can be undone', (t) async {
      db.seed(maintenance: [MaintenanceEntry(date: today, category: 'Washing', cost: 5)]);
      await launch(t);
      await tap(t, find.textContaining('Washing  ').first);
      await tap(t, find.text('Delete'));
      await tap(t, find.text('Delete').last);
      await tap(t, find.text('Undo'));
      expect(db.insertedValues.single, containsAll([1, 'Washing']));
    });

    testWidgets('the offer to undo goes away', (t) async {
      db.seed(odometer: [odo(today, 24430.5)]);
      await launch(t);
      await tap(t, find.text('History'));
      await swipe(t);
      expect(find.text('Undo'), findsOneWidget);
      await settle(t);
      await settle(t);
      expect(find.text('Undo'), findsNothing);
    });
  });

  group('two decimals', () {
    testWidgets('the next reading is not taken past the next thousand', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 24430.55)]);
      await launch(t);
      await openForm(t, 'Odometer\nReading');
      expect(fieldText(t, 0), '430.55');
      expect(find.textContaining('25,430'), findsNothing);
    });

    testWidgets('changing the note leaves the reading alone', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 24430.55, note: 'a')]);
      await launch(t);
      await tap(t, find.text('24,430.55 km'));
      await t.enterText(find.byType(TextField).last, 'b');
      await tap(t, find.text('Update Reading'));
      expect(db.updatedValues.single, containsAll([24430.55, 'b']));
    });

    testWidgets('editing a service keeps its km reminder', (t) async {
      db.seed(maintenance: [
        MaintenanceEntry(date: daysAgo(1), category: 'Washing', cost: 5, reminderKm: 1500.5),
      ]);
      await launch(t);
      await tap(t, find.textContaining('Washing  ').first);
      await tap(t, find.textContaining('Update').last);
      expect(db.updatedValues.single, contains(1500.5));
    });
  });

  group('getting around', () {
    testWidgets('back goes to Home before asking to exit', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 100)]);
      await launch(t);
      await tap(t, find.text('Analytics'));
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Exit RideLog?'), findsNothing);
      expect(find.text('Current Odometer'), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.text('Exit RideLog?'), findsOneWidget);
    });

    testWidgets('History and Analytics keep the month shown', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 100)]);
      await launch(t);
      final month = find.textContaining(RegExp(r'^[A-Z][a-z]+ 20\d\d$'));
      String shown() => t.widget<Text>(month.first).data!;
      final current = <String>[];
      for (final tab in ['History', 'Analytics']) {
        await tap(t, find.text(tab).last);
        current.add(shown());
        await tap(t, find.byIcon(Icons.chevron_left));
        final previous = shown();
        expect(previous, isNot(current.last));
        await tap(t, find.text('Home').last);
        await tap(t, find.text(tab).last);
        expect(shown(), previous);
        // Back on the current month it follows the calendar again
        await tap(t, find.byIcon(Icons.chevron_right));
        expect(shown(), current.last);
      }
    });

    testWidgets('search finds services by their category', (t) async {
      db.seed(maintenance: [
        MaintenanceEntry(date: today, category: 'Oil Change', cost: 5),
        MaintenanceEntry(date: today, category: 'Washing', cost: 5),
      ]);
      await launch(t);
      await tap(t, find.text('History'));
      await tap(t, find.byTooltip('Search'));
      await t.enterText(find.byType(TextField).first, 'oil');
      await settle(t);
      expect(find.textContaining('Oil Change  '), findsOneWidget);
      expect(find.textContaining('Washing  '), findsNothing);
    });
  });

  group('fuel', () {
    testWidgets('a full tank can be marked, and is kept when editing', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 24420.8)]);
      await launch(t);
      await openForm(t, 'Fuel\nEntry');
      await t.enterText(find.byType(TextField).at(1), '500');
      await tap(t, find.text('Full tank'));
      await tap(t, find.text('Save Fuel Entry'));
      expect(db.statements.last, contains('full_tank'));
      expect(FuelEntry.fromMap({...fuel(today, 1, 1, full: true).toMap()}).fullTank, isTrue);

      db.seed(fuel: [fuel(today, 24425, 5, full: true)]);
      await t.pumpWidget(const SizedBox());
      await launch(t);
      await tap(t, find.textContaining('5.00 L').first);
      expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
    });

    test('full tanks are in the backup, and older files still open', () {
      final csv = buildCsv(
          odometer: [], fuel: [fuel(daysAgo(2), 1, 1, full: true), fuel(daysAgo(1), 2, 1)], maintenance: []);
      expect(parseCsv(csv).fuel.map((e) => e.fullTank), [true, false]);
      final old = parseCsv('$kFuelSection\nDate,Time,Odometer (km),Liters,Rate,Amount,Note\n01-12-2026,10:00,1,5,100,500,x');
      expect(old.fuel.single.fullTank, isFalse);
    });

    testWidgets('mileage leaves out fuel that is not used yet', (t) async {
      db.seed(odometer: [odo(daysAgo(20), 1000), odo(daysAgo(1), 1600)],
          fuel: [fuel(daysAgo(20), 1000, 10), fuel(daysAgo(1), 1500, 8)]);
      await launch(t);
      expect(find.text('50.0 km/l'), findsWidgets);
    });

    testWidgets('figures without data are not shown as zero', (t) async {
      db.seed(odometer: [odo(daysAgo(1), 100)]);
      await launch(t);
      expect(find.text('0.0 km/l'), findsNothing);
      expect(find.text('--'), findsWidgets);
      expect(find.text('Fuel cost per km'), findsOneWidget);
    });
  });

  testWidgets('due services say when they were last done', (t) async {
    db.seed(maintenance: [
      MaintenanceEntry(date: today, category: 'Washing', cost: 5, reminderDays: 0),
      MaintenanceEntry(date: daysAgo(1), category: 'Air Checkup', cost: 5, reminderDays: 1),
      MaintenanceEntry(date: daysAgo(70), category: 'Oil Change', cost: 5, reminderDays: 60),
    ]);
    await launch(t);
    for (final text in ['Last done today', 'Last done yesterday', 'Last done 70 days ago']) {
      expect(find.text(text), findsOneWidget);
    }
  });
}
