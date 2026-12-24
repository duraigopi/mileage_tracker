import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/odometer_entry.dart';
import '../models/fuel_entry.dart';
import '../models/maintenance_entry.dart';
import '../services/csv_service.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../services/service_reminder_tracker.dart';
import '../utils/entry_date.dart';
import '../utils/note_suggestion.dart';
import '../utils/ride_distance.dart';
import '../utils/ride_streak.dart';
import 'entry_settings.dart';

/// A maintenance category whose latest entry is overdue for the reminder set
/// on that entry.
class DueServiceReminder {
  final String category;
  final int? entryId;
  final int daysSince;
  final double? kmSince;

  const DueServiceReminder({
    required this.category,
    required this.entryId,
    required this.daysSince,
    this.kmSince,
  });
}

/// Outcome of a CSV import, for the confirmation snackbar.
class ImportResult {
  final int added;
  final int skipped;
  final List<String> errors;

  const ImportResult({
    required this.added,
    this.skipped = 0,
    this.errors = const [],
  });
}

class BikeProvider extends ChangeNotifier {
  final DatabaseService _db = DatabaseService();

  static const _lastBackupPrefsKey = 'last_backup_at';

  List<OdometerEntry> _odometerEntries = [];
  List<FuelEntry> _fuelEntries = [];
  List<MaintenanceEntry> _maintenanceEntries = [];
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _backupReminderDismissed = false;
  DateTime? _lastBackupAt;

  final _reminderTracker = ServiceReminderTracker();

  BikeProvider() {
    _loadLastBackupAt();
  }

  Future<void> _loadLastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_lastBackupPrefsKey);
    _lastBackupAt = iso != null ? DateTime.tryParse(iso) : null;
    notifyListeners();
  }

  DateTime? get lastBackupAt => _lastBackupAt;

  /// Categories whose most recent entry is overdue for its own reminder
  /// (set on that entry via the Add Maintenance form), one per category.
  List<DueServiceReminder> get dueReminders {
    final byCategory = <String, List<MaintenanceEntry>>{};
    for (final e in _maintenanceEntries) {
      byCategory.putIfAbsent(e.category, () => []).add(e);
    }

    final result = <DueServiceReminder>[];
    for (final entries in byCategory.values) {
      entries.sort((a, b) => b.date.compareTo(a.date));
      final latest = entries.first;
      if (latest.reminderDays == null && latest.reminderKm == null) continue;

      // Whole days, so it is due from the start of the day
      final daysSince = calendarDaysBetween(latest.date, DateTime.now());
      final baseline = latest.odometerReading ?? odometerAsOf(latest.date);
      // As of now, so an advance entry's estimate can't trigger a reminder
      final current = odometerAsOf(DateTime.now());
      final kmSince = baseline > 0 && current >= baseline ? current - baseline : null;

      final daysDue = latest.reminderDays != null && daysSince >= latest.reminderDays!;
      final kmDue = latest.reminderKm != null && kmSince != null && kmSince >= latest.reminderKm!;
      if (!daysDue && !kmDue) continue;

      result.add(DueServiceReminder(
        category: latest.category,
        entryId: latest.id,
        daysSince: daysSince,
        kmSince: kmSince,
      ));
    }
    return result;
  }

  /// Shows a notification for each service that has become due. Called when the
  /// app is opened or returned to, and shown only once per service: it fires
  /// again when a new entry for that category becomes due.
  Future<void> notifyServicesDue() async {
    // Without the entries, everything would look done and be notified again
    if (_loadFailed) return;
    await _reminderTracker.sync(
      {
        for (final d in dueReminders)
          if (d.entryId != null) d.category: d.entryId!,
      },
      NotificationService().showServiceDueNotification,
    );
  }

  List<OdometerEntry> get odometerEntries => _odometerEntries;
  List<FuelEntry> get fuelEntries => _fuelEntries;
  List<MaintenanceEntry> get maintenanceEntries => _maintenanceEntries;
  bool get isLoading => _isLoading;

  /// The last load failed, so the lists here may be empty or out of date.
  bool get loadFailed => _loadFailed;

  List<String> get odometerNoteSuggestions {
    final notes = _odometerEntries
        .where((e) => e.note != null && e.note!.isNotEmpty)
        .map((e) => e.note!)
        .toList();
    // Deduplicate, most recent first
    final seen = <String>{};
    return notes.where((n) => seen.add(n)).toList();
  }

  List<String> get fuelNoteSuggestions {
    final notes = _fuelEntries
        .where((e) => e.note != null && e.note!.isNotEmpty)
        .map((e) => e.note!)
        .toList();
    final seen = <String>{};
    return notes.where((n) => seen.add(n)).toList();
  }

  List<String> get maintenanceNoteSuggestions {
    final notes = _maintenanceEntries
        .where((e) => e.note != null && e.note!.isNotEmpty)
        .map((e) => e.note!)
        .toList();
    final seen = <String>{};
    return notes.where((n) => seen.add(n)).toList();
  }

  double get totalMaintenanceCost {
    return _maintenanceEntries.fold<double>(0, (s, e) => s + e.cost);
  }

  Map<String, double> get maintenanceCostByCategory {
    final map = <String, double>{};
    for (final entry in _maintenanceEntries) {
      map[entry.category] = (map[entry.category] ?? 0) + entry.cost;
    }
    return map;
  }

  /// Returns the last used petrol rate, or Chennai's default rate
  double get lastPetrolRate {
    if (_fuelEntries.isNotEmpty) {
      return _fuelEntries.first.pricePerLiter;
    }
    return 100.80; // Chennai petrol rate default
  }

  // --- Computed Properties ---

  double get currentOdometer {
    if (_odometerEntries.isEmpty) return 0;
    return _odometerEntries
        .map((e) => e.reading)
        .reduce((a, b) => a > b ? a : b);
  }

  /// Highest reading recorded at or before [dateTime].
  ///
  /// Used as the baseline when adding an entry, so an advance (future-dated)
  /// entry does not become the reference point for an earlier day's entry.
  double odometerAsOf(DateTime dateTime) =>
      highestReadingAsOf(_odometerEntries, dateTime);

  double get firstOdometer {
    if (_odometerEntries.isEmpty) return 0;
    return _odometerEntries
        .map((e) => e.reading)
        .reduce((a, b) => a < b ? a : b);
  }

  double get totalDistance => currentOdometer - firstOdometer;

  double get todayDistance =>
      distanceInPeriod(_odometerEntries, todayStart(), tomorrowStart());

  double get weekDistance {
    final now = DateTime.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final weekStartDate = DateTime(weekStart.year, weekStart.month, weekStart.day);
    return _getDistanceForPeriod(weekStartDate, now);
  }

  double get monthDistance {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    return _getDistanceForPeriod(monthStart, now);
  }

  /// Exclusive upper bound for a range ending on [end] — midnight after that
  /// day, so entries dated later (advance entries) stay out of the range.
  DateTime _endBound(DateTime end) =>
      DateTime(end.year, end.month, end.day).add(const Duration(days: 1));

  double _getDistanceForPeriod(DateTime start, DateTime end) =>
      distanceInPeriod(_odometerEntries, start, _endBound(end));

  // --- Fuel Efficiency (total km / total liters for period) ---

  /// Mileage for current month: total km / total liters
  double? get currentMonthMileage {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    return getMileageForRange(monthStart, now);
  }

  /// Mileage for a date range: total km / total liters
  double? getMileageForRange(DateTime start, DateTime end) {
    final distance = getDistanceForRange(start, end);
    final liters = getLitersForRange(start, end);
    if (liters <= 0 || distance <= 0) return null;
    return distance / liters;
  }

  /// Overall mileage: total km / total liters (all time)
  double? get averageMileage {
    if (totalLiters <= 0 || totalDistance <= 0) return null;
    return totalDistance / totalLiters;
  }

  double get totalFuelSpent {
    return _fuelEntries.fold<double>(0, (s, e) => s + e.totalCost);
  }

  double get totalLiters {
    return _fuelEntries.fold<double>(0, (s, e) => s + e.liters);
  }

  double? get costPerKm {
    if (totalDistance <= 0) return null;
    return totalFuelSpent / totalDistance;
  }

  // --- Period-based analytics ---

  double getDistanceForRange(DateTime start, DateTime end) {
    return _getDistanceForPeriod(start, end);
  }

  double getFuelSpentForRange(DateTime start, DateTime end) {
    return _fuelEntries
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(_endBound(end)))
        .fold<double>(0, (s, e) => s + e.totalCost);
  }

  double getLitersForRange(DateTime start, DateTime end) {
    return _fuelEntries
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(_endBound(end)))
        .fold<double>(0, (s, e) => s + e.liters);
  }

  double getMaintenanceSpentForRange(DateTime start, DateTime end) {
    return _maintenanceEntries
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(_endBound(end)))
        .fold<double>(0, (s, e) => s + e.cost);
  }

  int getFuelCountForRange(DateTime start, DateTime end) {
    return _fuelEntries
        .where((e) => !e.date.isBefore(start) && e.date.isBefore(_endBound(end)))
        .length;
  }

  Map<DateTime, double> getDailyDistancesForRange(DateTime start, DateTime end) {
    final result = <DateTime, double>{};
    var current = DateTime(start.year, start.month, start.day);
    final endDate = DateTime(end.year, end.month, end.day);

    while (!current.isAfter(endDate)) {
      final nextDate = current.add(const Duration(days: 1));
      result[current] = distanceInPeriod(_odometerEntries, current, nextDate);
      current = nextDate;
    }
    return result;
  }

  // --- Daily distances for chart ---

  Map<DateTime, double> getDailyDistances({int days = 7}) {
    final today = todayStart();
    return getDailyDistancesForRange(
        today.subtract(Duration(days: days - 1)), today);
  }

  // --- Advanced Analytics ---

  /// Best riding day (max distance) in a range
  MapEntry<DateTime, double>? getBestDay(DateTime start, DateTime end) {
    final daily = getDailyDistancesForRange(start, end);
    final nonZero = daily.entries.where((e) => e.value > 0).toList();
    if (nonZero.isEmpty) return null;
    return nonZero.reduce((a, b) => a.value > b.value ? a : b);
  }

  /// Total riding days in a range
  int getRidingDaysForRange(DateTime start, DateTime end) {
    final daily = getDailyDistancesForRange(start, end);
    return daily.values.where((v) => v > 0).length;
  }

  /// Current ride streak (consecutive days with rides ending today)
  int get currentStreak => currentRideStreak(_odometerEntries, DateTime.now());

  /// Longest ever ride streak, up to today
  int get longestStreak {
    if (_odometerEntries.isEmpty) return 0;

    final sorted = List<OdometerEntry>.from(_odometerEntries)
      ..sort((a, b) => a.date.compareTo(b.date));
    final firstDate = DateTime(sorted.first.date.year, sorted.first.date.month, sorted.first.date.day);
    final lastDate = todayStart();

    int longest = 0;
    int current = 0;
    var date = firstDate;

    while (!date.isAfter(lastDate)) {
      final nextDate = date.add(const Duration(days: 1));
      final hasEntry = _odometerEntries.any(
        (e) => !e.date.isBefore(date) && e.date.isBefore(nextDate),
      );
      if (hasEntry) {
        current++;
        if (current > longest) longest = current;
      } else {
        current = 0;
      }
      date = nextDate;
    }
    return longest;
  }

  /// Ride frequency by day of week (0=Mon, 6=Sun) → count
  Map<int, int> get rideFrequencyByWeekday {
    final freq = <int, int>{};
    final daily = getDailyDistances(days: 90);
    for (final entry in daily.entries) {
      if (entry.value > 0) {
        final weekday = entry.key.weekday; // 1=Mon, 7=Sun
        freq[weekday] = (freq[weekday] ?? 0) + 1;
      }
    }
    return freq;
  }

  /// Average fuel price over time
  double? get avgFuelPrice {
    if (_fuelEntries.isEmpty) return null;
    final sum = _fuelEntries.fold<double>(0, (s, e) => s + e.pricePerLiter);
    return sum / _fuelEntries.length;
  }

  /// Total expenses (fuel + maintenance)
  double get totalExpenses => totalFuelSpent + totalMaintenanceCost;

  // --- Combined entries for history ---

  List<dynamic> get allEntriesSorted {
    final all = <dynamic>[..._odometerEntries, ..._fuelEntries, ..._maintenanceEntries];
    all.sort((a, b) {
      final dateA = a is OdometerEntry ? a.date : a is FuelEntry ? a.date : (a as MaintenanceEntry).date;
      final dateB = b is OdometerEntry ? b.date : b is FuelEntry ? b.date : (b as MaintenanceEntry).date;
      return dateB.compareTo(dateA);
    });
    return all;
  }

  // --- CRUD Operations ---

  Future<void> loadData() async {
    final isInitialLoad = _odometerEntries.isEmpty && _fuelEntries.isEmpty && _maintenanceEntries.isEmpty;
    if (isInitialLoad) {
      _isLoading = true;
      _loadFailed = false;
      notifyListeners();
    }

    try {
      final odometer = await _db.getOdometerEntries();
      final fuel = await _db.getFuelEntries();
      final maintenance = await _db.getMaintenanceEntries();
      _odometerEntries = odometer;
      _fuelEntries = fuel;
      _maintenanceEntries = maintenance;
      _loadFailed = false;
    } catch (e) {
      debugPrint('Error loading data: $e');
      _loadFailed = true;
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> addOdometerEntry(OdometerEntry entry) async {
    await _db.insertOdometerEntry(entry);
    await loadData();
  }

  /// Adds several readings, and optionally changes others, in a single step.
  Future<void> saveOdometerEntries(
    List<OdometerEntry> add, {
    List<OdometerEntry> update = const [],
  }) async {
    await _db.saveOdometerEntries(add, update: update);
    await loadData();
  }

  /// Date of the latest entry of any kind, advance ones included.
  DateTime? get lastEntryDate => [
        ..._odometerEntries.map((e) => e.date),
        ..._fuelEntries.map((e) => e.date),
        ..._maintenanceEntries.map((e) => e.date),
      ].fold(null, (last, d) => last == null || d.isAfter(last) ? d : last);

  /// The entry for the day the user is back from being away, if one is
  /// planned: only "Going away" adds readings after [latest], the last date
  /// that can normally be chosen.
  OdometerEntry? plannedReturn(DateTime latest) {
    final planned = _odometerEntries.where((e) => DateUtils.dateOnly(e.date).isAfter(latest));
    return planned.isEmpty ? null : planned.reduce((a, b) => a.date.isBefore(b.date) ? a : b);
  }

  bool hasOdometerEntryOn(DateTime day) =>
      _odometerEntries.any((e) => DateUtils.isSameDay(e.date, day));

  /// Adds the previous day's last reading as today's first entry when the app
  /// opens, if that is how it is set up. Done at most once a day, so deleting
  /// the entry does not bring it back. Returns the reading, or null.
  Future<double?> addDayStartOnOpen(EntrySettings settings) async {
    await settings.ready;
    final now = DateTime.now();
    final today = DateFormat('yyyy-MM-dd').format(now);
    if (settings.dayStart != DayStartMode.onOpen ||
        settings.dayStartAddedOn == today ||
        _loadFailed ||
        hasOdometerEntryOn(now)) {
      return null;
    }
    final reading = odometerAsOf(now);
    if (reading <= 0) return null;

    settings.dayStartAddedOn = today;
    try {
      await addOdometerEntry(OdometerEntry(
        date: now,
        reading: reading,
        note: suggestedOdometerNote(
          entries: _odometerEntries,
          now: now,
          rules: settings.noteRules,
        ),
      ));
    } catch (e) {
      debugPrint('Could not add the start of the day: $e');
      settings.dayStartAddedOn = '';
      return null;
    }
    return reading;
  }

  Future<void> addFuelEntry(FuelEntry entry) async {
    await _db.insertFuelEntry(entry);
    await loadData();
  }

  Future<void> updateOdometerEntry(OdometerEntry entry) async {
    await _db.updateOdometerEntry(entry);
    await loadData();
  }

  Future<void> updateFuelEntry(FuelEntry entry) async {
    await _db.updateFuelEntry(entry);
    await loadData();
  }

  Future<void> deleteOdometerEntry(int id) async {
    await _db.deleteOdometerEntry(id);
    await loadData();
  }

  Future<void> deleteFuelEntry(int id) async {
    await _db.deleteFuelEntry(id);
    await loadData();
  }

  Future<void> addMaintenanceEntry(MaintenanceEntry entry) async {
    await _db.insertMaintenanceEntry(entry);
    await loadData();
  }

  Future<void> updateMaintenanceEntry(MaintenanceEntry entry) async {
    await _db.updateMaintenanceEntry(entry);
    await loadData();
  }

  Future<void> deleteMaintenanceEntry(int id) async {
    await _db.deleteMaintenanceEntry(id);
    await loadData();
  }

  // --- Maintenance Reminders ---

  /// Check if an odometer reading already exists for the same day
  bool isDuplicateReadingForDate(double reading, DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return _odometerEntries.any((e) =>
        e.reading == reading &&
        !e.date.isBefore(dayStart) &&
        e.date.isBefore(dayEnd));
  }

  // --- Monthly spending for chart ---

  Map<String, double> getMonthlySpending({int months = 6}) {
    final result = <String, double>{};
    final now = DateTime.now();
    for (int i = months - 1; i >= 0; i--) {
      final month = DateTime(now.year, now.month - i, 1);
      final end = DateTime(month.year, month.month + 1, 0);
      final fuel = getFuelSpentForRange(month, end);
      final maint = getMaintenanceSpentForRange(month, end);
      result[DateFormat('MMM').format(month)] = fuel + maint;
    }
    return result;
  }

  // --- Backup Reminder ---

  /// Hides the reminder until the app is next started.
  void dismissBackupReminder() {
    _backupReminderDismissed = true;
    notifyListeners();
  }

  bool get shouldRemindBackup {
    if (_backupReminderDismissed) return false;
    final totalEntries = _odometerEntries.length + _fuelEntries.length + _maintenanceEntries.length;
    if (totalEntries <= 50) return false;
    if (_lastBackupAt == null) return true;
    return DateTime.now().difference(_lastBackupAt!).inDays >= 30;
  }

  // --- CSV Export / Import ---

  /// Builds the backup file contents. Writing is left to the caller so the
  /// export can be saved wherever the user chooses.
  String buildCsvContent({
    Map<String, String> settings = const {},
    Map<String, String> app = const {},
  }) {
    return buildCsv(
      settings: settings,
      app: app,
      odometer: _odometerEntries,
      fuel: _fuelEntries,
      maintenance: _maintenanceEntries,
      summary: {
        'Total Distance': '${totalDistance.toStringAsFixed(1)} km',
        'Total Fuel Spent': '₹${totalFuelSpent.toStringAsFixed(2)}',
        'Total Fuel': '${totalLiters.toStringAsFixed(2)} L',
        'Overall Mileage': '${averageMileage?.toStringAsFixed(1) ?? 'N/A'} km/l',
        'Total Maintenance': '₹${totalMaintenanceCost.toStringAsFixed(2)}',
        'Total Expenses': '₹${totalExpenses.toStringAsFixed(2)}',
      },
    );
  }

  /// Suggested file name for an export.
  String exportFileName() =>
      'ridelog_backup_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.csv';

  Future<void> markExported() async {
    _lastBackupAt = DateTime.now();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastBackupPrefsKey, _lastBackupAt!.toIso8601String());
  }

  /// Restores [data] into the database.
  ///
  /// With [replaceExisting] every current entry is wiped first; otherwise the
  /// import is merged and entries already present are skipped, so importing the
  /// same file twice does not duplicate anything.
  Future<ImportResult> importData(
    CsvImportData data, {
    required bool replaceExisting,
  }) async {
    if (replaceExisting) {
      await _db.replaceAll(
        odometer: data.odometer,
        fuel: data.fuel,
        maintenance: data.maintenance,
      );
      await loadData();
      return ImportResult(added: data.total, errors: data.errors);
    }

    final existingOdo = _odometerEntries.map(_odometerKey).toSet();
    final existingFuel = _fuelEntries.map(_fuelKey).toSet();
    final existingMaint = _maintenanceEntries.map(_maintenanceKey).toSet();

    final odometer = data.odometer.where((e) => existingOdo.add(_odometerKey(e))).toList();
    final fuel = data.fuel.where((e) => existingFuel.add(_fuelKey(e))).toList();
    final maintenance = data.maintenance.where((e) => existingMaint.add(_maintenanceKey(e))).toList();

    await _db.insertAll(odometer: odometer, fuel: fuel, maintenance: maintenance);
    await loadData();

    final added = odometer.length + fuel.length + maintenance.length;
    return ImportResult(
      added: added,
      skipped: data.total - added,
      errors: data.errors,
    );
  }

  /// Entries are considered the same when they land on the same minute with the
  /// same values — the CSV carries no ids to match on.
  ///
  /// Deliberately coarser than the stored timestamp, which keeps seconds: a
  /// backup taken before seconds were recorded still de-duplicates against
  /// entries that have them.
  String _minuteKey(DateTime d) =>
      '${d.year}-${d.month}-${d.day}-${d.hour}-${d.minute}';

  String _odometerKey(OdometerEntry e) => '${_minuteKey(e.date)}|${e.reading}';

  String _fuelKey(FuelEntry e) =>
      '${_minuteKey(e.date)}|${e.totalCost}|${e.odometerReading}';

  String _maintenanceKey(MaintenanceEntry e) =>
      '${_minuteKey(e.date)}|${e.category}|${e.cost}';
}
