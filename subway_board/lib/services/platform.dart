// Folders and the in-app chime, from the app's own Android code (AppChannels.kt).
// Replaces the path_provider and audioplayers plugins.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/error_log.dart';

abstract final class AppPlatform {
  static const _ch = MethodChannel('subwayboard/app');
  static bool get _android => !kIsWeb && Platform.isAndroid;

  static String? _docs;

  static bool _launchKnown = false;
  static Map<String, String?>? _launch;

  /// Reads the app's start arguments (see MainActivity): the data folder
  /// (`docs=<path>`) and the widget tap that opened the app (`launch=<json>`,
  /// empty for none). Both spare a channel call during launch.
  static void useStartArgs(List<String> args) {
    for (final a in args) {
      if (a.startsWith('docs=')) _docs = a.substring(5);
      if (a.startsWith('launch=')) {
        final json = a.substring(7);
        _launchKnown = true;
        _launch = json.isEmpty
            ? null
            : (jsonDecode(json) as Map<String, Object?>).map((k, v) => MapEntry(k, v as String?));
      }
    }
  }

  /// The widget tap from the start arguments, once: a future of it (null for
  /// none), or null itself when the arguments didn't say and the app must ask.
  static Future<Map<String, String?>?>? takeStartLaunch() {
    if (!_launchKnown) return null;
    _launchKnown = false;
    return Future.value(_launch);
  }

  /// The app's private data folder (where path_provider kept it: app_flutter).
  static Future<Directory> docsDir() async {
    if (_docs == null) {
      if (_android) {
        _docs = await _ch.invokeMethod<String>('docsDir');
      } else {
        // Tests and desktop runs: a folder of their own, one per process so
        // test files running side by side don't share a data file.
        _docs = '${Directory.systemTemp.path}/subwayboard-$pid';
      }
    }
    // Made in one go: it exists after the first run, and this is on the launch path.
    final dir = Directory(_docs!);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// Where a downloaded update waits to be installed (the app's cache).
  static Future<Directory> updatesDir() async {
    final cache = _android ? await _ch.invokeMethod<String>('cacheDir') : Directory.systemTemp.path;
    return Directory('$cache/updates');
  }

  /// Hands a downloaded update to Android's installer, which asks the user to
  /// confirm. The file is checked against [sha256] first when given.
  /// Returns "started", "permission" (installs from this app aren't allowed
  /// yet: the setting was opened), "checksum" (wrong file: deleted) or
  /// "failed".
  static Future<String> installApk(String path, String? sha256) async {
    if (!_android) return 'failed';
    try {
      return await _ch.invokeMethod<String>('installApk', {'path': path, 'sha256': sha256}) ?? 'failed';
    } on PlatformException catch (e, st) {
      errorLog.record('install update', e, st);
      return 'failed';
    }
  }

  /// The app's folder under Android/data (visible over USB), or null.
  static Future<Directory?> externalDir() async {
    if (!_android) return null;
    try {
      final p = await _ch.invokeMethod<String>('externalDir');
      return p == null ? null : Directory(p);
    } on Exception catch (e, st) {
      errorLog.record('app folder', e, st);
      return null;
    }
  }

  static Future<void> chime({required bool boarding}) async {
    if (!_android) return;
    try {
      await _ch.invokeMethod('chime', boarding);
    } on Exception catch (e, st) {
      errorLog.record('chime', e, st);
    }
  }

  /// Returns whether the device has a secure screen lock, or null when that
  /// can't be told (no channel handler in unit tests, or the call failed).
  /// Only a definite false means the screen lock is gone.
  static Future<bool?> checkCanLock() async {
    try {
      return await _ch.invokeMethod<bool>('canLock');
    } on Exception catch (_) {
      return null; // can't tell: see above
    }
  }

  static Future<bool> canLock() async => await checkCanLock() ?? false;

  static Future<bool> authenticate({
    String title = 'Unlock Subway Board',
    String reason = 'Confirm your screen lock to continue',
  }) async {
    try {
      return await _ch.invokeMethod<bool>('authenticate', {'title': title, 'reason': reason}) ?? false;
    } on MissingPluginException {
      return false; // unmocked tests and non-Android hosts
    } on PlatformException catch (e, st) {
      errorLog.record('authenticate', e, st);
      return false;
    }
  }

  static Future<void> setSecure(bool secure) async {
    try {
      await _ch.invokeMethod('setSecure', secure);
    } on MissingPluginException {
      // Unmocked tests and non-Android hosts have no Android window flag.
    } on PlatformException catch (e, st) {
      // App lock's screenshot block didn't change: worth knowing.
      errorLog.record('set secure window', e, st);
    }
  }

  /// Android's record of the app's recent crashes and freezes (API 30+), each
  /// `{at, kind, what}`; empty where there's none to read.
  static Future<List<Map<String, Object?>>> exits() async {
    if (!_android) return const [];
    try {
      final l = await _ch.invokeListMethod<Map<Object?, Object?>>('exits') ?? const [];
      return [for (final m in l) m.map((k, v) => MapEntry('$k', v))];
    } on Exception catch (e, st) {
      errorLog.record('read exit reasons', e, st);
      return const [];
    }
  }
}
