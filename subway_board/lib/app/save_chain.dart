import 'dart:async';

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
