import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/fuel_entry.dart';
import 'package:mileage_app/utils/mileage.dart';

void main() {
  FuelEntry fill(int day, double odometer, double liters, {bool full = false, int month = 11}) => FuelEntry(
      date: DateTime(2026, month, day, 9),
      odometerReading: odometer,
      liters: liters,
      pricePerLiter: 100,
      totalCost: liters * 100,
      fullTank: full);

  test('the latest fill is not counted, as it has not been used yet', () {
    final m = mileageOf([fill(1, 1000, 5), fill(10, 1300, 6), fill(20, 1600, 9)])!;
    expect((m.km, m.liters, m.fullTanks), (600, 11, false));
    expect(m.kmPerLiter, closeTo(54.5, 0.1));
  });

  test('between full tanks, what was put in is what was used', () {
    // Partial fill before the first full tank is left out
    final m = mileageOf([
      fill(1, 900, 3),
      fill(5, 1000, 8, full: true),
      fill(10, 1200, 2),
      fill(20, 1500, 8, full: true),
      fill(25, 1600, 4),
    ])!;
    expect((m.km, m.liters, m.fullTanks), (500, 10, true));
  });

  test('one full tank is not enough to measure from', () {
    expect(mileageOf([fill(1, 1000, 5), fill(10, 1300, 6, full: true)])!.fullTanks, isFalse);
  });

  test('unknown without two fills that have readings', () {
    expect(mileageOf([]), isNull);
    expect(mileageOf([fill(1, 1000, 5)]), isNull);
    expect(mileageOf([fill(1, 0, 5), fill(2, 1000, 5)]), isNull);
    expect(mileageOf([fill(1, 1000, 5), fill(2, 1000, 5)]), isNull);
  });

  test('a period starts from the fill before it', () {
    final fills = [fill(28, 1000, 5, month: 10), fill(10, 1300, 6), fill(3, 1700, 9, month: 12)];
    final november = mileageOf(fills, start: DateTime(2026, 11), endExclusive: DateTime(2026, 12))!;
    expect((november.km, november.liters), (300, 5));
    expect(mileageOf(fills, start: DateTime(2027), endExclusive: DateTime(2027, 2)), isNull);
  });

  test('order does not matter', () {
    expect(mileageOf([fill(10, 1300, 6), fill(1, 1000, 5)])!.km, 300);
  });
}
