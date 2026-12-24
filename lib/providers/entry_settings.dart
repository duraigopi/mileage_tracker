import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/entry_date.dart';
import '../utils/note_suggestion.dart';

/// When the previous day's last reading is added as today's first entry.
enum DayStartMode { off, onAdd, onOpen }

/// How odometer entries are filled in and created automatically. Persisted
/// across launches; edited on the Entries & notes settings screen.
class EntrySettings extends ChangeNotifier {
  static const _prefix = 'entry_';

  final Map<String, Object> _values = {};

  /// Completes once the saved settings have been read.
  late final Future<void> ready = _load();

  EntrySettings() {
    ready;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.startsWith(_prefix))) {
      _values[key.substring(_prefix.length)] = prefs.get(key)!;
    }
    notifyListeners();
  }

  T _get<T>(String key, T fallback) {
    final value = _values[key];
    return value is T ? value : fallback;
  }

  Future<void> _set(String key, Object value) async {
    _values[key] = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await switch (value) {
      final bool v => prefs.setBool('$_prefix$key', v),
      final int v => prefs.setInt('$_prefix$key', v),
      _ => prefs.setString('$_prefix$key', value as String),
    };
  }

  // --- Notes ---

  /// Notes to fill in automatically; the first that matches is used.
  List<NoteRule> get noteRules => NoteRule.decode(_get('note_rules', ''));
  set noteRules(List<NoteRule> v) => _set('note_rules', NoteRule.encode(v));

  // --- Advance entries ---

  /// Weekdays (1 = Monday) skipped when looking for the next riding day.
  /// Starts as the weekend, or none if the earlier Monday switch was off.
  Set<int> get daysOff =>
      _get('days_off', _get('monday_from_friday', true) ? '67' : '')
          .split('')
          .map(int.tryParse)
          .nonNulls
          .toSet();
  set daysOff(Set<int> v) => _set('days_off', (v.toList()..sort()).join());

  bool get advanceTimeEnabled => _get('advance_time_on', true);
  set advanceTimeEnabled(bool v) => _set('advance_time_on', v);

  int get advanceTimeBefore => _get('advance_time_before', 8 * 60);
  set advanceTimeBefore(int v) => _set('advance_time_before', v);

  /// Whether the "also add the next entry" choice starts switched on.
  bool get autoAdvance => _get('auto_advance', false);
  set autoAdvance(bool v) => _set('auto_advance', v);

  /// From when that choice is offered, in minutes after midnight.
  int get advanceOfferFrom => _get('advance_offer_from', 17 * 60);
  set advanceOfferFrom(int v) => _set('advance_offer_from', v);

  /// Whether Home offers "Going away".
  bool get offerBreak => _get('offer_break', true);
  set offerBreak(bool v) => _set('offer_break', v);

  /// Time for an advance entry made at [time].
  TimeOfDay advanceTime(TimeOfDay time) =>
      advanceTimeEnabled ? advanceEntryTime(time, before: advanceTimeBefore) : time;

  // --- Start of the day ---

  DayStartMode get dayStart =>
      DayStartMode.values.asNameMap()[_get('day_start', '')] ?? DayStartMode.onAdd;
  set dayStart(DayStartMode v) => _set('day_start', v.name);

  /// Minutes before the new entry that the day's start is timed at.
  int get dayStartLead => _get('day_start_lead', 30);
  set dayStartLead(int v) => _set('day_start_lead', v);

  /// Whether the start gets [dayStartTime] instead.
  bool get dayStartFixed => _get('day_start_fixed', false);
  set dayStartFixed(bool v) => _set('day_start_fixed', v);

  int get dayStartTime => _get('day_start_time', 6 * 60);
  set dayStartTime(int v) => _set('day_start_time', v);

  /// Time for the start added along with an entry at [date]. A fixed time
  /// that is not before the entry gives way to the minutes before it.
  DateTime dayStartFor(DateTime date) {
    final midnight = DateUtils.dateOnly(date);
    final fixed = DateTime(date.year, date.month, date.day, dayStartTime ~/ 60, dayStartTime % 60);
    if (dayStartFixed && fixed.isBefore(date)) return fixed;
    final earlier = date.subtract(Duration(minutes: dayStartLead));
    return earlier.isBefore(midnight) ? midnight : earlier;
  }

  /// Day the start entry was last added on opening, so deleting it sticks.
  String get dayStartAddedOn => _get('day_start_added_on', '');
  set dayStartAddedOn(String v) => _set('day_start_added_on', v);

  // --- Calendar ---

  bool get nextMonthEarly => _get('next_month_early', true);
  set nextMonthEarly(bool v) => _set('next_month_early', v);

  int get nextMonthDay => _get('next_month_day', 30);
  set nextMonthDay(int v) => _set('next_month_day', v);

  /// Day of the month from which the next one can be opened, or null if off.
  int? get nextMonthFrom => nextMonthEarly ? nextMonthDay : null;

  DateTime get latestDate => latestEntryDate(daysOff: daysOff);

  bool canViewPeriod(DateTime start, {DateTime? lastEntry}) => canViewPeriodStarting(
        start,
        lastEntry: lastEntry,
        daysOff: daysOff,
        nextMonthFrom: nextMonthFrom,
      );

  // --- Backup ---

  /// Choices offered for [dayStartLead].
  static const dayStartLeads = [5, 10, 15, 20, 30, 45, 60, 90, 120];

  /// Every setting with the value now in use, whether or not it was changed.
  Map<String, Object> get _current => {
        'note_rules': NoteRule.encode(noteRules),
        'days_off': (daysOff.toList()..sort()).join(),
        'advance_time_on': advanceTimeEnabled,
        'advance_time_before': advanceTimeBefore,
        'auto_advance': autoAdvance,
        'advance_offer_from': advanceOfferFrom,
        'offer_break': offerBreak,
        'day_start': dayStart.name,
        'day_start_lead': dayStartLead,
        'day_start_fixed': dayStartFixed,
        'day_start_time': dayStartTime,
        'next_month_early': nextMonthEarly,
        'next_month_day': nextMonthDay,
      };

  Map<String, String> toBackup() =>
      {for (final e in _current.entries) '$_prefix${e.key}': '${e.value}'};

  /// Applies settings from [toBackup] and returns how many were usable.
  Future<int> restore(Map<String, String> saved) async {
    var count = 0;
    for (final MapEntry(:key, value: current) in _current.entries) {
      final text = saved['$_prefix$key']?.trim();
      if (text == null) continue;
      final value = switch (current) {
        bool() => bool.tryParse(text, caseSensitive: false),
        int() => int.tryParse(text),
        _ => text,
      };
      if (value == null || !_isUsable(key, value)) continue;
      await _set(key, value);
      count++;
    }
    return count;
  }

  static bool _isUsable(String key, Object value) => switch (key) {
        'day_start' => DayStartMode.values.asNameMap().containsKey(value),
        'day_start_lead' => dayStartLeads.contains(value),
        'next_month_day' => value is int && value >= 1 && value <= 31,
        'days_off' => RegExp(r'^[1-7]*$').hasMatch(value as String),
        'note_rules' => value == '[]' || NoteRule.decode(value as String).isNotEmpty,
        _ => value is! int || value >= 0 && value < kDayMinutes,
      };
}
