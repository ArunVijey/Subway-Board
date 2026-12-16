import 'dart:async';
import 'dart:io';
import 'dart:math';

int _tmpSeq = 0;
final _tmpRand = Random();

/// Writes [body] to [target] through a temporary file of this save's own, then
/// renames it into place. A save that stalls with its write in flight can only
/// ever land in its own file, and once [givenUp] it doesn't rename. The check
/// and the rename are synchronous, so the timeout can't fire between them and
/// a rename can't still be in flight when a newer save runs. True once renamed.
Future<bool> writeSaveFile(
  File target,
  String body,
  bool Function() givenUp, {
  Future<void> Function(File tmp, String body)? write,
}) async {
  if (givenUp()) return false;
  final tmp = File('${target.path}.$pid-${_tmpSeq++}-${_tmpRand.nextInt(1 << 32)}.tmp');
  var renamed = false;
  try {
    await (write ?? (f, text) => f.writeAsString(text, flush: true))(tmp, body);
    if (givenUp()) return false;
    tmp.renameSync(target.path);
    return renamed = true;
  } finally {
    if (!renamed) {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } on FileSystemException catch (_) {
        // Left for sweepSaveTmp at a later launch.
      }
    }
  }
}

/// Deletes temporary save files of [target] that a killed app left behind
/// (the old shared name too). Only ones untouched for [minAge]: a newer one
/// may belong to a save running now in another copy of the app.
Future<void> sweepSaveTmp(File target, {Duration minAge = const Duration(minutes: 10)}) async {
  final name = target.uri.pathSegments.last;
  final ours = RegExp('^${RegExp.escape(name)}(\\.\\d+-\\d+-\\d+)?\\.tmp\$');
  try {
    await for (final f in target.parent.list(followLinks: false)) {
      if (f is! File || !ours.hasMatch(f.uri.pathSegments.last)) continue;
      try {
        if (DateTime.now().difference(f.lastModifiedSync()) >= minAge) f.deleteSync();
      } on FileSystemException catch (_) {
        // Gone already, or in use: the next launch tries again.
      }
    }
  } on FileSystemException catch (_) {
    // The folder can't be listed: nothing to tidy.
  }
}

/// How long one save may take before the next one runs anyway. A save is an
/// encode (off the UI thread, itself cut off after [kEncodeTimeout] and redone
/// here) and one small file write: well under a second normally, a few
/// seconds on a slow, busy phone. 30 s is far past any real save, and short
/// enough that the edits after a stuck one still reach the disk while the
/// app is open, and the user hears about it (RETRY) instead of nothing.
const kSaveTimeout = Duration(seconds: 30);

/// How long to wait for the save worker's answer before encoding without it.
/// A healthy worker answers in milliseconds; no answer means it has died.
const kEncodeTimeout = Duration(seconds: 5);

/// Thrown into [SaveChain.add]'s `onError` when a save took longer than its timeout.
class SaveTimeout implements Exception {
  const SaveTimeout();
  @override
  String toString() => 'SaveTimeout';
}

/// Runs saves one at a time, in the order they were asked for. A save that
/// fails, or doesn't finish within [timeout], is handed to `onError` and the
/// next one still runs: one bad save never stops the ones after it.
class SaveChain {
  SaveChain({this.timeout = kSaveTimeout});
  final Duration timeout;
  Future<void> _tail = Future.value();

  /// Resolves once every save asked for so far has finished or been given up on. Never fails.
  Future<void> get idle => _tail;

  /// Queues [job]. It is passed `givenUp`: true once its time ran out, so a
  /// late job must not touch the file any more (a newer save may have written
  /// it). The returned future never fails.
  Future<void> add(
    Future<void> Function(bool Function() givenUp) job,
    void Function(Object error, StackTrace stack) onError,
  ) {
    return _tail = _tail.then((_) async {
      var givenUp = false;
      try {
        await Future.sync(() => job(() => givenUp)).timeout(
          timeout,
          onTimeout: () {
            givenUp = true;
            throw const SaveTimeout();
          },
        );
      } on Object catch (e, st) {
        try {
          onError(e, st);
        } on Object catch (_) {
          // Reporting must not stop the chain either.
        }
      }
    });
  }
}
