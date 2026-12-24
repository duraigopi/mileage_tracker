import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/models/fuel_entry.dart';
import 'package:mileage_app/models/maintenance_entry.dart';
import 'package:mileage_app/models/odometer_entry.dart';
import 'package:sqflite/sqflite.dart';

/// Stands in for the native SQLite plugin: serves seeded rows and records the
/// statements the app sends.
class FakeDatabase {
  final _tables = <String, List<Map<String, dynamic>>>{};
  final statements = <String>[];
  final insertedValues = <List<Object?>>[];
  final updatedValues = <List<Object?>>[];
  bool failQueries = false;
  bool failWrites = false;

  /// Version of the database found on the phone.
  int userVersion = 5;

  void install() {
    TestWidgetsFlutterBinding.ensureInitialized();
    databaseFactory = databaseFactorySqflitePlugin;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.tekartik.sqflite'), _handle);
  }

  void seed({
    List<OdometerEntry> odometer = const [],
    List<FuelEntry> fuel = const [],
    List<MaintenanceEntry> maintenance = const [],
  }) {
    statements.clear();
    insertedValues.clear();
    updatedValues.clear();
    failQueries = false;
    failWrites = false;
    _tables['odometer_entries'] = _rows(odometer.map((e) => e.toMap()));
    _tables['fuel_entries'] = _rows(fuel.map((e) => e.toMap()));
    _tables['maintenance_entries'] = _rows(maintenance.map((e) => e.toMap()));
  }

  List<Map<String, dynamic>> _rows(Iterable<Map<String, dynamic>> maps) {
    var id = 1;
    return [for (final m in maps) {'id': id++, ...m}]
      ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
  }

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    if (call.method == 'getDatabasesPath') return '/tmp';
    if (call.method == 'openDatabase') return {'id': 1};
    if (call.method == 'batch') {
      if (failWrites) {
        throw PlatformException(code: 'sqlite_error', message: 'database or disk is full');
      }
      for (final op in args['operations'] as List) {
        _record(op as Map);
      }
      return null;
    }
    final sql = args['sql'] as String?;
    if (sql == null) return null;
    if (call.method == 'query') {
      if (sql.contains('user_version')) {
        return {'columns': ['user_version'], 'rows': [[userVersion]]};
      }
      if (failQueries) throw PlatformException(code: 'sqlite_error', message: 'disk I/O error');
      for (final MapEntry(key: table, value: rows) in _tables.entries) {
        if (!sql.contains(table) || rows.isEmpty) continue;
        final columns = rows.first.keys.toList();
        return {
          'columns': columns,
          'rows': [for (final r in rows) [for (final c in columns) r[c]]],
        };
      }
      return {'columns': <String>[], 'rows': <List<Object?>>[]};
    }
    if (failWrites) {
      throw PlatformException(code: 'sqlite_error', message: 'database or disk is full');
    }
    _record(args);
    return call.method == 'insert' ? 999 : null;
  }

  void _record(Map op) {
    final sql = op['sql'] as String;
    statements.add(sql);
    if (sql.startsWith('UPDATE')) updatedValues.add(List.of(op['arguments'] as List? ?? const []));
    if (sql.startsWith('INSERT')) insertedValues.add(List.of(op['arguments'] as List? ?? const []));
  }
}

/// Loads the real app font from the Flutter SDK. Tests otherwise draw every
/// letter as a wide square, which makes text overflow where it would not.
Future<void> loadRoboto() async {
  // <sdk>/bin/cache/artifacts/engine/<platform>/flutter_tester
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  final fonts = Directory('${artifacts.path}/material_fonts').listSync().whereType<File>();
  final loader = FontLoader('Roboto');
  for (final font in fonts) {
    final name = font.uri.pathSegments.last.toLowerCase();
    if (!name.startsWith('roboto-') || !name.endsWith('.ttf')) continue;
    loader.addFont(Future.value(ByteData.view(font.readAsBytesSync().buffer)));
  }
  await loader.load();
}
