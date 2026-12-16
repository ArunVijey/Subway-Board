// 2.14.2 audit #10: one failed or stuck save used to stop every later save in
// the session. Now it's reported, and the saves after it still run, in order.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/demo.dart';
import 'package:subwayboard/app/save_chain.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/error_log.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';

void main() {
  group('SaveChain', () {
    test('a save that fails is reported, and the next one still runs', () async {
      final chain = SaveChain();
      final ran = <int>[];
      final errors = <Object>[];
      unawaited(chain.add((_) async => throw const FileSystemException('disk full'), (e, _) => errors.add(e)));
      unawaited(chain.add((_) async => throw StateError('encode'), (e, _) => errors.add(e)));
      await chain.add((_) async => ran.add(3), (e, _) => errors.add(e));
      expect(ran, [3]);
      expect(errors, [isA<FileSystemException>(), isA<StateError>()]);
      await chain.idle; // never fails
    });

    test('a save that throws before its first await is reported too', () async {
      final chain = SaveChain();
      final errors = <Object>[];
      unawaited(chain.add((_) => throw StateError('sync'), (e, _) => errors.add(e)));
      var ran = false;
      await chain.add((_) async => ran = true, (e, _) => errors.add(e));
      expect(ran, isTrue);
      expect(errors.single, isA<StateError>());
    });

    test('a save that never finishes is given up on after the timeout, and told so', () async {
      final chain = SaveChain(timeout: const Duration(milliseconds: 50));
      final errors = <Object>[];
      late bool Function() hungGivenUp;
      final never = Completer<void>();
      unawaited(
        chain.add((givenUp) {
          hungGivenUp = givenUp;
          return never.future;
        }, (e, _) => errors.add(e)),
      );
      var ran = false;
      await chain.add((_) async => ran = true, (e, _) => errors.add(e)).timeout(const Duration(seconds: 5));
      expect(ran, isTrue);
      expect(errors.single, isA<SaveTimeout>());
      expect(hungGivenUp(), isTrue, reason: 'a late save must not touch the file');
      // Finishing late, even with an error, reports nothing more.
      never.completeError(StateError('late'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, hasLength(1));
    });

    test('saves run one at a time, in the order asked, around failures and hangs', () async {
      final chain = SaveChain(timeout: const Duration(milliseconds: 80));
      final started = <int>[], finished = <int>[], failed = <int>[];
      var running = 0, most = 0;
      Future<void> Function(bool Function()) job(int i, {int ms = 0, bool fail = false, bool hang = false}) =>
          (_) async {
            started.add(i);
            most = ++running > most ? running : most;
            try {
              if (hang) await Completer<void>().future;
              await Future<void>.delayed(Duration(milliseconds: ms));
              if (fail) throw StateError('save $i');
              finished.add(i);
            } finally {
              running--;
            }
          };
      // The hung save's running count never drops, so count from it.
      final futures = [
        chain.add(job(1, ms: 30), (_, _) => failed.add(1)),
        chain.add(job(2, fail: true), (_, _) => failed.add(2)),
        chain.add(job(3, ms: 5), (_, _) => failed.add(3)),
        chain.add(job(4, hang: true), (_, _) => failed.add(4)),
        chain.add(job(5, ms: 10), (_, _) => failed.add(5)),
        chain.add(job(6), (_, _) => failed.add(6)),
      ];
      await Future.wait(futures).timeout(const Duration(seconds: 5));
      expect(started, [1, 2, 3, 4, 5, 6]);
      expect(finished, [1, 3, 5, 6]);
      expect(failed, [2, 4]);
      expect(most, lessThanOrEqualTo(2), reason: 'only the given-up save may still be pending');
    });

    test('a report that throws does not stop the chain', () async {
      final chain = SaveChain();
      unawaited(chain.add((_) async => throw StateError('x'), (_, _) => throw StateError('toast')));
      var ran = false;
      await chain.add((_) async => ran = true, (_, _) {});
      expect(ran, isTrue);
    });
  });

  group('save files', () {
    late Directory dir;
    late File data;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('subwayboard-savefiles-');
      data = File('${dir.path}${Platform.pathSeparator}subway3.json');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a stalled save’s late write cannot land in a newer save’s file', () async {
      final chain = SaveChain(timeout: const Duration(milliseconds: 100));
      final stall = Completer<void>(), landed = Completer<void>(), finished = Completer<bool>();
      late String oldTmp, newTmp;
      unawaited(
        chain.add((givenUp) async {
          final done = writeSaveFile(
            data,
            'old',
            givenUp,
            write: (tmp, body) async {
              oldTmp = tmp.path;
              await stall.future;
              tmp.writeAsStringSync(body);
              landed.complete();
            },
          );
          finished.complete(done);
          await done;
        }, (_, _) {}),
      );
      var saved = false;
      await chain.add((givenUp) async {
        saved = await writeSaveFile(
          data,
          'new',
          givenUp,
          write: (tmp, body) async {
            newTmp = tmp.path;
            tmp.writeAsStringSync(body);
            // The older save's write lands now, between this write and its rename.
            stall.complete();
            await landed.future;
          },
        );
      }, (e, _) => fail('$e'));
      expect(saved, isTrue);
      expect(newTmp, isNot(oldTmp));
      expect(await finished.future, isFalse, reason: 'given up on: no rename');
      expect(data.readAsStringSync(), 'new');
      expect(dir.listSync(), hasLength(1), reason: 'neither save left its temporary file');
    });

    test('a save given up on before its rename leaves newer data alone', () async {
      data.writeAsStringSync('newer');
      var late_ = false;
      final ok = await writeSaveFile(
        data,
        'older',
        () => late_,
        write: (tmp, body) async {
          tmp.writeAsStringSync(body);
          late_ = true;
        },
      );
      expect(ok, isFalse);
      expect(data.readAsStringSync(), 'newer');
      expect(dir.listSync(), hasLength(1));
    });

    test('leftover temporary files are swept, fresh and unrelated ones are not', () async {
      File make(String name, {required bool old}) {
        final f = File('${dir.path}${Platform.pathSeparator}$name')..writeAsStringSync('x');
        if (old) f.setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));
        return f;
      }

      final gone = [make('subway3.json.tmp', old: true), make('subway3.json.123-4-567.tmp', old: true)];
      final kept = [
        make('subway3.json', old: true),
        make('subway3.json.123-5-567.tmp', old: false),
        make('subway3.json.corrupt-1', old: true),
        make('health.json.tmp', old: true),
      ];
      await sweepSaveTmp(data);
      for (final f in gone) {
        expect(f.existsSync(), isFalse, reason: f.path);
      }
      for (final f in kept) {
        expect(f.existsSync(), isTrue, reason: f.path);
      }
    });
  });

  test('the reason shown for a timeout or an encode error', () {
    expect(saveFailReason(const SaveTimeout()), 'it took too long');
    expect(saveFailReason(JsonUnsupportedObjectError(Object())), 'the data could not be written');
  });

  test('a save worker that never answers is given up on, and the save still comes out right', () async {
    final s = AppData();
    seedDemo(s);
    final silent = ReceivePort(); // takes the message, never replies: a dead worker
    swapSaveWorkerPort(silent.sendPort);
    addTearDown(silent.close);
    final text = await encodeInBackground(
      s,
      wait: const Duration(milliseconds: 50),
    ).timeout(const Duration(seconds: 10));
    expect(text, jsonEncode(s.toJson()));
    // Forgotten, and a new worker started in its place.
    for (var i = 0; i < 50 && !saveWorkerReady; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final now = swapSaveWorkerPort(null);
    swapSaveWorkerPort(now);
    expect(now, isNotNull);
    expect(now, isNot(silent.sendPort));
    expect(await encodeInBackground(s), jsonEncode(s.toJson()));
  });

  test('in the app: a save that cannot be encoded is reported with RETRY, and later saves still land', () async {
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-savechain-$pid');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    AppPlatform.useStartArgs(['docs=${dir.path}']);
    errorLog.clear();
    final app = AppState(Alerts(), GoogleAuth());
    await app.load(headless: true); // headless: each save writes at once
    final data = File('${dir.path}${Platform.pathSeparator}subway3.json');

    // A value JSON can't hold: this save fails.
    final ev = Event(id: 'bad-extra', cat: app.s.lines.first.id, start: 0, end: 60000);
    app.s.events.add(ev);
    app.s.lines.first.name = 'First';
    ev.extra['bad'] = Object();
    app.save();
    await app.flush();
    await Future<void>.delayed(Duration.zero);
    expect(app.toast?.text, startsWith('Could not save · '));
    expect(app.toast?.action?.label, 'RETRY');
    expect(errorLog.entries.map((e) => e.where), contains('save'));
    expect(data.existsSync() && data.readAsStringSync().contains('First'), isFalse);

    // The next saves still run, in order, and the last one wins.
    ev.extra.remove('bad');
    app.s.lines.first.name = 'Second';
    app.save();
    app.s.lines.first.name = 'Third';
    app.save();
    await app.flush();
    final saved = data.readAsStringSync();
    expect(saved, contains('Third'));
    expect(saved, isNot(contains('Second')));

    app.dispose();
    dir.deleteSync(recursive: true);
  });
}
