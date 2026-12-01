import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Flutter only starts an idle-priority task (SchedulerBinding.scheduleTask
// with Priority.idle, or anything below Priority.animation) when no
// animation is running, and it re-checks on every turn of the event loop
// until then. This app always has one running (the live row's glow repeats
// forever), so such a task never runs and the check spins without pause: a
// busy CPU on the phone, and under the test clock a loop that filled all
// 31 GB of RAM on 2026-12-01 and crashed Windows. Use a plain Timer instead.
void main() {
  test('the app never queues idle-priority scheduler tasks', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('scheduleTask(')) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: 'scheduleTask spins while an animation runs; see the note in this test');
  });
}
