import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/demo.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/platform.dart';

void main() {
  AppData seeded() {
    final s = AppData();
    seedDemo(s);
    return s;
  }

  test('a background save writes exactly what a save on the UI thread did', () async {
    final s = seeded();
    expect(await encodeInBackground(s), jsonEncode(s.toJson()));
  });

  test('the save is a snapshot: edits made after it starts are not in it', () async {
    final s = seeded();
    final before = jsonEncode(s.toJson());
    final pending = encodeInBackground(s);
    s.tasks.clear();
    s.money.txns.clear();
    expect(await pending, before);
  });

  test('later saves go through the long-lived worker, still as snapshots', () async {
    final s = seeded();
    await encodeInBackground(s); // starts the worker
    for (var i = 0; i < 50 && !saveWorkerReady; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(saveWorkerReady, isTrue);
    final before = jsonEncode(s.toJson());
    final pending = encodeInBackground(s);
    s.tasks.clear();
    expect(await pending, before);
    expect(await encodeInBackground(s), jsonEncode(s.toJson()));
  });

  test('a background backup matches the backup format', () async {
    final s = seeded();
    final text = await backupInBackground(s);
    final m = jsonDecode(text) as Map<String, dynamic>;
    expect(m['app'], 'subway-board');
    expect(m['version'], 3);
    expect(text, backupText(s, m['exportedAt'] as String));
  });

  test('the data folder can come from the start arguments', () async {
    final want = '${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-args-test';
    AppPlatform.useStartArgs(['other', 'docs=$want']);
    final got = await AppPlatform.docsDir();
    expect(got.path, want);
    await got.delete();
  });
}
