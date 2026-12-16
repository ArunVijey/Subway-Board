// Line stats (Lines → LINE STATS): hours per line over a period, the change
// on the period before, and the page in light and dark. Times are local
// (the tests run in India time, as CI does). Dec 14 2026 is a Monday.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/line_stats.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/line_stats.dart';
import 'package:subwayboard/ui/lines.dart';
import 'package:subwayboard/ui/theme.dart';

int at(int m, int d, [int h = 0, int min = 0]) => DateTime(2026, m, d, h, min).millisecondsSinceEpoch;

var _n = 0;
Event ev(String cat, int start, int end, {bool allDay = false, Repeat? repeat, String title = 'Trip'}) =>
    Event(id: 'e${_n++}', cat: cat, title: title, start: start, end: end, allDay: allDay, repeat: repeat);

AppData data(List<Event> events) => AppData()..events = events;

/// Wednesday Dec 16 2026, noon.
final now = at(12, 16, 12);

LineFigure fig(AppData s, StatsPeriod p, String line, {int weekStart = DateTime.monday, int? when}) =>
    lineTotals(s, periodRange(p, when ?? now, weekStart)).of(line);

void main() {
  group('periods', () {
    test('a week starts on the week start day, at local midnight, and stops at now', () {
      final mon = periodRange(StatsPeriod.week, now, DateTime.monday);
      expect(mon.from, at(12, 14));
      expect(mon.to, now);
      expect(mon.end, at(12, 21));
      expect(mon.partial, isTrue);
      final sun = periodRange(StatsPeriod.week, now, DateTime.sunday);
      expect(sun.from, at(12, 13));
      expect(DateTime.fromMillisecondsSinceEpoch(sun.from).hour, 0);
    });

    test('months are calendar months; last month is whole; 3 months is this month and the two before', () {
      final m = periodRange(StatsPeriod.month, now, DateTime.monday);
      expect((m.from, m.to, m.end), (at(12, 1), now, DateTime(2027).millisecondsSinceEpoch));
      final last = periodRange(StatsPeriod.lastMonth, now, DateTime.monday);
      expect((last.from, last.to, last.end), (at(11, 1), at(12, 1), at(12, 1)));
      expect(last.partial, isFalse);
      final three = periodRange(StatsPeriod.threeMonths, now, DateTime.monday);
      expect(three.from, at(10, 1));
    });

    test('the period before stops at the same point; a whole period is compared whole', () {
      final w = periodRange(StatsPeriod.week, now, DateTime.monday);
      final pw = previousRange(StatsPeriod.week, w);
      expect((pw.from, pw.to, pw.end), (at(12, 7), at(12, 9, 12), at(12, 14)));
      final m = periodRange(StatsPeriod.month, now, DateTime.monday);
      final pm = previousRange(StatsPeriod.month, m);
      expect((pm.from, pm.to), (at(11, 1), at(11, 16, 12)));
      final last = previousRange(StatsPeriod.lastMonth, periodRange(StatsPeriod.lastMonth, now, 1));
      expect((last.from, last.to), (at(10, 1), at(11, 1)));
      final three = previousRange(StatsPeriod.threeMonths, periodRange(StatsPeriod.threeMonths, now, 1));
      expect((three.from, three.to), (at(7, 1), at(9, 16, 12)));
    });

    test('the 31st compares with the end of a shorter month', () {
      final r = periodRange(StatsPeriod.month, at(12, 31, 9), DateTime.monday);
      final p = previousRange(StatsPeriod.month, r);
      expect((p.from, p.to), (at(11, 1), at(12, 1)));
    });
  });

  group('counting', () {
    test('an event across the week start counts only its part inside (and crosses midnight)', () {
      final s = data([ev('A', at(12, 13, 23), at(12, 14, 1))]); // Sun 11 PM to Mon 1 AM
      expect(fig(s, StatsPeriod.week, 'A').ms, kHour);
      expect(fig(s, StatsPeriod.week, 'A').trips, 1);
      // Weeks from Sunday: all of it is this week.
      expect(fig(s, StatsPeriod.week, 'A', weekStart: DateTime.sunday).ms, 2 * kHour);
      // The whole week before has the other hour.
      final prev = lineTotals(s, StatsRange(at(12, 7), at(12, 14), at(12, 14)));
      expect(prev.of('A').ms, kHour);
    });

    test('an overnight event inside the period counts in full', () {
      final s = data([ev('A', at(12, 14, 22), at(12, 15, 2))]);
      expect(fig(s, StatsPeriod.week, 'A').ms, 4 * kHour);
    });

    test('repeats count each occurrence; skipped days do not', () {
      final daily = ev('B', at(12, 1, 9), at(12, 1, 10), repeat: Repeat('daily'));
      final s = data([daily]);
      expect(fig(s, StatsPeriod.week, 'B').ms, 3 * kHour); // Mon, Tue, Wed
      expect(fig(s, StatsPeriod.week, 'B').trips, 3);
      expect(fig(s, StatsPeriod.week, 'B', weekStart: DateTime.sunday).ms, 4 * kHour); // and Sunday
      daily.exdates = [mkey(at(12, 15, 9))];
      expect(fig(s, StatsPeriod.week, 'B').ms, 2 * kHour);
      expect(fig(s, StatsPeriod.month, 'B').ms, 15 * kHour); // Dec 1–16, less the skipped Tuesday
    });

    test('overlapping events each count', () {
      final s = data([
        ev('A', at(12, 14, 10), at(12, 14, 11)),
        ev('A', at(12, 14, 10, 30), at(12, 14, 11, 30)),
        ev('B', at(12, 14, 10), at(12, 14, 11)),
      ]);
      final t = lineTotals(s, periodRange(StatsPeriod.week, now, 1));
      expect(t.of('A').ms, 2 * kHour);
      expect(t.of('A').trips, 2);
      expect(t.of('B').ms, kHour);
      expect(t.totalMs, 3 * kHour);
    });

    test('the future part of the current period is left out', () {
      final s = data([
        ev('A', at(12, 16, 11), at(12, 16, 13)), // going on now
        ev('A', at(12, 17, 9), at(12, 17, 10)), // tomorrow
      ]);
      expect(fig(s, StatsPeriod.week, 'A').ms, kHour);
      expect(fig(s, StatsPeriod.week, 'A').trips, 1);
      // Seen from the Sunday after, the whole week has happened.
      expect(fig(s, StatsPeriod.week, 'A', when: at(12, 20, 9)).ms, 3 * kHour);
    });

    test('all-day events are counted apart and add no hours', () {
      final s = data([ev('D', at(12, 14), at(12, 15), allDay: true)]);
      final f = fig(s, StatsPeriod.week, 'D');
      expect((f.ms, f.trips, f.allDay), (0, 0, 1));
    });

    test('nothing logged is empty', () {
      final rep = lineStatsReport(data([]), StatsPeriod.week, now, DateTime.monday);
      expect(rep.isEmpty, isTrue);
      expect(rep.rows, isEmpty);
      expect(rep.now.totalMs, 0);
    });
  });

  group('report', () {
    test('rows: most time first, share of the total and the change on last week', () {
      final s = data([
        ev('A', at(12, 14, 9), at(12, 14, 15)), // Work 6 h this week
        ev('A', at(12, 7, 9), at(12, 7, 11)), // 2 h last Monday
        ev('A', at(12, 10, 9), at(12, 10, 17)), // last Thursday: after the same point, left out
        ev('B', at(12, 15, 9), at(12, 15, 11)), // Focus 2 h
        ev('C', at(12, 8, 9), at(12, 8, 10)), // Deadlines: only last week
      ]);
      final rep = lineStatsReport(s, StatsPeriod.week, now, DateTime.monday);
      expect(rep.rows.map((r) => r.line.id), ['A', 'B', 'C']);
      final work = rep.rows.first;
      expect(work.share, 75);
      expect(work.change, 4 * kHour);
      expect(changeLabel(work.change), '▲ 4 h');
      expect(changeSpoken(work.change, StatsPeriod.week), 'up 4 hours on last week');
      expect(rep.rows[1].change, 2 * kHour);
      expect(rep.rows[2].now.ms, 0);
      expect(changeLabel(rep.rows[2].change), '▼ 1 h');
    });

    test('figures read like ridership', () {
      expect(hoursLabel(45 * kMin), '45 min');
      expect(hoursLabel(90 * kMin), '1.5 h');
      expect(hoursLabel(2 * kHour), '2 h');
      expect(hoursLabel(62 * kHour + 10 * kMin), '62 h');
      expect(hoursSpoken(kHour), '1 hour');
      expect(hoursSpoken(90 * kMin), '1.5 hours');
      expect(changeLabel(0), 'same');
      expect(changeLabel(-30 * kMin), '▼ 30 min');
    });
  });

  group('page', () {
    late AppState app;
    late int Function() realNow;
    setUp(() {
      realNow = nowMs;
      nowMs = () => now;
      app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = []
        ..s.settings.notify = false;
    });
    tearDown(() => nowMs = realNow);

    Future<void> pumpPage(WidgetTester tester, Pal pal, Widget page) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => PalScope(pal: pal, child: w!),
            home: Scaffold(body: page),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    for (final (name, pal) in [('light', Pal.lightPal), ('dark', Pal.dark)]) {
      testWidgets('shows hours per line, switches period and lists a line\'s events ($name)', (tester) async {
        app.s.events = [
          ev('A', at(12, 14, 9), at(12, 14, 15), title: 'Planning day'),
          ev('A', at(12, 7, 9), at(12, 7, 11)),
          ev('B', at(11, 20, 9), at(11, 20, 12), title: 'November focus'),
        ];
        await pumpPage(tester, pal, const LineStatsPage());
        expect(find.text('LINE STATS'), findsOneWidget);
        expect(find.text('Work'), findsOneWidget);
        expect(find.text('6 h'), findsOneWidget);
        expect(find.text('▲ 4 h'), findsOneWidget);
        expect(find.text('Focus'), findsNothing, reason: 'nothing on Focus this week or last');
        expect(
          find.bySemanticsLabel(RegExp(r'^Work, 6 hours, 100 percent, 1 trip, up 4 hours on last week')),
          findsOne,
        );

        await tester.tap(find.text('LAST MONTH'));
        await tester.pumpAndSettle();
        expect(find.text('Focus'), findsOneWidget);
        expect(find.text('3 h'), findsOneWidget);

        await tester.tap(find.text('THIS WEEK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Work'));
        await tester.pumpAndSettle();
        expect(find.text('WORK · THIS WEEK'), findsOneWidget);
        expect(find.text('Planning day'), findsOneWidget);
        await done(tester);
      });

      testWidgets('empty state when nothing is logged ($name)', (tester) async {
        await pumpPage(tester, pal, const LineStatsPage());
        expect(find.textContaining('Nothing on the board this week yet'), findsOneWidget);
        await done(tester);
      });
    }

    testWidgets('the Lines page opens it', (tester) async {
      app.s.events = [ev('A', at(12, 14, 9), at(12, 14, 11))];
      await pumpPage(tester, Pal.dark, const LinesView());
      expect(find.text('This week so far · 2 h'), findsOneWidget);
      await tester.tap(find.text('LINE STATS'));
      await tester.pumpAndSettle();
      expect(find.byType(LineStatsPage), findsOneWidget);
      await done(tester);
    });

    testWidgets('large text and reduced motion still lay out', (tester) async {
      app.s.events = [ev('A', at(12, 14, 9), at(12, 14, 15))];
      await tester.binding.setSurfaceSize(const Size(360, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2), disableAnimations: true),
              child: PalScope(pal: Pal.lightPal, child: w!),
            ),
            home: const Scaffold(body: LineStatsPage()),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('6 h'), findsOneWidget);
      await done(tester);
    });
  });
}
