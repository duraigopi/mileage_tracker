import '../models/fuel_entry.dart';

const kMileageNote = 'Log every fill-up, and mark full tanks for the most accurate mileage';

/// Distance covered on a known amount of fuel.
class Mileage {
  final double km;
  final double liters;

  /// Measured between full tanks, so [liters] is what was really used rather
  /// than an estimate from what was bought.
  final bool fullTanks;

  const Mileage({required this.km, required this.liters, required this.fullTanks});

  double get kmPerLiter => km / liters;

  /// How it was worked out, e.g. "1140.5 km ÷ 18.62 L between fill-ups".
  String get explanation =>
      '${km.toStringAsFixed(1)} km ÷ ${liters.toStringAsFixed(2)} L between ${fullTanks ? 'full tanks' : 'fill-ups'}';
}

/// Mileage over the fills from [start] up to (not including) [endExclusive],
/// counting from the last fill before [start].
///
/// Between two full tanks, everything filled after the first one has been
/// used. With fewer than two marked as full, it is taken from the first fill
/// to the last, leaving out the last one, which is still in the tank. Null when
/// there are not two fills with readings to measure between.
Mileage? mileageOf(List<FuelEntry> fills, {DateTime? start, DateTime? endExclusive}) {
  final sorted = [
    for (final f in fills)
      if (endExclusive == null || f.date.isBefore(endExclusive)) f,
  ]..sort((a, b) => a.date.compareTo(b.date));

  Mileage? between(List<int> marks, {required bool fullTanks}) {
    final first = start == null ? 0 : marks.lastIndexWhere((i) => sorted[i].date.isBefore(start));
    final from = first < 0 ? 0 : first;
    if (marks.length - from < 2) return null;
    final (a, b) = (marks[from], marks.last);
    final km = sorted[b].odometerReading - sorted[a].odometerReading;
    final used = fullTanks ? sorted.sublist(a + 1, b + 1) : sorted.sublist(a, b);
    final liters = used.fold<double>(0, (sum, f) => sum + f.liters);
    return km > 0 && liters > 0 ? Mileage(km: km, liters: liters, fullTanks: fullTanks) : null;
  }

  // A fill saved without a reading cannot be measured from, but its fuel counts
  final known = [
    for (var i = 0; i < sorted.length; i++)
      if (sorted[i].odometerReading > 0) i,
  ];
  return between([for (final i in known) if (sorted[i].fullTank) i], fullTanks: true) ??
      between(known, fullTanks: false);
}
