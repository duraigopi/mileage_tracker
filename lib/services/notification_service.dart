import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'service_reminder_tracker.dart';

/// Thin wrapper around `flutter_local_notifications` for the one notification
/// this app sends: a service-due reminder, shown reactively when the app is
/// opened (or its data reloaded) while a reminder is overdue — there is no
/// background-scheduled alarm, so it only fires while the app is running.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const _channelId = 'service_reminders';
  static const _channelName = 'Service Reminders';
  static const _statusTimeout = Duration(seconds: 3);
  static const _enabledPrefKey = 'notifications_pref_enabled';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  /// App-level mute, independent of the OS permission — lets the user turn
  /// reminders off without revoking notification access entirely.
  bool _enabled = true;
  bool get isEnabled => _enabled;

  /// Reads the saved mute setting, for showing it in Settings.
  Future<bool> loadEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return _enabled = prefs.getBool(_enabledPrefKey) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledPrefKey, value);
  }

  Future<void> initialize() async {
    if (_initialized) return;
    // The status-bar icon must be a plain alpha-mask drawable, not the
    // full-color launcher icon (which Android can't render there).
    // Permission is deliberately not requested here — see [requestPermission],
    // which is only called after the user has seen a rationale dialog.
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ic_stat_notify'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await loadEnabled();
    await _plugin.initialize(settings: settings);
    _initialized = true;
  }

  /// Requests the OS notification permission. Call only after showing the
  /// user a rationale for why the app wants it.
  Future<void> requestPermission() async {
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      debugPrint('requestPermission failed: $e');
    }
  }

  /// Whether the app is currently allowed to post notifications.
  ///
  /// Does not wait for [initialize], which can fail on its own, and gives up
  /// after a few seconds: a status row must never be left waiting. False on
  /// any error.
  Future<bool> isPermissionGranted() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) return await android.areNotificationsEnabled().timeout(_statusTimeout) ?? false;

      final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) return (await ios.checkPermissions().timeout(_statusTimeout))?.isEnabled ?? false;
    } catch (e) {
      debugPrint('isPermissionGranted failed: $e');
    }
    return false;
  }

  /// Opens the OS notification settings screen for this app, for when the
  /// permission was denied and a fresh request wouldn't prompt again.
  Future<void> openNotificationSettings() async {
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.openAppNotificationSettings();
  }

  /// Returns whether the notification was posted — false when reminders are
  /// muted or the OS permission is missing.
  Future<bool> showServiceDueNotification(String category) async {
    if (!_initialized) await initialize();
    if (!_enabled || !await isPermissionGranted()) return false;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Reminders for overdue vehicle maintenance',
        importance: Importance.high,
        priority: Priority.high,
        color: Color(0xFF1B5E20),
        largeIcon: DrawableResourceAndroidBitmap('ic_notification_large'),
      ),
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.show(
      id: serviceNotificationId(category),
      title: 'Service due',
      body: '$category is due — time for a check-up.',
      notificationDetails: details,
    );
    return true;
  }
}
