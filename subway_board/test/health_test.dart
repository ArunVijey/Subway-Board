// 2.13 #19 and #20: the crash log and the usage counts, kept on the phone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/core/health.dart';
import 'package:subwayboard/services/health_store.dart';
import 'package:subwayboard/ui/settings_health.dart' show healthShort;
import 'package:subwayboard/ui/suggest_chip.dart';
import 'package:subwayboard/ui/theme.dart';

const day = 86400000;
final now = DateTime(2026, 12, 4, 12).millisecondsSinceEpoch;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('health'));
  tearDown(() async {
    await health.settled;
    health.reset();
    dir.deleteSync(recursive: true);
  });

  Future<List<Map<String, Object?>>> none() async => const [];

  group('Health', () {
    test('counts crashes and freezes in the last 30 days only', () {
      final h = Health()
        ..add(TroubleEntry(now - 40 * day, Trouble.crash, 'old'), now)
        ..add(TroubleEntry(now - day, Trouble.crash, 'a'), now)
        ..add(TroubleEntry(now - 2 * day, Trouble.freeze, 'b'), now)
        ..add(TroubleEntry(now - 3 * day, Trouble.freeze, 'c'), now);
      expect(h.count(Trouble.crash, now), 1);
      expect(h.count(Trouble.freeze, now), 2);
      expect(h.summary(now), '1 crash · 2 freezes in 30 days');
      expect(healthShort(h, now), '1 crash · 2 freezes');
      expect(Health().summary(now), 'No crashes in 30 days');
      expect(healthShort(Health(), now), 'No crashes');
    });

    test('drops entries older than 90 days and keeps at most 200', () {
      final h = Health()..add(TroubleEntry(now - 91 * day, Trouble.crash, ''), now);
      expect(h.troubles, isEmpty);
      for (var i = 0; i < 250; i++) {
        h.add(TroubleEntry(now - i, Trouble.error, '$i'), now);
      }
      expect(h.troubles.length, Health.capacity);
      expect(h.troubles.last.what, '0', reason: 'the newest are kept');
    });

    test("Android's exits are counted once each, and normal exits not at all", () {
      final h = Health();
      final exits = [
        {'at': now - 5000, 'kind': 'crash', 'what': 'java.lang.IllegalStateException'},
        {'at': now - 4000, 'kind': 'freeze', 'what': 'Input dispatching timed out'},
        {'at': now - 3000, 'kind': 'other'},
        {'at': 'bad'},
      ];
      expect(h.addExits(exits, now), 2);
      expect(h.addExits(exits, now), 0, reason: 'read again on the next start');
      expect(h.lastExit, now - 4000);
      expect(
        h.addExits([
          ...exits,
          {'at': now, 'kind': 'crash', 'what': 'x'},
        ], now),
        1,
      );
      expect(h.count(Trouble.crash, now), 2);
    });

    test('usage is off until switched on, and on starts from zero', () {
      final h = Health()
        ..chipShown('make-bill')
        ..quickSaved(dropped: true, byHand: false);
      expect(h.chips, isEmpty);
      expect(h.quick.saves, 0);
      h
        ..setCounting(true, now)
        ..chipShown('make-bill')
        ..chipShown('make-bill')
        ..chipTapped('make-bill')
        ..quickSaved(dropped: true, byHand: false)
        ..quickSaved(dropped: false, byHand: true)
        ..quickSaved(dropped: false, byHand: false);
      expect((h.chips['make-bill']!.shown, h.chips['make-bill']!.tapped), (2, 1));
      expect((h.quick.saves, h.quick.dropped, h.quick.byHand), (3, 1, 1));
      expect(h.countingSince, now);
      h.setCounting(true, now + 1);
      expect(h.chips, isEmpty);
    });

    test('round-trips through JSON, and a broken file starts empty', () {
      final h = Health(counting: true, countingSince: now, lastExit: 7)
        ..add(TroubleEntry(now, Trouble.freeze, 'f'), now)
        ..chipShown('to-later')
        ..chipTapped('to-later')
        ..quickSaved(dropped: true, byHand: true);
      final back = Health.fromJson(h.toJson());
      expect(back.toJson(), h.toJson());
      expect(Health.fromJson('nope').toJson(), Health().toJson());
      expect(Health.fromJson({'troubles': 3, 'chips': <int>[], 'quick': 'x'}).toJson(), Health().toJson());
    });
  });

  group('HealthStore', () {
    test('nothing is counted or written before it loads', () {
      health
        ..recordError(StateError('x'))
        ..setCounting(true)
        ..chipShown('make-bill', '');
      expect(File('${dir.path}/health.json').existsSync(), isFalse);
      expect(health.data.chips, isEmpty);
    });

    test('a crash survives a restart', () async {
      health.clock = () => now;
      await health.load(
        dir: dir,
        exits: () async => [
          {'at': now - 1000, 'kind': 'crash', 'what': 'boom'},
        ],
      );
      health.recordError(StateError('lost'));
      await health.settled;
      health.reset();

      // The next start: the same exit is reported again and isn't counted twice.
      health.clock = () => now + 1000;
      await health.load(
        dir: dir,
        exits: () async => [
          {'at': now - 1000, 'kind': 'crash', 'what': 'boom'},
        ],
      );
      expect(health.data.count(Trouble.crash, now), 1);
      expect(health.data.count(Trouble.error, now), 1);
      expect(health.data.troubles.last.what, 'Bad state: lost');
    });

    test('counts are written after a pause, then kept', () async {
      await health.load(dir: dir, exits: none);
      health.setCounting(true);
      health.chipShown('still-going', 'e1');
      health.chipShown('still-going', 'e1');
      health.chipShown('still-going', 'e2');
      health.chipTapped('still-going');
      health.flush();
      await health.settled;
      health.reset();
      await health.load(dir: dir, exits: none);
      expect(health.data.counting, isTrue);
      expect(health.data.chips['still-going']!.tapped, 1);
      expect(health.data.chips['still-going']!.shown, 2, reason: 'once per event a day');
      health
        ..clearCounts()
        ..chipShown('still-going', 'e1');
      expect(health.data.chips['still-going']!.shown, 1, reason: 'from zero, seen again');
    });
  });

  testWidgets('a suggestion chip counts being shown and tapped', (tester) async {
    await tester.runAsync(() async {
      await health.load(dir: dir, exits: none);
      health.setCounting(true);
      await health.settled;
    });
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(
            body: Center(
              child: SuggestChip(
                text: 'Make it a bill · Monthly',
                semantics: 'bill',
                count: 'make-bill',
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Make it a bill · Monthly'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expect((health.data.chips['make-bill']!.shown, health.data.chips['make-bill']!.tapped), (1, 1));
    await tester.runAsync(() async {
      health.flush();
      await health.settled;
    });
  });
}
