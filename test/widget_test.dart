import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mileage_app/main.dart';

import 'support/fake_database.dart';

void main() {
  setUp(() {
    FakeDatabase()
      ..install()
      ..seed();
    SharedPreferences.setMockInitialValues({'notification_rationale_shown': true});
  });

  testWidgets('launches to the empty home screen', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('RideLog'), findsOneWidget);
    expect(find.text('Welcome to Bike Tracker'), findsOneWidget);
  });

  testWidgets('Analytics opens with no entries', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Analytics'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Distance'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
