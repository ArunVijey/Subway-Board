// Folders and the in-app chime, from the app's own Android code (AppChannels.kt).
// Replaces the path_provider and audioplayers plugins.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class AppPlatform {
  static const _ch = MethodChannel('subwayboard/app');
  static bool get _android => !kIsWeb && Platform.isAndroid;

  static String? _docs;

  /// The app's private data folder (where path_provider kept it: app_flutter).
  static Future<Directory> docsDir() async {
    if (_docs == null) {
      if (_android) {
        _docs = await _ch.invokeMethod<String>('docsDir');
      } else {
        // Tests and desktop runs: a folder of their own.
        _docs = '${Directory.systemTemp.path}/subwayboard';
      }
    }
    return Directory(_docs!).create(recursive: true);
  }

  /// The app's folder under Android/data (visible over USB), or null.
  static Future<Directory?> externalDir() async {
    if (!_android) return null;
    try {
      final p = await _ch.invokeMethod<String>('externalDir');
      return p == null ? null : Directory(p);
    } catch (_) {
      return null;
    }
  }

  static Future<void> chime({required bool boarding}) async {
    if (!_android) return;
    try {
      await _ch.invokeMethod('chime', boarding);
    } catch (e) {
      debugPrint('chime failed: $e');
    }
  }

  /// Returns whether the device has a secure screen lock, or null when no
  /// platform channel handler is attached (e.g. unmocked unit tests).
  static Future<bool?> checkCanLock() async {
    try {
      return await _ch.invokeMethod<bool>('canLock') ?? false;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return false;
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
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setSecure(bool secure) async {
    try {
      await _ch.invokeMethod('setSecure', secure);
    } on MissingPluginException {
      // Unmocked tests and non-Android hosts have no Android window flag.
    } catch (_) {}
  }
}
