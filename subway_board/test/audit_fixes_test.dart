// Regression tests for the 2.6 Opus audit (docs/audit-2.6/OPUS-AUDIT.md):
// quick-add false positives, monthly repeats, un-ticking history copies,
// rollover and per-month limits, and linked one-off events.
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Tuesday 1 Dec 2026, 10:00 (the audit's day). November has 30 days.
  final dec1 = DateTime(2026, 12, 1, 10).millisecondsSinceEpoch;
  final nov15 = DateTime(2026, 11, 15, 10).millisecondsSinceEpoch;
  final real = nowMs;
  setUp(() => nowMs = () => dec1);
  tearDown(() => nowMs = real);

  Quick p(String s, QMode m, {int? at}) {
    final d = normalize(null);
    return parseQuick(s, m, d, d.money, now: at ?? dec1);
  }

  group('quick add · H2 distances are not money', () {
    test('"Morning run 5k" has no amount', () {
      final q = p('Morning run 5k', QMode.task);
      expect(q.amount, isNull);
      expect(q.title, 'Morning run 5k');
    });
    test('"Run 10k sat 7am" keeps the day and time, no amount', () {
      final q = p('Run 10k sat 7am', QMode.task);
      expect(q.amount, isNull);
      expect(q.due, '2026-12-05');
      expect(q.time, 7 * 60);
    });
    test('a marked or bill amount in k still counts', () {
      expect(p('Laptop service ₹3.7k', QMode.task).amount, 370000);
      expect(p('Pay gym fee 5k', QMode.task).amount, 500000);
      expect(p('Laptop service 3pm 3700', QMode.task).amount, 370000);
    });
  });

  group('quick add · M1 only real month names are months', () {
    test('"Half marathon 21 km sun 6am" is this Sunday', () {
      final q = p('Half marathon 21 km sun 6am', QMode.event);
      expect(q.due, '2026-12-06');
      expect(q.time, 6 * 60);
      expect(q.title, 'Half marathon 21 km');
    });
    test('"Read 2 novels", "Decorate 2 rooms", "Buy 2 marbles" have no date', () {
      for (final s in ['Read 2 novels', 'Decorate 2 rooms', 'Buy 2 marbles']) {
        final q = p(s, QMode.task);
        expect(q.due, isNull, reason: s);
        expect(q.title, s, reason: s);
      }
    });
    test('full, short and dotted month names still work', () {
      expect(p('Trip 21 march', QMode.task).due, '2027-03-21');
      expect(p('Trip mar 21', QMode.task).due, '2027-03-21');
      expect(p('Trip 5 sept', QMode.task).due, '2027-09-05');
      expect(p('Trip 5 Dec.', QMode.task).due, '2026-12-05');
      expect(p('Trip june 3', QMode.task).due, '2027-06-03');
    });
  });

  group('quick add · M4 a day the month lacks', () {
    test('"31st" in November is Dec 31, not Dec 1', () {
      expect(p('Pay rent 31st monthly', QMode.task, at: nov15).due, '2026-12-31');
    });
    test('"30th" late in January skips February', () {
      final jan31 = DateTime(2027, 1, 31, 10).millisecondsSinceEpoch;
      expect(p('Report 30th', QMode.task, at: jan31).due, '2027-03-30');
    });
    test('spends go back to the last month that has it', () {
      expect(p('Rent 31st 15000', QMode.spend).due, '2026-10-31');
    });
  });

  group('quick add · L2 spends a few days ahead stay this year', () {
    test('"Uber 2 dec 350" on Dec 1 is Dec 2 2026', () {
      expect(p('Uber 2 dec 350', QMode.spend).due, '2026-12-02');
    });
    test('far ahead still means last year', () {
      expect(p('Uber 20 dec 350', QMode.spend).due, '2025-12-20');
    });
  });

  group('M2 monthly repeats keep their day', () {
    test('nextDue with the anchor day', () {
      expect(nextDue('2027-02-28', 'monthly', day: 31), '2027-03-31');
      expect(nextDue('2027-04-30', 'monthly', day: 31), '2027-05-31');
      expect(nextDue('2027-01-31', 'c:2:m', day: 31), '2027-03-31');
    });

    test('ticking a 31st task month after month', () {
      final jan31 = DateTime(2027, 1, 31, 10).millisecondsSinceEpoch;
      nowMs = () => jan31;
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.tasks.add(Task(id: 'r', title: 'Rent', cat: app.s.lines.first.id, due: '2027-01-31', repeat: 'monthly'));
      final dues = <String>[];
      for (var i = 0; i < 4; i++) {
        final t = app.taskById('r')!;
        nowMs = () => dms(t.due) + 10 * kHour;
        app.setTaskDone('r', true);
        dues.add(app.taskById('r')!.due);
      }
      expect(dues, ['2027-02-28', '2027-03-31', '2027-04-30', '2027-05-31']);
    });

    test('a due date moved by hand drops the old anchor', () {
      final t = Task(id: 'x', title: 'x', cat: 'A', due: '2027-02-15', repeat: 'monthly', repDay: 31);
      expect(anchorDay(t), 15);
    });

    test('repDay survives a save', () {
      final t = Task(id: 'x', title: 'x', cat: 'A', due: '2027-02-28', repeat: 'monthly', repDay: 31);
      final back = taskFromJson(t.toJson(), {'A'}, 'A')!;
      expect(back.repDay, 31);
      expect(anchorDay(back), 31);
    });
  });

  group('M3 un-ticking a history copy', () {
    AppState withRepeat() {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.tasks.add(
        Task(id: 'w', title: 'Water plants', cat: app.s.lines.first.id, due: '2026-12-01', repeat: 'c:2:d'),
      );
      app.setTaskDone('w', true);
      return app;
    }

    test('the latest copy steps the series back instead of duplicating', () {
      final app = withRepeat();
      expect(app.taskById('w')!.due, '2026-12-03');
      final copy = app.s.tasks.firstWhere((t) => t.done);
      app.setTaskDone(copy.id, false);
      expect(app.s.tasks.where((t) => !t.done).length, 1);
      expect(app.s.tasks.where((t) => t.done), isEmpty);
      expect(app.taskById('w')!.due, '2026-12-01');
    });

    test('a bill copy takes its payment back with it', () {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.tasks.add(
        Task(
          id: 'b',
          title: 'Internet',
          cat: app.s.lines.first.id,
          due: '2026-12-01',
          repeat: 'monthly',
          amount: 99900,
        ),
      );
      final n = app.s.money.txns.length;
      app.setTaskDone('b', true);
      expect(app.s.money.txns.length, n + 1);
      final copy = app.s.tasks.firstWhere((t) => t.done);
      app.setTaskDone(copy.id, false);
      expect(app.s.money.txns.length, n);
      expect(app.taskById('b')!.due, '2026-12-01');
      expect(app.s.tasks.length, 1);
    });
  });

  group('L3 one-off events follow a repeat the board cannot show', () {
    test('a fortnightly task moves its board event along', () {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      final t = Task(
        id: 'f',
        title: 'Clean filter',
        cat: app.s.lines.first.id,
        due: '2026-12-01',
        time: 9 * 60,
        repeat: 'biweekly',
      );
      app.addLinked(task: t, event: app.eventFromTask(t));
      final ev = app.linkedEvents('f').single;
      expect(ev.repeat, isNull);
      app.setTaskDone('f', true);
      expect(dstr(app.linkedEvents('f').single.start), '2026-12-15');
    });
  });

  group('H1 rollover only counts months that happened', () {
    Money money() {
      final m = normalize(null).money;
      m.cats.add(MCat(id: 'fun', name: 'Fun', emoji: '🎉', color: '#ff0000', budget: 150000, rollover: true));
      return m;
    }

    test('no history: no carry', () {
      expect(limitWithRollover(money(), money().cats.last, DateTime(2026, 12).millisecondsSinceEpoch), 150000);
    });

    test('carry starts with the first month of history', () {
      final m = money();
      // Spent 1,000 in October and nothing in November: 500 + 1,500 carried.
      m.txns.add(
        Txn(id: 't', title: 'Movie', cat: 'fun', at: DateTime(2026, 10, 10).millisecondsSinceEpoch, amount: 100000),
      );
      expect(limitWithRollover(m, m.cats.last, DateTime(2026, 12).millisecondsSinceEpoch), 150000 + 50000 + 150000);
    });

    test('carry starts no earlier than the month rollover was turned on', () {
      final m = money();
      m.txns.add(
        Txn(id: 't', title: 'Movie', cat: 'fun', at: DateTime(2026, 6, 10).millisecondsSinceEpoch, amount: 100000),
      );
      m.cats.last.rollFrom = '2026-12';
      expect(limitWithRollover(m, m.cats.last, DateTime(2026, 12).millisecondsSinceEpoch), 150000);
      expect(limitWithRollover(m, m.cats.last, DateTime(2027).millisecondsSinceEpoch), 150000 + 150000);
    });

    test('turning rollover on records the month', () {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      final c = app.s.money.cats.firstWhere((c) => !c.income).copy()..rollover = true;
      app.saveMCat(c);
      expect(app.s.money.cats.firstWhere((x) => x.id == c.id).rollFrom, '2026-12');
    });
  });

  group('M6 a new limit leaves past months alone', () {
    test('last month keeps the old limit', () {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      final m = app.s.money;
      m.txns.add(
        Txn(id: 't', title: 'Lunch', cat: 'food', at: DateTime(2026, 9, 3).millisecondsSinceEpoch, amount: 20000),
      );
      final food = m.cats.firstWhere((c) => c.id == 'food');
      final old = food.budget;
      app.saveMCat(food.copy()..budget = old + 100000);
      final now = m.cats.firstWhere((c) => c.id == 'food');
      expect(m.limitIn(now, DateTime(2026, 12).millisecondsSinceEpoch), old + 100000);
      expect(m.limitIn(now, DateTime(2026, 11).millisecondsSinceEpoch), old);
      expect(m.limitIn(now, DateTime(2026, 9).millisecondsSinceEpoch), old);
    });
  });
}
