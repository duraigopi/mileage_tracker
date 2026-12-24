import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/maintenance_entry.dart';

/// Posts each due service reminder once, remembering across app restarts
/// which entry a category was last notified for.
class ServiceReminderTracker {
  static const _prefsKey = 'notified_service_reminders';

  Future<void> _pending = Future.value();

  /// Shows a notification for every category in [due] (category → id of the
  /// overdue entry) that has not had one for that entry yet.
  ///
  /// [show] returns whether the notification was actually posted; if not (say,
  /// reminders are muted) it is tried again on the next sync. Calls run one at
  /// a time so overlapping data reloads cannot post the same reminder twice.
  Future<void> sync(
    Map<String, int> due,
    Future<bool> Function(String category) show,
  ) =>
      _pending = _pending.then((_) => _sync(due, show)).catchError((Object e) {
        debugPrint('Service reminder sync failed: $e');
      });

  Future<void> _sync(
    Map<String, int> due,
    Future<bool> Function(String category) show,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_prefsKey);
    final notified = stored == null
        ? <String, int>{}
        : Map<String, int>.from(jsonDecode(stored) as Map);

    // Forget categories no longer due, so they notify when next overdue
    notified.removeWhere((category, _) => !due.containsKey(category));
    for (final MapEntry(key: category, value: entryId) in due.entries) {
      if (notified[category] == entryId) continue;
      try {
        if (await show(category)) notified[category] = entryId;
      } catch (e) {
        debugPrint('Could not show reminder for $category: $e');
      }
    }

    final updated = jsonEncode(notified);
    if (updated != stored) await prefs.setString(_prefsKey, updated);
  }
}

/// Stable notification id per category, so reminders for different categories
/// don't replace each other. Imported files may carry unknown categories.
int serviceNotificationId(String category) {
  final index = MaintenanceCategory.all.indexOf(category);
  if (index >= 0) return 1001 + index;
  return 2000 + category.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0xFFFFFF);
}
