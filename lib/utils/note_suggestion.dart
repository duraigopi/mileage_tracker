import 'dart:convert';

import '../models/odometer_entry.dart';

/// Minutes in a day; as [NoteRule.until] it means the end of the day.
const int kDayMinutes = 24 * 60;

/// A note the user wants filled in automatically, and when.
class NoteRule {
  static const int maxEntryNumber = 5;

  final String note;

  /// Which entry of the day it is for (1 = first), or null for any.
  final int? entryNumber;

  /// Weekdays it applies on (1 = Monday).
  final Set<int> days;

  /// Minutes after midnight, [until] not included. A range that ends before
  /// it starts runs past midnight.
  final int from;
  final int until;

  const NoteRule({
    required this.note,
    this.entryNumber,
    this.days = const {1, 2, 3, 4, 5, 6, 7},
    this.from = 0,
    this.until = kDayMinutes,
  });

  bool matches(DateTime time, int number) {
    final minutes = time.hour * 60 + time.minute;
    final inRange = from <= until
        ? minutes >= from && minutes < until
        : minutes >= from || minutes < until;
    return inRange && days.contains(time.weekday) && (entryNumber == null || entryNumber == number);
  }

  Map<String, Object?> toJson() => {
        'note': note,
        'entry': entryNumber,
        'days': days.toList()..sort(),
        'from': from,
        'until': until,
      };

  /// Throws a [FormatException] for values no rule can have.
  factory NoteRule.fromJson(Map<String, dynamic> json) {
    final rule = NoteRule(
      note: json['note'] as String,
      entryNumber: json['entry'] as int?,
      days: (json['days'] as List).cast<int>().toSet(),
      from: json['from'] as int,
      until: json['until'] as int,
    );
    final number = rule.entryNumber ?? 1;
    if (number < 1 ||
        number > maxEntryNumber ||
        rule.days.any((d) => d < 1 || d > 7) ||
        rule.from < 0 ||
        rule.from >= kDayMinutes ||
        rule.until < 0 ||
        rule.until > kDayMinutes) {
      throw const FormatException('not a note rule');
    }
    return rule;
  }

  static String encode(List<NoteRule> rules) => jsonEncode(rules);

  /// Rules saved with [encode]; unreadable text gives none.
  static List<NoteRule> decode(String text) {
    if (text.isEmpty) return const [];
    try {
      return [
        for (final json in jsonDecode(text) as List) NoteRule.fromJson(json as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// Note to pre-fill for an odometer entry at [now], or null for none.
///
/// The first of [rules] that matches is used. Without one, the day's first
/// entry takes the note from the first ride of the most recent day that has
/// entries — not merely yesterday — so Monday still picks up Friday's across a
/// weekend.
///
/// [startAdded] means the day's first entry is about to be added together with
/// this one, which makes this the second.
String? suggestedOdometerNote({
  required List<OdometerEntry> entries,
  required DateTime now,
  List<NoteRule> rules = const [],
  bool startAdded = false,
}) {
  final dayStart = DateTime(now.year, now.month, now.day);
  final number = entries.where((e) => !e.date.isBefore(dayStart) && !e.date.isAfter(now)).length +
      (startAdded ? 2 : 1);
  for (final rule in rules) {
    if (rule.matches(now, number)) return rule.note;
  }
  return number == 1 ? firstRideNote(entries, before: dayStart) : null;
}

/// Note from the first ride of the most recent day with entries before
/// [before], which must be the start of a day.
String? firstRideNote(List<OdometerEntry> entries, {required DateTime before}) {
  final previous = entries.where((e) => e.date.isBefore(before)).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (previous.isEmpty) return null;

  // Entries are ascending, so the last one marks the most recent day with data
  final mostRecent = previous.last.date;
  final mostRecentStart =
      DateTime(mostRecent.year, mostRecent.month, mostRecent.day);
  final firstRideThatDay =
      previous.firstWhere((e) => !e.date.isBefore(mostRecentStart));
  return _clean(firstRideThatDay.note);
}

String? _clean(String? note) {
  final text = note?.trim() ?? '';
  return text.isEmpty ? null : text;
}
