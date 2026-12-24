import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Earliest date any entry can be dated.
final DateTime kFirstEntryDate = DateTime(2020);

/// Latest return day that can be chosen when going away.
final DateTime kLastReturnDate = DateTime(2100, 12, 31);

/// Today with the time component stripped.
DateTime todayStart() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

/// Calendar days from [from] to [to], whatever their times.
int calendarDaysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// "today", "yesterday" or "5 days ago".
String daysAgoText(int days) => switch (days) {
      <= 0 => 'today',
      1 => 'yesterday',
      _ => '$days days ago',
    };

/// Latest date an entry can be dated: tomorrow, so a reading can be recorded
/// in advance. Weekdays in [daysOff] (1 = Monday) are skipped over, so with
/// the weekend off, Friday and Saturday reach to Monday.
DateTime latestEntryDate({DateTime? now, Set<int> daysOff = const {}}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  for (var days = 1; days <= 7; days++) {
    final date = DateUtils.addDaysToDate(today, days);
    if (!daysOff.contains(date.weekday)) return date;
  }
  return DateUtils.addDaysToDate(today, 1); // every day is off
}

/// Last day calendars show. The next month can be opened from day
/// [nextMonthFrom] of this one, even though its days cannot be chosen for an
/// entry yet; null leaves it closed.
DateTime lastCalendarDate({
  DateTime? now,
  Set<int> daysOff = const {},
  int? nextMonthFrom,
}) {
  final today = now ?? DateTime.now();
  final latest = latestEntryDate(now: today, daysOff: daysOff);
  final nextMonth = DateTime(today.year, today.month + 1);
  return nextMonthFrom != null && today.day >= nextMonthFrom && nextMonth.isAfter(latest) ? nextMonth : latest;
}

/// Whether a week or month starting on [start] can be opened yet: once an
/// entry can be dated in it, it holds one ([lastEntry] is the latest), or it is
/// on the calendar early.
bool canViewPeriodStarting(
  DateTime start, {
  DateTime? now,
  Set<int> daysOff = const {},
  int? nextMonthFrom,
  DateTime? lastEntry,
}) =>
    !start.isAfter(lastCalendarDate(
      now: now,
      daysOff: daysOff,
      nextMonthFrom: nextMonthFrom,
    )) ||
    lastEntry != null && !start.isAfter(lastEntry);

/// Time for an advance entry created at [time]: the same clock time in the
/// morning (5:50 PM becomes 5:50 AM), or an hour before the limit if that is
/// not earlier than [before] (minutes after midnight).
TimeOfDay advanceEntryTime(TimeOfDay time, {required int before}) {
  var minutes = (time.hour % 12) * 60 + time.minute;
  if (minutes >= before) minutes = before > 60 ? before - 60 : 0;
  return TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
}

/// Exclusive upper bound for "today" — anything at or after this belongs to an
/// advance entry and must not be counted in today's totals.
DateTime tomorrowStart() => todayStart().add(const Duration(days: 1));

/// True when [date] falls after today, i.e. the entry is recorded in advance.
bool isAdvanceEntryDate(DateTime date) =>
    DateUtils.dateOnly(date).isAfter(todayStart());

/// "Mon, Jan 04", with the year unless it is this one.
String formatAdvanceDate(DateTime date) =>
    DateFormat(date.year == DateTime.now().year ? 'EEE, MMM dd' : 'EEE, MMM dd, yyyy').format(date);

/// Keeps [date] inside the range the date picker accepts.
DateTime _clampEntryDate(DateTime date, DateTime last) {
  if (DateUtils.dateOnly(date).isAfter(last)) return last;
  if (date.isBefore(kFirstEntryDate)) return kFirstEntryDate;
  return date;
}

/// Builds the timestamp an entry is stored with.
///
/// The time picker only offers hours and minutes, so [second] carries the
/// precision it cannot: the clock reading at save time for a new entry, or the
/// original value when an existing entry's time was left untouched. It is 0
/// when the user picked a time by hand — they chose a whole minute.
DateTime composeEntryDateTime({
  required DateTime date,
  required TimeOfDay time,
  int second = 0,
}) =>
    DateTime(date.year, date.month, date.day, time.hour, time.minute, second);

/// Date picker shared by the add/edit sheets. Advance dates are selectable so
/// readings can be recorded ahead of time, up to [latestEntryDate] unless
/// [anyFutureDay] is set.
Future<DateTime?> showEntryDatePicker(
  BuildContext context,
  DateTime initialDate, {
  required Set<int> daysOff,
  required int? nextMonthFrom,
  bool anyFutureDay = false,
}) {
  final latest = anyFutureDay ? kLastReturnDate : latestEntryDate(daysOff: daysOff);
  return showDatePicker(
    context: context,
    initialDate: _clampEntryDate(initialDate, latest),
    firstDate: kFirstEntryDate,
    lastDate: anyFutureDay
        ? latest
        : lastCalendarDate(
            daysOff: daysOff,
            nextMonthFrom: nextMonthFrom,
          ),
    selectableDayPredicate: (day) => !day.isAfter(latest),
  );
}
