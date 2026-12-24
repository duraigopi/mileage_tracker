import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/maintenance_entry.dart';
import 'package:mileage_app/services/service_reminder_tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<String> shown;
  Future<bool> post(String category) async {
    shown.add(category);
    return true;
  }

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    shown = [];
  });

  test('does not repeat after an app restart', () async {
    await ServiceReminderTracker().sync({'Oil Change': 1}, post);
    await ServiceReminderTracker().sync({'Oil Change': 1}, post);
    expect(shown, ['Oil Change']);
  });

  test('a reminder that could not be shown is retried', () async {
    final tracker = ServiceReminderTracker();
    await tracker.sync({'Oil Change': 1}, (_) async => false);
    await tracker.sync({'Oil Change': 1}, post);
    expect(shown, ['Oil Change']);
  });

  test('an error while posting is contained and retried', () async {
    final tracker = ServiceReminderTracker();
    await tracker.sync({'Oil Change': 1}, (_) async => throw StateError('x'));
    await tracker.sync({'Oil Change': 1}, post);
    expect(shown, ['Oil Change']);
  });

  test('overlapping syncs post once', () async {
    final tracker = ServiceReminderTracker();
    await Future.wait([
      tracker.sync({'Oil Change': 1}, post),
      tracker.sync({'Oil Change': 1}, post),
    ]);
    expect(shown, ['Oil Change']);
  });

  test('notifies again for a newer entry', () async {
    final tracker = ServiceReminderTracker();
    await tracker.sync({'Oil Change': 1}, post);
    await tracker.sync({'Oil Change': 2}, post);
    expect(shown, ['Oil Change', 'Oil Change']);
  });

  test('notifies again once a cleared reminder is due again', () async {
    final tracker = ServiceReminderTracker();
    await tracker.sync({'Oil Change': 1}, post);
    await tracker.sync({}, post);
    await tracker.sync({'Oil Change': 1}, post);
    expect(shown, ['Oil Change', 'Oil Change']);
  });

  test('every category gets its own notification id', () {
    final categories = [...MaintenanceCategory.all, 'Chain Lube', 'Tyres'];
    expect(categories.map(serviceNotificationId).toSet().length, categories.length);
  });
}
