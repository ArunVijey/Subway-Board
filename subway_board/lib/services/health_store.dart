// Keeps [Health] in `health.json` next to the data file: the crash log and
// the usage counts. Only the app loads it; until then (and in the widget's
// windows and in tests) nothing is counted or written.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/error_log.dart';
import '../core/health.dart';
import 'platform.dart';

class HealthStore extends ChangeNotifier {
  Health data = Health();
  File? _file;
  Timer? _later;
  AppLifecycleListener? _life;

  /// The clock, replaced in tests.
  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  bool get loaded => _file != null;

  /// Reads the file in [dir] (the app's data folder by default), then adds
  /// the crashes and freezes Android recorded since the last read.
  Future<void> load({Directory? dir, Future<List<Map<String, Object?>>> Function()? exits}) async {
    final d = dir ?? await AppPlatform.docsDir();
    final f = File('${d.path}/health.json');
    try {
      if (f.existsSync()) data = Health.fromJson(jsonDecode(await f.readAsString()));
    } on Object catch (e, st) {
      errorLog.record('read health log', e, st);
    }
    _file = f;
    final added = data.addExits(await (exits ?? AppPlatform.exits)(), clock());
    if (added > 0) await _write();
    _life ??= AppLifecycleListener(onHide: flush, onDetach: flush);
    notifyListeners();
  }

  /// An uncaught error: written straight away, in case the app is going down.
  void recordError(Object error) {
    if (!loaded) return;
    final line = '$error'.split('\n').first;
    data.add(TroubleEntry(clock(), Trouble.error, line.length > 200 ? line.substring(0, 200) : line), clock());
    unawaited(_write());
    notifyListeners();
  }

  /// Chips already counted as shown: one count per chip, `subject` (the task,
  /// event or quick-add sheet it's for) and day, however often it's rebuilt.
  final _seen = <String>{};

  void chipShown(String id, String subject) {
    if (!loaded || !data.counting) return;
    final now = clock();
    final day = DateTime.fromMillisecondsSinceEpoch(now);
    if (!_seen.add('$id|$subject|${day.year}-${day.month}-${day.day}')) return;
    data.chipShown(id);
    _soon();
  }

  void chipTapped(String id) {
    if (!loaded || !data.counting) return;
    data.chipTapped(id);
    _soon();
  }

  void quickSaved({required bool dropped, required bool byHand}) {
    if (!loaded || !data.counting) return;
    data.quickSaved(dropped: dropped, byHand: byHand);
    _soon();
  }

  void setCounting(bool on) {
    _seen.clear();
    data.setCounting(on, clock());
    unawaited(_write());
    notifyListeners();
  }

  void clearCounts() {
    _seen.clear();
    data.clearCounts(clock());
    unawaited(_write());
    notifyListeners();
  }

  /// Forgets the crash log (About → Clear).
  void clearTroubles() {
    data.troubles.clear();
    unawaited(_write());
    notifyListeners();
  }

  /// Counts are written a few seconds after they change, not on every chip.
  void _soon() {
    _later?.cancel();
    _later = Timer(const Duration(seconds: 3), flush);
  }

  void flush() {
    if (_later == null) return;
    _later!.cancel();
    _later = null;
    unawaited(_write());
  }

  Future<void> _chain = Future.value();

  /// Done when every write asked for so far is on disk.
  @visibleForTesting
  Future<void> get settled => _chain;

  /// One write at a time: two at once would share the temporary file.
  Future<void> _write() => _chain = _chain.then((_) => _writeNow());

  Future<void> _writeNow() async {
    final f = _file;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(data.toJson()), flush: true);
      await tmp.rename(f.path);
    } on Object catch (e, st) {
      errorLog.record('write health log', e, st);
    }
  }

  @visibleForTesting
  void reset() {
    _later?.cancel();
    _later = null;
    _life?.dispose();
    _life = null;
    _file = null;
    _seen.clear();
    _chain = Future.value();
    data = Health();
  }
}

/// The app's copy.
final health = HealthStore();
