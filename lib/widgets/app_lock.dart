import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/privacy_service.dart';

/// Covers the whole app until the user unlocks it, when the lock is enabled.
///
/// Sits above [MaterialApp] and draws over its navigator, so screens, sheets
/// and dialogs that were open when the user left are covered too.
class AppLock extends StatefulWidget {
  /// Builds the app; pass the given builder on as [MaterialApp.builder].
  final Widget Function(BuildContext context, TransitionBuilder cover) builder;

  const AppLock({super.key, required this.builder});

  @override
  State<AppLock> createState() => _AppLockState();
}

class _AppLockState extends State<AppLock> with WidgetsBindingObserver {
  final _auth = LocalAuthentication();

  /// False until the setting has been read, so entries never flash up first.
  bool _ready = false;
  bool _locked = false;
  bool _authenticating = false;

  /// Why unlocking is not possible, when it is not just a cancelled prompt.
  String? _problem;

  /// Set when the app goes to the background. The unlock prompt itself also
  /// causes a resume when it closes; prompting on that one would bring a
  /// cancelled prompt straight back.
  bool _wasInBackground = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lockIfEnabled().then((_) {
      if (!mounted) return;
      hideRecentAppsPreview(_locked);
      setState(() => _ready = true);
      if (_locked) _authenticate();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_authenticating) {
      _wasInBackground = true;
      _lockIfEnabled();
    } else if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      if (_locked) _authenticate();
    }
  }

  /// While covered, back leaves the app instead of reaching the screens below.
  @override
  Future<bool> didPopRoute() async {
    if (_ready && !_locked) return false;
    await SystemNavigator.pop();
    return true;
  }

  Future<void> _lockIfEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || !(prefs.getBool('fingerprint_enabled') ?? false)) return;
    setState(() => _locked = true);
  }

  Future<void> _authenticate() async {
    if (_authenticating) return;
    _authenticating = true;
    if (_problem != null) setState(() => _problem = null);
    try {
      final authenticated = await _auth.authenticate(
        localizedReason: ' ',
        options: const AuthenticationOptions(biometricOnly: false),
        authMessages: [
          const AndroidAuthMessages(
            biometricHint: '',
            biometricNotRecognized: 'Try again',
            biometricRequiredTitle: 'Unlock',
            biometricSuccess: 'Done',
            cancelButton: 'Cancel',
            deviceCredentialsRequiredTitle: 'Unlock',
            deviceCredentialsSetupDescription: '',
            goToSettingsButton: 'Settings',
            goToSettingsDescription: '',
            signInTitle: 'Unlock',
          ),
        ],
      );
      if (authenticated && mounted) setState(() => _locked = false);
    } catch (e) {
      final problem = await _describe(e);
      if (mounted) setState(() => _problem = problem);
    } finally {
      _authenticating = false;
    }
  }

  Future<String?> _describe(Object error) async {
    final code = error is PlatformException ? error.code : null;
    if (code == auth_error.lockedOut || code == auth_error.permanentlyLockedOut) {
      return 'Too many attempts. Wait a moment, or unlock your phone with its PIN, then try again.';
    }
    try {
      if (!await _auth.isDeviceSupported()) {
        return 'This phone has no screen lock, so RideLog cannot check that it is you. '
            "Set a PIN, pattern or fingerprint in the phone's settings, then come back.";
      }
    } catch (e) {
      debugPrint('Could not check the screen lock: $e');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _cover);

  Widget _cover(BuildContext context, Widget? child) {
    final covered = !_ready || _locked;
    return Stack(
      children: [
        ExcludeFocus(
          excluding: covered,
          child: ExcludeSemantics(
            excluding: covered,
            child: child ?? const SizedBox(),
          ),
        ),
        if (covered)
          Positioned.fill(
            child: _locked ? _buildLockScreen() : const Scaffold(),
          ),
      ],
    );
  }

  Widget _buildLockScreen() {
    return Scaffold(
      backgroundColor: const Color(0xFF1B5E20),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset('assets/icon.png', width: 80, height: 80),
                  ),
                  const SizedBox(height: 16),
                  const Text('RideLog', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
                ],
              ),
            ),
          ),
          if (_problem case final problem?)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
              child: Text(
                problem,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 60),
            child: IconButton(
              onPressed: _authenticate,
              icon: const Icon(Icons.fingerprint, size: 56, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
