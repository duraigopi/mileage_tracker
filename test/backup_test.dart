import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/main.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:mileage_app/services/csv_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_database.dart';

/// Keeps the exported file in memory and hands it back on import.
class FakePicker extends FilePickerPlatform {
  Uint8List? file;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    file = bytes;
    return null;
  }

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
  }) async =>
      FilePickerResult([PlatformFile(name: 'b.csv', size: file!.length, bytes: file)]);
}

void main() {
  final picker = FakePicker();
  final changed = <String, Object>{
    'notification_rationale_shown': true,
    'theme_mode': 'dark',
    'notifications_pref_enabled': false,
    'fingerprint_enabled': true,
    'entry_auto_advance': true,
    'entry_day_start_lead': 45,
  };

  setUp(() {
    FilePickerPlatform.instance = picker;
    FakeDatabase()
      ..install()
      ..seed(odometer: [OdometerEntry(date: DateTime(2026, 12, 24), reading: 100, note: 'A')]);
    PackageInfo.setMockInitialValues(
        appName: 'RideLog', packageName: 'x', version: '1.2.3', buildNumber: '4', buildSignature: '');
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> openSettings(WidgetTester t, Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    t.view.physicalSize = const Size(900, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MyApp());
    await settle(t);
    await t.tap(find.byTooltip('Settings'));
    await settle(t);
  }

  Future<void> export(WidgetTester t) async {
    // Without the lock, which would cover the screen; it is set once open
    await openSettings(t, {...changed}..remove('fingerprint_enabled'));
    await (await SharedPreferences.getInstance()).setBool('fingerprint_enabled', true);
    await t.tap(find.text('Export Data'));
    await settle(t);
  }

  testWidgets('the export holds the settings and app details', (t) async {
    await export(t);
    final text = utf8.decode(picker.file!);
    final settings = parseCsv(text).settings;
    expect(settings, containsPair('theme_mode', 'dark'));
    expect(settings, containsPair('notifications_pref_enabled', 'false'));
    expect(settings, containsPair('fingerprint_enabled', 'true'));
    expect(settings, containsPair('entry_auto_advance', 'true'));
    expect(settings, containsPair('entry_day_start_lead', '45'));
    expect(settings, containsPair('entry_next_month_day', '30'));
    expect(text, contains('Version,1.2.3 (4)'));
  });

  for (final restore in [true, false]) {
    testWidgets('import ${restore ? 'restores' : 'can leave'} the settings', (t) async {
      await export(t);
      await t.pumpWidget(const SizedBox());
      await openSettings(t, {'notification_rationale_shown': true, 'theme_mode': 'light'});
      await t.tap(find.text('Import Data'));
      await settle(t);
      if (!restore) await t.tap(find.text('Also restore app settings'));
      await t.pump();
      await t.tap(find.text('Merge'));
      await settle(t);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_mode'), restore ? 'dark' : 'light');
      expect(prefs.getInt('entry_day_start_lead'), restore ? 45 : null);
      expect(prefs.getBool('notifications_pref_enabled'), restore ? false : null);
      expect(prefs.getBool('fingerprint_enabled'), isNull);
      expect(find.textContaining('turn Fingerprint Lock on'), restore ? findsOneWidget : findsNothing);
    });
  }
}
