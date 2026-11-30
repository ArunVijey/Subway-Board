// App lock preference, lifecycle lock state, and device authentication.
part of 'store.dart';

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

class _LockState {
  bool locked = false;
  bool authenticating = false;
  int? pausedAtMs;
  int Function() clock = nowMs;
}

final _lockStates = Expando<_LockState>('appLock');

extension AppLockPrefs on AppState {
  _LockState get _lock => _lockStates[this] ??= _LockState();

  /// Whether App lock is enabled on this device.
  bool get appLock => s.settings.extra['appLock'] == true;

  /// Whether the app UI is currently covered by the lock screen.
  bool get locked => _lock.locked;

  /// Whether a device authentication prompt is currently in flight.
  bool get authenticating => _lock.authenticating;

  @visibleForTesting
  void setLockClock(int Function() clock) => _lock.clock = clock;

  void _setLocked(bool value, {bool notify = true}) {
    final st = _lock;
    if (st.locked == value) return;
    st.locked = value;
    unawaited(AppPlatform.setSecure(value));
    if (notify) _notify();
  }

  /// Applies cold-start lock if App lock is enabled.
  void applyColdStartLock() {
    if (shouldLockOnLaunch(enabled: appLock)) {
      _setLocked(true);
    }
  }

  void _onLockLoad() {
    if (shouldLockOnLaunch(enabled: appLock)) {
      _setLocked(true, notify: false);
    }
  }

  void _onLockPaused() {
    final st = _lock;
    if (!st.authenticating) {
      st.pausedAtMs = st.clock();
    }
  }

  void _onLockResumed() {
    final st = _lock;
    final pausedAt = st.pausedAtMs;
    st.pausedAtMs = null;
    if (shouldLockOnResume(
      enabled: appLock,
      alreadyLocked: st.locked,
      pausedAtMs: pausedAt,
      nowMs: st.clock(),
      authenticating: st.authenticating,
    )) {
      _setLocked(true);
    }
  }

  Future<bool> _authenticateLock({
    required String title,
    required String reason,
  }) async {
    final st = _lock;
    if (st.authenticating) return false;
    st.authenticating = true;
    _notify();
    try {
      return await AppPlatform.authenticate(title: title, reason: reason);
    } finally {
      st.authenticating = false;
      _notify();
    }
  }

  /// Enables or disables App lock. Enabling verifies a secure screen lock exists
  /// and authenticates first; returns whether the requested state took effect.
  Future<bool> setAppLock(bool on) async {
    if (!on) {
      s.settings.extra.remove('appLock');
      _lock.pausedAtMs = null;
      _setLocked(false, notify: false);
      save();
      _notify();
      return true;
    }
    if (!await AppPlatform.canLock()) {
      showToast('Set a screen lock in phone settings first');
      return false;
    }
    final ok = await _authenticateLock(
      title: 'Turn on App lock',
      reason: 'Confirm your screen lock to lock Subway Board',
    );
    if (!ok) return false;
    s.settings.extra['appLock'] = true;
    _lock.pausedAtMs = null;
    _setLocked(false, notify: false);
    save();
    _notify();
    return true;
  }

  /// Prompts the user to unlock the app when locked.
  Future<bool> unlock() async {
    final st = _lock;
    if (!st.locked) return true;
    final can = await AppPlatform.checkCanLock();
    if (can == false) {
      // Screen lock was removed in phone settings; unlock so the user isn't stuck.
      s.settings.extra.remove('appLock');
      st.pausedAtMs = null;
      _setLocked(false, notify: false);
      save();
      _notify();
      showToast('Screen lock was removed in phone settings');
      return true;
    }
    final ok = await _authenticateLock(
      title: 'Unlock Subway Board',
      reason: 'Confirm your screen lock to continue',
    );
    if (!ok) return false;
    st.pausedAtMs = null;
    _setLocked(false);
    return true;
  }
}
