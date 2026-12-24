import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import '../providers/bike_provider.dart';
import '../providers/entry_settings.dart';
import '../providers/theme_provider.dart';
import '../services/csv_service.dart';
import '../services/notification_service.dart';
import '../services/privacy_service.dart';
import '../services/settings_backup.dart';
import '../utils/app_colors.dart';
import '../widgets/tile_card.dart';
import 'entry_settings_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  bool _fingerprintEnabled = false;
  bool _biometricAvailable = false;
  String? _version;
  bool? _notificationsEnabled;
  bool _notificationsPrefEnabled = true;
  final _auth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
    _loadVersion();
    _loadNotificationStatus();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Catches the user flipping the permission in system settings and
    // coming back to the app.
    if (state == AppLifecycleState.resumed) _loadNotificationStatus();
  }

  Future<void> _loadNotificationStatus() async {
    final granted = await NotificationService().isPermissionGranted();
    final enabled = await NotificationService().loadEnabled();
    if (mounted) {
      setState(() {
        _notificationsEnabled = granted;
        _notificationsPrefEnabled = enabled;
      });
    }
  }

  Future<void> _toggleNotificationsPref(bool value) async {
    await NotificationService().setEnabled(value);
    if (mounted) setState(() => _notificationsPrefEnabled = value);
  }

  Future<void> _fixNotificationPermission() async {
    await NotificationService().requestPermission();
    final granted = await NotificationService().isPermissionGranted();
    if (mounted) setState(() => _notificationsEnabled = granted);
    if (granted || !mounted) return;

    final openSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Notifications are off'),
        content: const Text('Enable notifications in system settings to get service-due reminders.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open Settings')),
        ],
      ),
    );
    if (openSettings == true) await NotificationService().openNotificationSettings();
  }

  Future<void> _loadSettings() async {
    var canAuth = false;
    try {
      canAuth = await _auth.canCheckBiometrics || await _auth.isDeviceSupported();
    } catch (e) {
      debugPrint('Could not check biometrics: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _biometricAvailable = canAuth;
      _fingerprintEnabled = prefs.getBool('fingerprint_enabled') ?? false;
    });
  }

  Future<void> _loadVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _version = info.version);
  }

  Future<void> _toggleFingerprint(bool value) async {
    if (value) {
      // Verify fingerprint before enabling
      try {
        final authenticated = await _auth.authenticate(
          localizedReason: ' ',
          options: const AuthenticationOptions(biometricOnly: false),
          authMessages: [
            const AndroidAuthMessages(
              biometricHint: '',
              biometricNotRecognized: 'Try again',
              biometricRequiredTitle: 'Enable Fingerprint Lock',
              biometricSuccess: 'Done',
              cancelButton: 'Cancel',
              signInTitle: 'Enable Fingerprint Lock',
            ),
          ],
        );
        if (!authenticated) return;
      } catch (e) {
        _showMessage('Set up a fingerprint or screen lock on this phone first', isError: true);
        return;
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('fingerprint_enabled', value);
    await hideRecentAppsPreview(value);
    if (mounted) {
      setState(() => _fingerprintEnabled = value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value ? 'Fingerprint lock enabled' : 'Fingerprint lock disabled'),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF2E7D32),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Saves the backup outside the app's private storage — the system dialog
  /// opens on Downloads — so the file survives an uninstall or reinstall.
  Future<void> _exportData(BuildContext context) async {
    final provider = context.read<BikeProvider>();
    final theme = context.read<ThemeProvider>();
    final entries = context.read<EntrySettings>();
    if (provider.odometerEntries.isEmpty &&
        provider.fuelEntries.isEmpty &&
        provider.maintenanceEntries.isEmpty) {
      _showMessage('There is nothing to export yet', isError: true);
      return;
    }

    try {
      final info = await PackageInfo.fromPlatform();
      final bytes = utf8.encode(provider.buildCsvContent(
        settings: await collectSettings(theme: theme, entries: entries),
        app: {
          'App': info.appName,
          'Version': '${info.version} (${info.buildNumber})',
          'Exported on': DateFormat('dd-MM-yyyy HH:mm:ss').format(DateTime.now()),
        },
      ));
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save RideLog backup',
        fileName: provider.exportFileName(),
        bytes: bytes,
      );
      if (path == null) return; // cancelled

      // On mobile the picker writes the bytes itself; on desktop it only
      // hands back the chosen path.
      if (!Platform.isAndroid && !Platform.isIOS) {
        await File(path).writeAsBytes(bytes);
      }

      await provider.markExported();
      _showMessage('Backup saved (${provider.odometerEntries.length + provider.fuelEntries.length + provider.maintenanceEntries.length} entries)');
    } catch (e) {
      _showMessage('Export failed: $e', isError: true);
    }
  }

  /// Restores entries from a previously exported CSV.
  Future<void> _importData(BuildContext context) async {
    final provider = context.read<BikeProvider>();
    final theme = context.read<ThemeProvider>();
    final entries = context.read<EntrySettings>();

    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Select a RideLog backup',
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return; // cancelled

      final file = picked.files.first;
      final String content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else {
        _showMessage('Could not read that file', isError: true);
        return;
      }

      final data = parseCsv(content);
      if (data.isEmpty) {
        _showMessage(
          data.errors.isEmpty
              ? 'No entries found in that file'
              : 'Could not read any entries (${data.errors.length} bad rows)',
          isError: true,
        );
        return;
      }

      if (!mounted) return;
      final choice = await _askImportMode(data);
      if (choice == null) return; // cancelled
      if (choice.replace && !await _confirmReplace(provider)) return;

      final result = await provider.importData(data, replaceExisting: choice.replace);
      final parts = <String>['${result.added} entries imported'];
      if (result.skipped > 0) parts.add('${result.skipped} already present');
      if (result.errors.isNotEmpty) parts.add('${result.errors.length} rows skipped');
      if (choice.settings) {
        final restored = await restoreSettings(data.settings, theme: theme, entries: entries);
        parts.add('${restored.count} settings restored');
        if (restored.lockWasOn) parts.add('turn Fingerprint Lock on again here if you want it');
        await _loadNotificationStatus();
      }
      _showMessage(parts.join(' • '));
    } catch (e) {
      _showMessage('Import failed: $e', isError: true);
    }
  }

  /// Asks once more before every entry in the app is deleted.
  Future<bool> _confirmReplace(BikeProvider provider) async {
    final count = provider.allEntriesSorted.length;
    if (count == 0) return true;
    if (!mounted) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Replace Everything?'),
        content: Text(
          'This deletes the ${count == 1 ? '1 entry' : '$count entries'} now in the app and puts the backup in their place. '
          'It cannot be undone, so export first if you may need them.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.of(ctx).ink(Colors.red)),
            child: const Text('Delete and replace'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Asks whether to replace everything or merge, and whether to restore the
  /// settings in the file. Null if cancelled.
  Future<({bool replace, bool settings})?> _askImportMode(CsvImportData data) {
    final c = AppColors.of(context);
    var settings = data.settings.isNotEmpty;
    return showDialog<({bool replace, bool settings})>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Import Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Found in this file:', style: TextStyle(fontSize: 13, color: c.textSecondary)),
            const SizedBox(height: 8),
            Text('• ${data.odometer.length} odometer readings'),
            Text('• ${data.fuel.length} fuel entries'),
            Text('• ${data.maintenance.length} maintenance entries'),
            if (data.errors.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${data.errors.length} rows could not be read and will be skipped.',
                style: TextStyle(fontSize: 12, color: AppColors.of(context).ink(Colors.red)),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'Merge keeps your current data and skips anything already present. '
              'Replace deletes everything currently in the app first.',
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
            if (data.settings.isNotEmpty)
              StatefulBuilder(
                builder: (_, setChecked) => CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Also restore app settings', style: TextStyle(fontSize: 14)),
                  value: settings,
                  onChanged: (v) => setChecked(() => settings = v!),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, (replace: true, settings: settings)),
            style: TextButton.styleFrom(foregroundColor: AppColors.of(context).ink(Colors.red)),
            child: const Text('Replace All'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (replace: false, settings: settings)),
            child: const Text('Merge'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final provider = context.watch<BikeProvider>();
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Appearance section
          Text('Appearance', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.system, icon: Icon(Icons.brightness_auto), label: Text('System')),
                  ButtonSegment(value: ThemeMode.light, icon: Icon(Icons.light_mode), label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, icon: Icon(Icons.dark_mode), label: Text('Dark')),
                ],
                selected: {themeProvider.themeMode},
                onSelectionChanged: (selected) => themeProvider.setThemeMode(selected.first),
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Entries section
          Text('Entries', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: ListTile(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const EntrySettingsScreen()),
              ),
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF7B1FA2).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.edit_note, color: c.ink(const Color(0xFF7B1FA2)), size: 24),
              ),
              title: const Text('Entries & Notes', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('Automatic notes, day start and advance entries',
                  style: TextStyle(fontSize: 12, color: c.textTertiary)),
              trailing: Icon(Icons.chevron_right, color: c.textHint),
            ),
          ),

          const SizedBox(height: 24),

          // Notifications section
          Text('Notifications', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: ListTile(
              onTap: _notificationsEnabled == true ? null : _fixNotificationPermission,
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFE65100).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  _notificationsEnabled == true && _notificationsPrefEnabled
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                  color: const Color(0xFFE65100),
                  size: 24,
                ),
              ),
              title: const Text('Service Reminders', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                _notificationsEnabled == null
                    ? 'Checking…'
                    : !_notificationsEnabled!
                        ? 'Notifications off — tap to enable'
                        : _notificationsPrefEnabled
                            ? 'Notifications enabled'
                            : 'Muted in-app',
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
              trailing: _notificationsEnabled == true
                  ? Switch(
                      value: _notificationsPrefEnabled,
                      onChanged: _toggleNotificationsPref,
                      activeColor: AppColors.of(context).accent,
                    )
                  : Icon(Icons.chevron_right, color: c.textHint),
            ),
          ),

          const SizedBox(height: 24),

          // Security section
          Text('Security', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B5E20).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.fingerprint, color: AppColors.of(context).ink(const Color(0xFF1B5E20)), size: 24),
                  ),
                  title: const Text('Fingerprint Lock', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    _biometricAvailable
                        ? 'Require fingerprint to open app'
                        : 'Biometric not available on this device',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                  trailing: Switch(
                    value: _fingerprintEnabled,
                    onChanged: _biometricAvailable ? _toggleFingerprint : null,
                    activeColor: AppColors.of(context).accent,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // Data section
          Text('Data', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: Column(
              children: [
                ListTile(
                  onTap: () => _exportData(context),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF6D00).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.file_download_outlined, color: AppColors.of(context).ink(const Color(0xFFFF6D00)), size: 24),
                  ),
                  title: const Text('Export Data', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    provider.lastBackupAt == null
                        ? 'Save a CSV backup to Downloads'
                        : 'Last backup: ${DateFormat('MMM dd, yyyy').format(provider.lastBackupAt!)}',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                  trailing: Icon(Icons.chevron_right, color: c.textHint),
                ),
                Divider(height: 1, color: c.divider),
                ListTile(
                  onTap: () => _importData(context),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2196F3).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.file_upload_outlined, color: AppColors.of(context).ink(const Color(0xFF2196F3)), size: 24),
                  ),
                  title: const Text('Import Data', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('Restore entries and settings from a CSV backup', style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  trailing: Icon(Icons.chevron_right, color: c.textHint),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // App info
          Text('About', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.textTertiary)),
          const SizedBox(height: 8),
          TileCard(
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2196F3).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.info_outline, color: AppColors.of(context).ink(const Color(0xFF2196F3)), size: 24),
                  ),
                  title: const Text('RideLog', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('Version ${_version ?? '...'}', style: TextStyle(fontSize: 12, color: c.textTertiary)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
