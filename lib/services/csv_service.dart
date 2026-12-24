import 'package:intl/intl.dart';
import '../models/odometer_entry.dart';
import '../models/fuel_entry.dart';
import '../models/maintenance_entry.dart';
import '../utils/entry_date.dart';
import '../utils/odometer_input.dart';

/// Section markers. These double as the anchors the importer looks for, so an
/// exported file round-trips back into the app.
const String kOdometerSection = '=== ODOMETER READINGS ===';
const String kFuelSection = '=== FUEL ENTRIES ===';
const String kMaintenanceSection = '=== MAINTENANCE ===';
const String kSummarySection = '=== SUMMARY ===';
const String kSettingsSection = '=== SETTINGS ===';
const String kAppSection = '=== APP ===';

final DateFormat _dateFormat = DateFormat('dd-MM-yyyy');
final DateFormat _timeFormat = DateFormat('HH:mm:ss');
final DateFormat _createdFormat = DateFormat('dd-MM-yyyy HH:mm:ss');

// Backups are day-month-year. A spreadsheet may change the separators, drop
// leading zeros or shorten the year, but keeps that order.
final RegExp _dayFirstDate = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})$');
final RegExp _isoDate = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');
// Files exported before entries carried seconds have HH:mm only
final RegExp _time = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s*([AaPp])[Mm])?$');

/// More than any amount, rate or quantity the forms accept.
const double _maxAmount = 9999999.99;

/// Everything parsed out of a backup file, plus any rows that could not be read.
class CsvImportData {
  final List<OdometerEntry> odometer;
  final List<FuelEntry> fuel;
  final List<MaintenanceEntry> maintenance;
  final List<String> errors;

  /// App settings by name; empty in files exported before these were saved.
  final Map<String, String> settings;

  const CsvImportData({
    this.odometer = const [],
    this.fuel = const [],
    this.maintenance = const [],
    this.errors = const [],
    this.settings = const {},
  });

  int get total => odometer.length + fuel.length + maintenance.length;
  bool get isEmpty => total == 0;
}

/// Quotes a field if it contains a comma or quote. Newlines are folded to
/// spaces so every record stays on one line and can be parsed line by line.
String _escape(Object? value) {
  var s = value?.toString() ?? '';
  s = s.replaceAll(RegExp(r'[\r\n]+'), ' ');
  if (s.contains(',') || s.contains('"')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// Splits one CSV line, honouring quoted fields and doubled-quote escapes.
List<String> splitCsvLine(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      fields.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  fields.add(buffer.toString());
  return fields;
}

/// Builds the backup file. Readable in a spreadsheet, and complete enough to
/// restore from — every entry carries its own date and time. [app] details are
/// for the reader only; [settings] are restored on import.
String buildCsv({
  required List<OdometerEntry> odometer,
  required List<FuelEntry> fuel,
  required List<MaintenanceEntry> maintenance,
  Map<String, String> summary = const {},
  Map<String, String> settings = const {},
  Map<String, String> app = const {},
}) {
  final buffer = StringBuffer();

  buffer.writeln(kOdometerSection);
  buffer.writeln('Date,Time,Reading (km),Note,Created');
  final odoSorted = List<OdometerEntry>.from(odometer)
    ..sort((a, b) => a.date.compareTo(b.date));
  for (final e in odoSorted) {
    buffer.writeln([
      _dateFormat.format(e.date),
      _timeFormat.format(e.date),
      e.reading,
      _escape(e.note),
      _createdFormat.format(e.createdAt),
    ].join(','));
  }

  buffer.writeln();
  buffer.writeln(kFuelSection);
  buffer.writeln('Date,Time,Odometer (km),Liters,Rate,Amount,Note,Created,Full tank');
  final fuelSorted = List<FuelEntry>.from(fuel)
    ..sort((a, b) => a.date.compareTo(b.date));
  for (final e in fuelSorted) {
    buffer.writeln([
      _dateFormat.format(e.date),
      _timeFormat.format(e.date),
      e.odometerReading,
      e.liters,
      e.pricePerLiter,
      e.totalCost,
      _escape(e.note),
      _createdFormat.format(e.createdAt),
      e.fullTank ? 'Yes' : 'No',
    ].join(','));
  }

  buffer.writeln();
  buffer.writeln(kMaintenanceSection);
  buffer.writeln('Date,Time,Category,Cost,Odometer (km),Note,Reminder (days),Reminder (km),Created');
  final maintSorted = List<MaintenanceEntry>.from(maintenance)
    ..sort((a, b) => a.date.compareTo(b.date));
  for (final e in maintSorted) {
    buffer.writeln([
      _dateFormat.format(e.date),
      _timeFormat.format(e.date),
      _escape(e.category),
      e.cost,
      e.odometerReading ?? '',
      _escape(e.note),
      e.reminderDays ?? '',
      e.reminderKm ?? '',
      _createdFormat.format(e.createdAt),
    ].join(','));
  }

  void writePairs(String section, Map<String, String> pairs) {
    if (pairs.isEmpty) return;
    buffer.writeln();
    buffer.writeln(section);
    pairs.forEach((key, value) {
      buffer.writeln('${_escape(key)},${_escape(value)}');
    });
  }

  writePairs(kSettingsSection, settings);
  writePairs(kSummarySection, summary);
  writePairs(kAppSection, app);

  return buffer.toString();
}

/// Parses a file produced by [buildCsv]. Rows that cannot be read land in
/// [CsvImportData.errors] instead of aborting the whole import.
CsvImportData parseCsv(String content) {
  final odometer = <OdometerEntry>[];
  final fuel = <FuelEntry>[];
  final maintenance = <MaintenanceEntry>[];
  final errors = <String>[];
  final settings = <String, String>{};

  final lines = content.split(RegExp(r'\r?\n'));
  String? section;
  var hasTimeColumn = true;
  var expectingHeader = false;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    // Spreadsheets pad short rows, blank ones included, with commas
    if (line.replaceAll(',', '').isEmpty) continue;

    if (line.startsWith('===')) {
      section = splitCsvLine(line).first.trim();
      expectingHeader = true;
      continue;
    }
    if (section == kSettingsSection) {
      final fields = splitCsvLine(line);
      settings[fields[0].trim()] = _at(fields, 1) ?? '';
      continue;
    }
    if (section == null || section == kSummarySection || section == kAppSection) continue;

    // The column-header row tells us whether this file carries a Time column
    if (expectingHeader) {
      expectingHeader = false;
      if (line.toLowerCase().startsWith('date,')) {
        hasTimeColumn = line.toLowerCase().contains(',time,');
        continue;
      }
    }

    final fields = splitCsvLine(line);
    final lineNo = i + 1;
    try {
      final date = _parseDateTime(fields, hasTimeColumn);
      if (date.year < 2000 || date.year > kLastReturnDate.year) {
        throw FormatException('impossible date "${fields[0]}"');
      }
      // Skip past the date (and time, when present) to the value columns
      final v = fields.sublist(hasTimeColumn ? 2 : 1);

      if (section == kOdometerSection) {
        final reading = _requireDouble(_at(v, 0), 'reading', max: kMaxOdometer);
        if (reading == 0) throw const FormatException('impossible reading "0"');
        odometer.add(OdometerEntry(
          date: date,
          reading: reading,
          note: _nullIfBlank(_at(v, 1)),
          // Absent from older files, as are the ones below
          createdAt: _optionalDateTime(_at(v, 2)),
        ));
      } else if (section == kFuelSection) {
        fuel.add(FuelEntry(
          date: date,
          odometerReading: _requireDouble(_at(v, 0), 'odometer', max: kMaxOdometer),
          liters: _requireDouble(_at(v, 1), 'liters'),
          pricePerLiter: _requireDouble(_at(v, 2), 'rate'),
          totalCost: _requireDouble(_at(v, 3), 'amount'),
          note: _nullIfBlank(_at(v, 4)),
          createdAt: _optionalDateTime(_at(v, 5)),
          fullTank: _at(v, 6)?.trim().toLowerCase() == 'yes',
        ));
      } else if (section == kMaintenanceSection) {
        final category = (_at(v, 0) ?? '').trim();
        maintenance.add(MaintenanceEntry(
          date: date,
          category: category.isEmpty ? MaintenanceCategory.other : category,
          cost: _requireDouble(_at(v, 1), 'cost'),
          odometerReading: _optionalDouble(_at(v, 2), 'odometer', max: kMaxOdometer),
          note: _nullIfBlank(_at(v, 3)),
          // Absent from files exported before reminders were backed up
          reminderDays: _optionalDouble(_at(v, 4), 'reminder')?.round(),
          reminderKm: _optionalDouble(_at(v, 5), 'reminder'),
          createdAt: _optionalDateTime(_at(v, 6)),
        ));
      }
    } catch (e) {
      errors.add('Line $lineNo: ${e is FormatException ? e.message : e}');
    }
  }

  return CsvImportData(
    odometer: odometer,
    fuel: fuel,
    maintenance: maintenance,
    errors: errors,
    settings: settings,
  );
}

String? _at(List<String> fields, int index) =>
    index < fields.length ? fields[index] : null;

DateTime _parseDateTime(List<String> fields, bool hasTimeColumn) {
  if (fields.isEmpty || fields[0].trim().isEmpty) {
    throw const FormatException('missing date');
  }
  final date = fields[0].trim();
  final time = hasTimeColumn && fields.length > 1 ? fields[1].trim() : '';

  final dayFirst = _dayFirstDate.firstMatch(date);
  final iso = _isoDate.firstMatch(date);
  final int year, month, day;
  if (dayFirst != null) {
    final y = int.parse(dayFirst[3]!);
    (year, month, day) = (y < 100 ? 2000 + y : y, int.parse(dayFirst[2]!), int.parse(dayFirst[1]!));
  } else if (iso != null) {
    (year, month, day) = (int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
  } else {
    // Tolerate a full ISO-8601 timestamp written by another tool
    final timestamp = DateTime.tryParse(date);
    if (timestamp != null) return timestamp;
    throw FormatException('unreadable date "$date"');
  }

  var hour = 0, minute = 0, second = 0;
  if (time.isNotEmpty) {
    final m = _time.firstMatch(time);
    if (m == null) throw FormatException('unreadable time "$time"');
    hour = int.parse(m[1]!);
    minute = int.parse(m[2]!);
    second = int.parse(m[3] ?? '0');
    if (m[4] != null) hour = hour % 12 + (m[4]!.toLowerCase() == 'p' ? 12 : 0);
  }

  // DateTime rolls 31 February over into March, so check nothing moved
  final result = DateTime(year, month, day, hour, minute, second);
  if (result.month != month || result.day != day || hour > 23 || minute > 59 || second > 59) {
    throw FormatException('impossible date "$date $time"');
  }
  return result;
}

/// Reads "date time", or null if it is missing or unreadable.
DateTime? _optionalDateTime(String? raw) {
  final parts = (raw ?? '').trim().split(' ');
  if (parts.first.isEmpty) return null;
  try {
    return _parseDateTime([parts.first, parts.skip(1).join(' ')], true);
  } on FormatException {
    return null;
  }
}

double _requireDouble(String? raw, String field, {double max = _maxAmount}) =>
    _optionalDouble(raw, field, max: max) ?? (throw FormatException('invalid $field "${raw ?? ''}"'));

/// Null if blank or not a number. A number no entry can have is refused, as it
/// would throw off every total.
double? _optionalDouble(String? raw, String field, {double max = _maxAmount}) {
  final value = double.tryParse((raw ?? '').trim());
  if (value != null && !(value >= 0 && value <= max)) {
    throw FormatException('impossible $field "$raw"');
  }
  return value;
}

String? _nullIfBlank(String? raw) {
  final text = (raw ?? '').trim();
  return text.isEmpty ? null : text;
}
