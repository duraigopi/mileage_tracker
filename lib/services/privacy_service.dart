import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('ridelog/privacy');

/// Hides the app's preview on the recent apps screen (Android only), so the
/// fingerprint lock cannot be sidestepped by looking there.
Future<void> hideRecentAppsPreview(bool hide) async {
  try {
    await _channel.invokeMethod<void>('hideRecentAppsPreview', hide);
  } on MissingPluginException {
    // Not available on this platform
  } catch (e) {
    debugPrint('Could not change the recent apps preview: $e');
  }
}
