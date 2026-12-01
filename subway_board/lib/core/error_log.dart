// A small in-memory log of things that went wrong, for Settings → About.
// Only the last [ErrorLog.capacity] entries are kept, nothing is written to
// disk, and it is cleared when the app closes. The app, the widget's
// quick-add window and the widget's background worker each run their own
// copy of the code, so each keeps its own log; About shows the app's.
import 'dart:collection';

import 'package:flutter/foundation.dart' show debugPrint;

import 'errors.dart';

/// One thing that went wrong.
class ErrorEntry {
  const ErrorEntry(this.at, this.where, this.message, [this.stack]);

  /// When it happened (ms since epoch).
  final int at;

  /// Which step failed, in a few words ("save", "widget update").
  final String where;

  /// The error as text.
  final String message;

  /// Where in the code, when known.
  final String? stack;
}

/// The last [capacity] errors, newest first, in memory only.
class ErrorLog {
  /// How many entries are kept; older ones drop off.
  static const capacity = 50;

  final _entries = ListQueue<ErrorEntry>();

  /// The clock, replaced in tests.
  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  /// Newest first.
  List<ErrorEntry> get entries => _entries.toList().reversed.toList();

  /// Records [error] from [where] (also printed, for `adb logcat`).
  void record(String where, Object error, [StackTrace? stack]) {
    final message = '$error';
    debugPrint('$where: $message');
    _entries.addLast(ErrorEntry(clock(), where, message, stack?.toString()));
    while (_entries.length > capacity) {
      _entries.removeFirst();
    }
  }

  /// Records [error] unless it is a [UserFacingError]: those are written for
  /// the user and already on screen (a sync's status line, a toast), so they
  /// say nothing new. A sync that fails while offline isn't logged each time.
  void recordUnexplained(String where, Object error, [StackTrace? stack]) {
    if (error is UserFacingError) {
      debugPrint('$where: $error');
    } else {
      record(where, error, stack);
    }
  }

  /// Forgets every entry (Settings → About → Error log → Clear).
  void clear() => _entries.clear();
}

/// This copy of the app's log.
final errorLog = ErrorLog();
