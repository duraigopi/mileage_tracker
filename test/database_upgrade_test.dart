import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/services/database_service.dart';

import 'support/fake_database.dart';

void main() {
  test('older fills are not taken for full tanks, as nobody was asked', () async {
    final db = FakeDatabase()
      ..userVersion = 4
      ..install()
      ..seed();
    await DatabaseService().getFuelEntries();
    final changes = db.statements.where((s) => s.startsWith(RegExp('UPDATE|ALTER|DELETE|DROP|CREATE')));
    expect(changes, ['UPDATE fuel_entries SET full_tank = 0']);
  });
}
