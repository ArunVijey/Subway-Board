import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/summary.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/settings_calendar.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/widgets.dart';

class _FakeAlerts extends Alerts {
  List<Alert> last = const [];

  @override
  Future<void> init() async {}

  @override
  Future<bool> enabled() async => true;

  @override
  Future<void> schedule(List<Alert> alerts, {required bool sound}) async => last = List.of(alerts);

  @override
  Future<void> cancelAll() async => last = const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 2 Dec 2026, 6:00 local: before the morning summary.
  final day0 = DateTime(2026, 12, 2).millisecondsSinceEpoch;
  final t0 = DateTime(2026, 12, 2, 6).millisecondsSinceEpoch;
  int h(int hour, [int min = 0]) => DateTime(2026, 12, 2, hour, min).millisecondsSinceEpoch;
  final evening = h(21);
  final realNow = nowMs;
  setUp(() => nowMs = () => t0);
  tearDown(() => nowMs = realNow);

  Event ev(String id, String title, int start, {bool allDay = false, String? task}) => Event(
    id: id,
    title: title,
    cat: 'E',
    start: start,
    end: allDay ? addDays(start, 1) : start + kHour,
    allDay: allDay,
    task: task,
  );

  Task task(String id, String title, String due, {int amount = 0, bool done = false}) =>
      Task(id: id, title: title, cat: 'A', due: due, amount: amount, done: done);

  Txn spend(String id, int at, int amount) => Txn(id: id, title: id, cat: 'food', at: at, amount: amount);

  /// A busy day: a holiday, four timed departures, two to-dos (one overdue),
  /// rent due, and one task done already.
  AppData busy() => AppData()
    ..events = [
      ev('d', 'Dinner', h(19)),
      ev('g', 'Gym', h(6)),
      ev('s', 'Standup', h(9, 30)),
      ev('hol', 'Holiday', day0, allDay: true),
      ev('l', 'Lunch', h(13)),
    ]
    ..tasks = [
      task('call', 'Call mum', '2026-12-02'),
      task('old', 'File taxes', '2026-11-28'),
      task('rent', 'Rent', '2026-12-02', amount: 1200000),
      task('done', 'Done already', '2026-12-02', done: true),
      task('later', 'Next week', '2026-12-09'),
    ]
    ..money = Money(currency: '₹');

  group('morning: today’s timetable', () {
    test('departures with the first one, to-dos, overdue and bills', () {
      final m = morningSummary(busy(), day0, const SummaryStyle())!;
      expect(m.title, 'TODAY · 5 departures · first GYM 6:00 AM');
      expect(m.body.split('\n'), [
        'All day · Holiday',
        '6:00 AM · Gym',
        '9:30 AM · Standup',
        '1:00 PM · Lunch',
        '+1 more departure',
        'To do: 2 to-dos (1 overdue)',
        'Bills due: Rent ₹12,000',
      ]);
    });

    test('24-hour clock', () {
      final m = morningSummary(busy(), day0, const SummaryStyle(use24h: true))!;
      expect(m.title, 'TODAY · 5 departures · first GYM 06:00');
      expect(m.body, contains('13:00 · Lunch'));
    });

    test('a day with nothing on: no summary', () {
      final s = busy()
        ..events = []
        ..tasks = [task('later', 'Next week', '2026-12-09'), task('done', 'Done', '2026-12-02', done: true)];
      expect(morningSummary(s, day0, const SummaryStyle()), isNull);
      expect(morningSummary(AppData(), day0, const SummaryStyle()), isNull);
    });

    test('no departures: the to-dos lead', () {
      final s = busy()..events = [];
      final m = morningSummary(s, day0, const SummaryStyle())!;
      expect(m.title, 'TODAY · 2 to-dos (1 overdue)');
      expect(m.body.split('\n'), ['To do: 2 to-dos (1 overdue)', 'Bills due: Rent ₹12,000']);
    });

    test('a task riding on the board as a departure counts once', () {
      final s = AppData()
        ..events = [ev('g', 'Gym', h(18), task: 'gym')]
        ..tasks = [task('gym', 'Gym', '2026-12-02')];
      final m = morningSummary(s, day0, const SummaryStyle())!;
      expect(m.title, 'TODAY · 1 departure · first GYM 6:00 PM');
      expect(m.body, isNot(contains('To do')));
    });

    test('App lock: counts only, no titles, times or amounts', () {
      final m = morningSummary(busy(), day0, const SummaryStyle(private: true))!;
      expect(m.title, 'TODAY · 5 departures, 2 to-dos (1 overdue), 1 bill due');
      expect(m.body, '5 departures, 2 to-dos (1 overdue), 1 bill due');
      for (final secret in ['Gym', 'GYM', 'Rent', 'Call', 'Holiday', '₹', 'AM', 'PM']) {
        expect('${m.title} ${m.body}', isNot(contains(secret)), reason: secret);
      }
    });

    test('amounts hidden: titles stay, amounts are dots', () {
      final m = morningSummary(busy(), day0, const SummaryStyle(hideAmounts: true))!;
      expect(m.body, contains('Bills due: Rent ₹ ••••••'));
      expect(m.body, isNot(contains('12,000')));
      expect(m.title, contains('GYM'));
    });
  });

  group('evening: end of line', () {
    AppData day({int budget = 3000000, List<Task>? tasks}) => AppData()
      ..tasks = tasks ?? [task('call', 'Call mum', '2026-12-02'), task('old', 'File taxes', '2026-11-28')]
      ..money = Money(currency: '₹', budget: budget)
      ..money.txns.addAll([
        spend('chai', h(8), 4000),
        spend('lunch', h(13), 120000),
        spend('nov', DateTime(2026, 11, 28, 12).millisecondsSinceEpoch, 500000),
      ]);

    test('spent today, left this month and per day (the Money tab’s maths), to-dos still open', () {
      final s = day();
      final e = eveningSummary(s, day0, evening, const SummaryStyle())!;
      final st = monthStats(s.money, s.tasks, cycleMonth(evening), evening);
      expect(st.left, 3000000 - 124000);
      expect(e.title, 'END OF LINE · spent ₹1,240 · 2 to-dos left');
      expect(e.body.split('\n'), [
        'Spent ₹1,240 today · 2 entries',
        '${fmtMoney(st.left, '₹')} left this month · ${fmtMoney(st.perDay, '₹')} a day',
        'Still open: File taxes, Call mum',
      ]);
      expect(e.body, contains('₹28,760 left this month · ₹958.66 a day')); // 30 days left, Dec 2–31
    });

    test('budget cycle start day: the cycle’s spending and days left', () {
      final s = day();
      final e = eveningSummary(s, day0, evening, const SummaryStyle(startDay: 25))!;
      final st = monthStats(s.money, s.tasks, cycleMonth(evening, startDay: 25), evening, startDay: 25);
      expect(st.daysLeft, 23); // 2 Dec to 24 Dec
      expect(e.body, contains('${fmtMoney(st.left, '₹')} left this cycle · ${fmtMoney(st.perDay, '₹')} a day'));
      expect(e.body, contains('₹23,760 left this cycle · ₹1,033.04 a day'));
    });

    test('over budget, and no budget at all', () {
      final over = eveningSummary(day(budget: 100000), day0, evening, const SummaryStyle())!;
      expect(over.body, contains('₹240 over budget this month'));
      final none = eveningSummary(day(budget: 0), day0, evening, const SummaryStyle())!;
      expect(none.body, isNot(contains('left this')));
    });

    test('nothing logged and nothing open: no summary; either alone is enough', () {
      final empty = AppData()..money = Money(currency: '₹', budget: 3000000);
      expect(eveningSummary(empty, day0, evening, const SummaryStyle()), isNull);
      final onlyTodo = empty..tasks = [task('call', 'Call mum', '2026-12-02')];
      final e = eveningSummary(onlyTodo, day0, evening, const SummaryStyle())!;
      expect(e.title, 'END OF LINE · nothing spent · 1 to-do left');
      expect(e.body, startsWith('Nothing logged today'));
      final onlySpend = day(tasks: []);
      expect(eveningSummary(onlySpend, day0, evening, const SummaryStyle())!.title, 'END OF LINE · spent ₹1,240');
    });

    test('App lock: counts only', () {
      final e = eveningSummary(day(), day0, evening, const SummaryStyle(private: true))!;
      expect(e.title, 'END OF LINE · 2 spends logged, 2 to-dos left');
      expect(e.body, '2 spends logged, 2 to-dos left');
      for (final secret in ['₹', 'Call', 'taxes', 'left this']) {
        expect('${e.title} ${e.body}', isNot(contains(secret)), reason: secret);
      }
    });

    test('amounts hidden: dots, no budget figures, to-dos still named', () {
      final e = eveningSummary(day(), day0, evening, const SummaryStyle(hideAmounts: true))!;
      expect(e.title, 'END OF LINE · 2 spends logged · 2 to-dos left');
      expect(e.body.split('\n'), ['Spent ₹ •••••• today · 2 entries', 'Still open: File taxes, Call mum']);
      expect(e.body, isNot(contains('1,240')));
    });
  });

  group('dailySummaries()', () {
    test('a week of mornings and evenings at their times, past ones and empty days skipped', () {
      final s = busy()
        ..events = [ev('g', 'Gym', h(18))..repeat = Repeat('daily')]
        ..tasks = [];
      final list = dailySummaries(
        s,
        now: h(8), // today's morning one has gone
        morningAt: 7 * 60,
        eveningAt: 21 * 60 + 30,
        style: const SummaryStyle(),
      );
      final mornings = list.where((d) => !d.evening).toList();
      expect(mornings.map((d) => d.at), [for (var i = 1; i < kSummaryDays; i++) addDays(h(7), i)]);
      // Evenings: nothing logged and no to-dos, so none.
      expect(list.where((d) => d.evening), isEmpty);
    });

    test('off means none', () {
      expect(dailySummaries(busy(), now: t0, morningAt: null, eveningAt: null, style: const SummaryStyle()), isEmpty);
    });
  });

  group('fitAlerts()', () {
    Alert a(int at, [String kind = 'board']) => Alert(at, '$kind $at', '', kind: kind);

    test('the soonest, in order', () {
      final out = fitAlerts([a(3), a(1), a(2)], 2);
      expect(out.map((x) => x.at), [1, 2]);
    });

    test('the next two summaries keep a place when the list is full', () {
      final list = [for (var i = 0; i < 70; i++) a(i), a(100, 'summary'), a(200, 'summary'), a(300, 'summary')];
      final out = fitAlerts(list, kMaxScheduledAlerts);
      expect(out, hasLength(kMaxScheduledAlerts));
      expect(out.where((x) => x.kind == 'summary').map((x) => x.at), [100, 200]);
      expect(out.first.at, 0);
      expect(out.where((x) => x.kind == 'board').last.at, kMaxScheduledAlerts - 3);
    });
  });

  group('settings', () {
    test('defaults: both off, 7:00 AM and 9:00 PM, nothing saved', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      final p = app.summaryPrefs;
      expect((p.morning, p.evening, p.morningAt, p.eveningAt), (false, false, 7 * 60, 21 * 60));
      expect(app.s.settings.toJson().keys.where((k) => k.startsWith('summary')), isEmpty);
      app.dispose();
    });

    test('bad saved values fall back to defaults', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      app.s.settings.extra.addAll({
        kSummaryMorningKey: 'yes',
        kSummaryEveningKey: 1,
        kSummaryMorningAtKey: 2000,
        kSummaryEveningAtKey: '21:00',
      });
      final p = app.summaryPrefs;
      expect((p.morning, p.evening, p.morningAt, p.eveningAt), (false, false, 7 * 60, 21 * 60));
      app.dispose();
    });

    test('survive a backup round trip; off and default times remove their keys', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      app.summaryPrefs
        ..setMorning(true)
        ..setEvening(true)
        ..setMorningAt(6 * 60 + 30)
        ..setEveningAt(22 * 60);
      final back = AppState(_FakeAlerts(), GoogleAuth())
        ..s = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>);
      final p = back.summaryPrefs;
      expect((p.morning, p.evening, p.morningAt, p.eveningAt), (true, true, 6 * 60 + 30, 22 * 60));
      p
        ..setMorning(false)
        ..setEvening(false)
        ..setMorningAt(7 * 60)
        ..setEveningAt(21 * 60);
      expect(back.s.settings.extra.keys.where((k) => k.startsWith('summary')), isEmpty);
      app.dispose();
      back.dispose();
    });
  });

  group('scheduled with the other reminders', () {
    AppState start(_FakeAlerts f) => AppState(f, GoogleAuth())
      ..s = busy()
      ..s.settings.notify = true
      ..s.settings.billReminders = false;

    List<Alert> sums(_FakeAlerts f) => f.last.where((a) => a.kind == 'summary').toList();

    Future<void> settle(WidgetTester tester) => tester.pump(const Duration(seconds: 1));

    Future<void> done(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    testWidgets('off by default; turning on, times, edits, lock and money privacy reschedule', (tester) async {
      final f = _FakeAlerts();
      final app = start(f)..save();
      await settle(tester);
      expect(sums(f), isEmpty);

      app.summaryPrefs.setMorning(true);
      await settle(tester);
      expect(sums(f).first.at, h(7));
      expect(sums(f).first.title, 'TODAY · 5 departures · first GYM 6:00 AM');

      app.summaryPrefs.setMorningAt(6 * 60 + 45);
      await settle(tester);
      expect(sums(f).first.at, h(6, 45));

      // A new departure before the gym: the text follows.
      app.s.events.add(ev('run', 'Run', h(5)));
      app.save();
      await settle(tester);
      expect(sums(f).first.title, 'TODAY · 6 departures · first RUN 5:00 AM');

      app.calendarPrefs.setTimeFormat('24h');
      await settle(tester);
      expect(sums(f).first.title, 'TODAY · 6 departures · first RUN 05:00');

      app.s.settings.extra['appLock'] = true;
      app.save();
      await settle(tester);
      expect(sums(f).first.title, 'TODAY · 6 departures, 2 to-dos (1 overdue), 1 bill due');
      app.s.settings.extra.remove('appLock');

      app.moneyPrefs.setHideAmountsByDefault(true);
      await settle(tester);
      expect(sums(f).first.body, contains('Rent ₹ ••••••'));

      app.summaryPrefs.setMorning(false);
      await settle(tester);
      expect(sums(f), isEmpty);
      await done(tester, app);
    });

    testWidgets('the evening one follows what’s logged and takes the log reminder’s place', (tester) async {
      final f = _FakeAlerts();
      final app = start(f)
        ..s.tasks = []
        ..s.money.budget = 3000000
        ..save();
      await settle(tester);
      Iterable<Alert> nudge() => f.last.where((a) => a.title == 'Anything to log today?' && a.at == evening);
      expect(nudge(), hasLength(1));

      app.summaryPrefs.setEvening(true);
      await settle(tester);
      expect(sums(f), isEmpty, reason: 'nothing logged, nothing open: nothing to say');
      expect(nudge(), hasLength(1), reason: 'the log reminder still asks');

      // A to-do due today: the summary says nothing was logged, in the reminder's place.
      app.s.tasks.add(task('call', 'Call mum', '2026-12-02'));
      app.save();
      await settle(tester);
      expect(sums(f).first.at, evening);
      expect(sums(f).first.title, 'END OF LINE · nothing spent · 1 to-do left');
      expect(nudge(), isEmpty);

      app.saveTxn(spend('lunch', h(13), 50000));
      await settle(tester);
      expect(sums(f).first.title, 'END OF LINE · spent ₹500 · 1 to-do left');

      app.saveTxn(spend('dinner', h(19), 25000));
      await settle(tester);
      expect(sums(f).first.title, 'END OF LINE · spent ₹750 · 1 to-do left');
      expect(sums(f).first.body, contains('left this month'));
      await done(tester, app);
    });

    testWidgets('back in the app on a new day: rescheduled from that day', (tester) async {
      final f = _FakeAlerts();
      final app = start(f);
      app.summaryPrefs.setMorning(true);
      await settle(tester);
      expect(sums(f).first.at, h(7));

      nowMs = () => addDays(t0, 1);
      app.s.events.add(ev('t', 'Tomorrow', addDays(h(10), 2)));
      app.resumed();
      await settle(tester);
      expect(sums(f).first.at, addDays(h(7), 1), reason: 'yesterday’s overdue to-dos');
      expect(sums(f).first.title, 'TODAY · 3 to-dos (3 overdue)');
      expect(sums(f).map((a) => a.at), contains(addDays(h(7), 2)));
      await done(tester, app);
    });

    testWidgets('a full week of reminders doesn’t starve the next summaries', (tester) async {
      final f = _FakeAlerts();
      final app = start(f)
        ..s.events = [
          for (var i = 0; i < 80; i++) Event(id: 'e$i', title: 'E$i', cat: 'E', start: h(6, 30) + i * kMin, end: h(23)),
        ];
      app.summaryPrefs
        ..setMorning(true)
        ..setEvening(true);
      await settle(tester);
      expect(f.last, hasLength(kMaxScheduledAlerts));
      expect(sums(f).map((a) => a.at), [h(7), evening]);
      await done(tester, app);
    });
  });

  group('settings page', () {
    Future<AppState> pump(WidgetTester tester, Widget home) async {
      final app = AppState(_FakeAlerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = []
        ..s.settings.notify = true;
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => PalScope(pal: Pal.dark, child: w!),
            home: home,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return app;
    }

    Future<void> done(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    Future<void> show(WidgetTester tester, String label) async {
      await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
    }

    testWidgets('Calendar → Alerts: today’s timetable, its time, 12/24-hour and the lock', (tester) async {
      final app = await pump(tester, const CalendarSettingsPage());
      await show(tester, 'Today’s timetable');
      expect(find.text('Morning summary: departures, to-dos, bills'), findsOneWidget);
      expect(find.text('Timetable time'), findsNothing);

      await tester.tap(find.text('Today’s timetable'));
      await tester.pumpAndSettle();
      expect(app.summaryPrefs.morning, isTrue);
      expect(find.text('Each morning at 7:00 AM'), findsOneWidget);
      expect(find.text('Timetable time'), findsOneWidget);

      app.s.settings.extra['appLock'] = true;
      app.calendarPrefs.setTimeFormat('24h');
      await tester.pumpAndSettle();
      expect(find.text('Each morning at 07:00 · counts only while App lock is on'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);
      await done(tester, app);
    });

    testWidgets('Money → Alerts: end of line after the evening log reminder; off while notifications are', (
      tester,
    ) async {
      final app = await pump(tester, const MoneySettingsPage());
      await show(tester, 'End of line');
      final log = tester.getTopLeft(find.text('Evening log reminder')).dy;
      expect(tester.getTopLeft(find.text('End of line')).dy, greaterThan(log));

      await tester.tap(find.text('End of line'));
      await tester.pumpAndSettle();
      expect(app.summaryPrefs.evening, isTrue);
      expect(find.text('Each evening at 9:00 PM'), findsOneWidget);
      expect(find.text('End of line time'), findsOneWidget);

      app.s.settings.notify = false;
      app.calendarPrefs.setTimeFormat('12h');
      await tester.pumpAndSettle();
      final row = find.ancestor(of: find.text('End of line'), matching: find.byType(Row)).first;
      expect(tester.widget<PillSwitch>(find.descendant(of: row, matching: find.byType(PillSwitch))).onChanged, isNull);
      await done(tester, app);
    });
  });
}
