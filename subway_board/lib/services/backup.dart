// Automatic backups. Two places:
//  • a file the user picks once (any folder, or Google Drive through Android's
//    picker), overwritten once a day; and
//  • a rolling copy of the last 7 days in the app's own folder on the phone
//    (Android/data/…/files/backups), which needs no setup, plus the last 3
//    copies saved just before a restore. Settings → Backup lists them, since
//    the system file picker can't open that folder; uninstalling deletes them.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/error_log.dart';
import '../core/errors.dart';
import 'platform.dart';

abstract final class BackupFile {
  static const _ch = MethodChannel('subwayboard/backup');
  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Asks where to keep the backup. Returns (uri, display name), or null if cancelled.
  static Future<(String, String)?> pick(String suggestedName) async {
    if (!supported) return null;
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('pick', {'name': suggestedName});
    if (m == null) return null;
    return (m['uri']! as String, (m['name'] as String?) ?? 'backup');
  }

  /// Overwrites the picked file. Throws a readable message on failure.
  static Future<void> write(String uri, String text) async {
    try {
      await _ch.invokeMethod('write', {'uri': uri, 'text': text});
    } on PlatformException catch (e) {
      // Android's reason ("permission denied") is the message the user sees.
      throw UserFacingError(e.message ?? 'could not write the backup');
    }
  }

  /// Whether the app can still write to [uri] (the file or its permission may be gone).
  static Future<bool> usable(String uri) async {
    if (!supported || uri.isEmpty) return false;
    try {
      return await _ch.invokeMethod<bool>('check', {'uri': uri}) ?? false;
    } on PlatformException catch (_) {
      return false; // can't check it, so treat it as gone: Settings asks to pick the file again
    }
  }

  static Future<Directory> _localDir() async {
    final base = (supported ? await AppPlatform.externalDir() : null) ?? await AppPlatform.docsDir();
    return Directory('${base.path}/backups');
  }

  /// The copies kept on the phone, newest first: the daily snapshots and the
  /// copies saved just before a restore. Android's file picker can't reach this
  /// folder, so the app lists them itself.
  static Future<List<LocalBackup>> listLocal() async {
    try {
      final dir = await _localDir();
      final out = <LocalBackup>[];
      for (final (d, before) in [(dir, false), (Directory('${dir.path}/before-restore'), true)]) {
        if (!d.existsSync()) continue;
        for (final f in d.listSync().whereType<File>()) {
          if (f.path.endsWith('.json')) {
            out.add(LocalBackup(f, f.lastModifiedSync().millisecondsSinceEpoch, beforeRestore: before));
          }
        }
      }
      return out..sort((a, b) => b.at.compareTo(a.at));
    } on FileSystemException catch (e, st) {
      errorLog.record('list phone copies', e, st);
      return const [];
    }
  }

  /// Keeps a copy of the data as it is just before a restore replaces it (newest [keep]).
  static Future<void> writeBeforeRestore(String text, {int keep = 3}) async {
    try {
      final dir = Directory('${(await _localDir()).path}/before-restore');
      await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9T]'), '').substring(0, 15);
      await File('${dir.path}/subway-board-before-restore-$stamp.json').writeAsString(text, flush: true);
      final old = dir.listSync().whereType<File>().where((x) => x.path.endsWith('.json')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final x in old.skip(keep)) {
        await x.delete();
      }
    } on FileSystemException catch (e, st) {
      errorLog.record('copy before restore', e, st);
    }
  }

  /// Writes today's copy to the app's folder and keeps the newest [keep].
  static Future<String?> writeLocal(String text, String day, {int keep = 7}) async {
    try {
      final dir = await _localDir();
      await dir.create(recursive: true);
      final f = File('${dir.path}/subway-board-$day.json');
      await f.writeAsString(text, flush: true);
      final old = dir.listSync().whereType<File>().where((x) => x.path.endsWith('.json')).toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final x in old.skip(keep)) {
        await x.delete();
      }
      return dir.path;
    } on Exception catch (e, st) {
      errorLog.record('phone copy', e, st);
      return null;
    }
  }
}

/// A copy of the data kept on the phone.
class LocalBackup {
  final File file;
  final int at; // when it was written
  final bool beforeRestore;
  const LocalBackup(this.file, this.at, {this.beforeRestore = false});
}
