import '../models/odometer_entry.dart';

/// Consecutive days with an odometer entry, ending today.
///
/// Today may still be missing its entry without ending the streak, but only
/// today: if yesterday is empty too, there is no current streak.
int currentRideStreak(List<OdometerEntry> entries, DateTime now) {
  final days = {
    for (final e in entries) DateTime(e.date.year, e.date.month, e.date.day),
  };
  DateTime dayBefore(DateTime d) => DateTime(d.year, d.month, d.day - 1);

  var day = DateTime(now.year, now.month, now.day);
  if (!days.contains(day)) day = dayBefore(day);

  var streak = 0;
  while (days.contains(day)) {
    streak++;
    day = dayBefore(day);
  }
  return streak;
}
