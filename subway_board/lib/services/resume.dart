// What was being typed when Android closed the app: the open form (event,
// task, money entry or quick add) is written to `resume.json` each time the
// app goes to the background, and cleared when the form closes. The next
// launch reopens it as it was. Only the app keeps one; the widget's windows
// and tests never write.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/error_log.dart';

/// A form left open: which (kind: event, task, txn, quick) and its values.
typedef Resumed = ({String kind, Map<String, Object?> data});

class ResumeStore {
  /// Older than this, a left-open form isn't brought back.
  static const maxAge = Duration(hours: 24);

  File? _file;

  /// The clock, replaced in tests.
  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;

  void use(Directory dir) => _file = File('${dir.path}/resume.json');

  /// Keeps [data] for [kind]. Written straight away: the app may be closed
  /// any moment after it goes to the background.
  void save(String kind, Map<String, Object?> data) {
    final f = _file;
    if (f == null) return;
    try {
      f.writeAsStringSync(jsonEncode({'kind': kind, 'at': clock(), 'data': data}), flush: true);
    } on Object catch (e, st) {
      errorLog.record('keep the open form', e, st);
    }
  }

  /// Forgets what [kind] kept (the form closed); another kind's is left.
  void clear(String kind) {
    final f = _file;
    if (f == null || !f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync());
      if (j is Map && j['kind'] == kind) f.deleteSync();
    } on Object {
      f.deleteSync(); // unreadable: nothing worth keeping
    }
  }

  /// The form left open last time, once (it's forgotten as it's read).
  Resumed? take() {
    final f = _file;
    if (f == null || !f.existsSync()) return null;
    try {
      final j = jsonDecode(f.readAsStringSync());
      f.deleteSync();
      if (j is! Map || j['data'] is! Map || j['at'] is! int) return null;
      if (clock() - (j['at'] as int) > maxAge.inMilliseconds) return null;
      return (kind: '${j['kind']}', data: Map<String, Object?>.from(j['data'] as Map));
    } on Object catch (e, st) {
      errorLog.record('read the open form', e, st);
      if (f.existsSync()) f.deleteSync(); // unreadable: don't try again next launch
      return null;
    }
  }

  @visibleForTesting
  void reset() => _file = null;
}

/// The app's copy.
final resume = ResumeStore();

/// For a form's State: keeps its values (from [draftData]) whenever the app
/// goes to the background, and forgets them when the form closes.
mixin KeepsDraft<T extends StatefulWidget> on State<T> {
  /// event, task, txn or quick.
  String get draftKind;

  /// What to keep, or null when there's nothing worth bringing back.
  Map<String, Object?>? draftData();

  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: keepDraft);
  }

  void keepDraft() {
    final d = draftData();
    if (d == null) {
      resume.clear(draftKind);
    } else {
      resume.save(draftKind, d);
    }
  }

  @override
  void dispose() {
    _life?.dispose();
    resume.clear(draftKind);
    super.dispose();
  }
}
