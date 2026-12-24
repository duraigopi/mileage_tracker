import '../models/odometer_entry.dart';

/// Chronological order, with a stable tiebreak on id so entries sharing a
/// timestamp still have a definite predecessor.
bool _isBefore(OdometerEntry a, OdometerEntry b) {
  final byDate = a.date.compareTo(b.date);
  if (byDate != 0) return byDate < 0;
  return (a.id ?? 0) < (b.id ?? 0);
}

/// Distance covered to reach [entry] — the gap from the reading immediately
/// before it in time. Returns 0 for the earliest entry, or when the reading
/// did not advance.
///
/// Ordering is chronological, never by reading: carrying a day's closing
/// reading over as the next day's opening entry gives two entries the same
/// value, and ordering those by reading would hand the distance to whichever
/// happened to sort first rather than to the entry that actually earned it.
double distanceFromPrevious(List<OdometerEntry> entries, OdometerEntry entry) {
  OdometerEntry? previous;
  for (final candidate in entries) {
    if (identical(candidate, entry)) continue;
    if (candidate.id != null && candidate.id == entry.id) continue;
    if (!_isBefore(candidate, entry)) continue;
    if (previous == null || _isBefore(previous, candidate)) {
      previous = candidate;
    }
  }
  if (previous == null) return 0;
  final distance = entry.reading - previous.reading;
  return distance > 0 ? distance : 0;
}

/// Highest reading recorded at or before [dateTime], or 0 if there is none.
double highestReadingAsOf(List<OdometerEntry> entries, DateTime dateTime) {
  var highest = 0.0;
  for (final e in entries) {
    if (!e.date.isAfter(dateTime) && e.reading > highest) highest = e.reading;
  }
  return highest;
}

/// The lowest-reading entry dated after [dateTime], or null if there is none.
///
/// A new reading above it would leave that later entry below an earlier one,
/// which an odometer cannot do. It is usually an advance entry whose value was
/// an estimate, so callers should flag this rather than refuse the save.
OdometerEntry? lowestEntryAfterIn(
  List<OdometerEntry> entries,
  DateTime dateTime,
) {
  OdometerEntry? lowest;
  for (final candidate in entries) {
    if (!candidate.date.isAfter(dateTime)) continue;
    if (lowest == null || candidate.reading < lowest.reading) {
      lowest = candidate;
    }
  }
  return lowest;
}

/// Distance covered from [start] up to (not including) [endExclusive].
///
/// Measured from the highest reading before the period, so km ridden between
/// that reading and the period's first one are counted, and the days of a
/// period add up to its total. With no earlier reading, the lowest reading in
/// the period is the starting point.
double distanceInPeriod(
  List<OdometerEntry> entries,
  DateTime start,
  DateTime endExclusive,
) {
  double? highest;
  double? lowest;
  double? before;
  for (final e in entries) {
    if (e.date.isBefore(start)) {
      if (before == null || e.reading > before) before = e.reading;
    } else if (e.date.isBefore(endExclusive)) {
      if (highest == null || e.reading > highest) highest = e.reading;
      if (lowest == null || e.reading < lowest) lowest = e.reading;
    }
  }
  if (highest == null) return 0;
  final distance = highest - (before ?? lowest!);
  return distance > 0 ? distance : 0;
}
