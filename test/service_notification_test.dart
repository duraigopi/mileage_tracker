import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/main.dart';
import 'package:mileage_app/models/maintenance_entry.dart';
import 'package:mileage_app/providers/bike_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_database.dart';

void main() {
  final now = DateTime.now();
  final db = FakeDatabase();

  MaintenanceEntry service(int daysAgo) => MaintenanceEntry(
      date: DateTime(now.year, now.month, now.day - daysAgo, 23, 59),
      category: 'Air Checkup',
      cost: 0,
      reminderDays: 60);

  setUp(() {
    db.install();
    SharedPreferences.setMockInitialValues({'notification_rationale_shown': true});
    PackageInfo.setMockInitialValues(
        appName: 'RideLog', packageName: 'x', version: '1', buildNumber: '1', buildSignature: '');
  });

  test('a service is due from the start of its day, whatever time the last one was', () async {
    final provider = BikeProvider();
    db.seed(maintenance: [service(60)]);
    await provider.loadData();
    expect(provider.dueReminders.single.daysSince, 60);
    db.seed(maintenance: [service(59)]);
    await provider.loadData();
    expect(provider.dueReminders, isEmpty);
  });

  testWidgets('a due service is notified when the app opens, once, and at no other time', (t) async {
    final calls = <MethodCall>[];
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async {
        calls.add(call);
        return call.method == 'initialize' || call.method == 'areNotificationsEnabled' ? true : null;
      },
    );
    List<MethodCall> shown() => calls.where((c) => c.method == 'show').toList();
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
    }

    Future<void> leaveAndReturn() async {
      for (final state in const [
        AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await settle();
    }

    db.seed(maintenance: [service(10)]);
    await t.pumpWidget(const MyApp());
    await settle();
    expect(shown(), isEmpty);

    // It becomes due while the app is in use, e.g. by saving an entry
    db.seed(maintenance: [service(90)]);
    await t.element(find.byType(Scaffold).first).read<BikeProvider>().loadData();
    await settle();
    expect(find.text('Air Checkup Due'), findsOneWidget);
    expect(shown(), isEmpty);

    await leaveAndReturn();
    expect(shown(), hasLength(1));
    expect(shown().single.arguments['platformSpecifics']['largeIcon'], 'ic_notification_large');
    await leaveAndReturn();
    expect(shown(), hasLength(1));
    expect(calls.where((c) => c.method == 'zonedSchedule'), isEmpty);
  });
}
