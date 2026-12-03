// App lock: whether the app is covered by the lock screen, and the device
// authentication that lifts it. Its own notifier, so locking and unlocking
// rebuild the lock gate and not every screen. Whether App lock is on is a
// setting, saved with the data; AppState reads and writes it for this object.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/util.dart';
import '../services/platform.dart';

/// Background duration (ms) after which returning to the app requires unlock.
const kAppLockTimeoutMs = 60 * 1000;

/// Returns whether cold-starting the app should present the lock screen.
bool shouldLockOnLaunch({required bool enabled}) => enabled;

/// Returns whether returning to the foreground should lock the app.
///
/// Requires authentication when [enabled] is true and either the app was
/// already locked or it spent strictly more than [kAppLockTimeoutMs] in the
/// background (unless an authentication prompt is currently in flight).
bool shouldLockOnResume({
  required bool enabled,
  required bool alreadyLocked,
  required int? pausedAtMs,
  required int nowMs,
  bool authenticating = false,
}) {
  if (!enabled) return false;
  if (alreadyLocked) return true;
  if (authenticating) return false;
  if (pausedAtMs == null) return false;
  return nowMs - pausedAtMs > kAppLockTimeoutMs;
}

class AppLock extends ChangeNotifier {
  /// `isOn` reads the App lock setting; `setOn` writes it, saves and tells
  /// the app's listeners; `toast` shows a message.
  AppLock({required this._isOn, required this._setOn, required this._toast});

  final bool Function() _isOn;
  final void Function(bool on) _setOn;
  final void Function(String) _toast;

  bool _locked = false;
  bool _secure = false;
  bool _authenticating = false;
  int? _pausedAtMs;

  /// The time source for the background timeout (tests replace it).
  @visibleForTesting
  int Function() clock = nowMs;

  /// Whether App lock is enabled on this device.
  bool get enabled => _isOn();

  /// Whether the app UI is currently covered by the lock screen.
  bool get locked => _locked;

  /// Whether a device authentication prompt is currently in flight.
  bool get authenticating => _authenticating;

  /// Whether the window is kept out of screenshots and the recents thumbnail
  /// (FLAG_SECURE): all the time App lock is on, not only while the lock
  /// screen shows, so the grace minute after leaving doesn't show the money.
  bool get secure => _secure;

  /// Sets FLAG_SECURE to match the setting (or the lock screen showing).
  void syncSecure() {
    final want = enabled || _locked;
    if (want == _secure) return;
    _secure = want;
    unawaited(AppPlatform.setSecure(want));
  }

  void _setLocked(bool value) {
    if (_locked == value) return;
    _locked = value;
    syncSecure();
    notifyListeners();
  }

  /// Locks a cold start when App lock is enabled.
  void applyColdStart() {
    if (shouldLockOnLaunch(enabled: enabled)) _setLocked(true);
    syncSecure();
  }

  /// The app went to the background: start the timeout (not while the
  /// system's own authentication prompt has it in the background).
  void paused() {
    if (!_authenticating) _pausedAtMs = clock();
  }

  /// The app came back: lock it if it was away too long (or still locked).
  void resumed() {
    final pausedAt = _pausedAtMs;
    _pausedAtMs = null;
    if (shouldLockOnResume(
      enabled: enabled,
      alreadyLocked: _locked,
      pausedAtMs: pausedAt,
      nowMs: clock(),
      authenticating: _authenticating,
    )) {
      _setLocked(true);
    }
  }

  Future<bool> _authenticate({required String title, required String reason}) async {
    if (_authenticating) return false;
    _authenticating = true;
    notifyListeners();
    try {
      return await AppPlatform.authenticate(title: title, reason: reason);
    } finally {
      _authenticating = false;
      notifyListeners();
    }
  }

  /// Turns App lock on (after checking the phone has a screen lock and
  /// confirming it) or off. Returns whether the requested state took effect.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      if (!await AppPlatform.canLock()) {
        _toast('Set a screen lock in phone settings first');
        return false;
      }
      final ok = await _authenticate(
        title: 'Turn on App lock',
        reason: 'Confirm your screen lock to lock Subway Board',
      );
      if (!ok) return false;
    }
    _pausedAtMs = null;
    _setLocked(false);
    _setOn(on);
    syncSecure();
    return true;
  }

  /// Asks for the screen lock to unlock the app. Returns whether it is unlocked.
  Future<bool> unlock() async {
    if (!_locked) return true;
    final can = await AppPlatform.checkCanLock();
    if (can == false) {
      // Screen lock was removed in phone settings; unlock so the user isn't stuck.
      _pausedAtMs = null;
      _setLocked(false);
      _setOn(false);
      syncSecure();
      _toast('Screen lock was removed in phone settings');
      return true;
    }
    final ok = await _authenticate(title: 'Unlock Subway Board', reason: 'Confirm your screen lock to continue');
    if (!ok) return false;
    _pausedAtMs = null;
    _setLocked(false);
    return true;
  }
}
