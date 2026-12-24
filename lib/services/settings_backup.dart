import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/entry_settings.dart';
import '../providers/theme_provider.dart';
import 'notification_service.dart';

const _themeKey = 'theme_mode';
const _notificationsKey = 'notifications_pref_enabled';
const _lockKey = 'fingerprint_enabled';

/// Every setting as text for the backup file, defaults included, so restoring
/// gives the same result on a phone where they had been changed.
Future<Map<String, String>> collectSettings({
  required ThemeProvider theme,
  required EntrySettings entries,
}) async {
  final prefs = await SharedPreferences.getInstance();
  return {
    _themeKey: theme.themeMode.name,
    _notificationsKey: '${await NotificationService().loadEnabled()}',
    _lockKey: '${prefs.getBool(_lockKey) ?? false}',
    ...entries.toBackup(),
  };
}

/// Applies [saved] and returns how many settings were restored. Values this
/// version cannot use are skipped.
///
/// The fingerprint lock is never changed: turning it on could shut the user
/// out of a phone without a screen lock, and a file must not turn it off.
/// [lockWasOn] tells whether to suggest switching it on again.
Future<({int count, bool lockWasOn})> restoreSettings(
  Map<String, String> saved, {
  required ThemeProvider theme,
  required EntrySettings entries,
}) async {
  var count = 0;
  final mode = ThemeMode.values.asNameMap()[saved[_themeKey]];
  if (mode != null) {
    await theme.setThemeMode(mode);
    count++;
  }
  final notifications = bool.tryParse(saved[_notificationsKey] ?? '', caseSensitive: false);
  if (notifications != null) {
    await NotificationService().setEnabled(notifications);
    count++;
  }
  count += await entries.restore(saved);

  final prefs = await SharedPreferences.getInstance();
  final lockIsOn = prefs.getBool(_lockKey) ?? false;
  return (count: count, lockWasOn: saved[_lockKey]?.toLowerCase() == 'true' && !lockIsOn);
}
