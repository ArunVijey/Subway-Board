// 2.10.0 #2: typed time ranges in quick add ("gym 6-7pm"): the start and the
// length, am/pm read from the other side, overnight, and no false matches.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 25 Nov 2026, 10:00 local.
  final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  final data = AppData();
  Quick p(String s, {QMode mode = QMode.event, Set<QKind> ignore = const {}}) =>
      parseQuick(s, mode, data, data.money, ignore: ignore, now: t0);

  /// The range read from [s] as (start, length) in minutes, or null.
  (int?, int?) range(String s, {QMode mode = QMode.event}) {
    final q = p(s, mode: mode);
    return (q.time, q.dur);
  }

  int h(int hour, [int min = 0]) => hour * 60 + min;

  group('forms', () {
    test('6-7pm', () => expect(range('gym 6-7pm'), (h(18), 60)));
    test('6pm-7pm', () => expect(range('gym 6pm-7pm'), (h(18), 60)));
    test('6 - 7:30 pm', () => expect(range('gym 6 - 7:30 pm'), (h(18), 90)));
    test('9am-1pm', () => expect(range('workshop 9am-1pm'), (h(9), 240)));
    test('18:00-19:30', () => expect(range('swim 18:00-19:30'), (h(18), 90)));
    test('en and em dashes', () {
      expect(range('class 9–11am'), (h(9), 120));
      expect(range('class 9—11am'), (h(9), 120));
      expect(range('class 9:00–11:00'), (h(9), 120));
    });
    test('from 6 to 8pm', () {
      expect(range('party from 6 to 8pm'), (h(18), 120));
      expect(range('party from 6pm till 8pm'), (h(18), 120));
      expect(range('party from 6pm-8pm'), (h(18), 120));
    });
    test('a.m. / p.m. and dotted minutes', () {
      expect(range('call 10.30am-11.15am'), (h(10, 30), 45));
      expect(range('call 6 p.m.-7 p.m.'), (h(18), 60));
    });
    test('the range words leave the title', () {
      expect(p('Gym 6-7pm tomorrow').title, 'Gym');
      expect(p('Party from 6 to 8pm').title, 'Party');
      expect(p('Gym tomorrow 6-7pm').due, '2026-11-26');
    });
    test('a length typed as well wins, and leaves the title', () {
      final q = p('gym 6-7pm for 2h');
      expect((q.time, q.dur), (h(18), 120));
      expect(q.title, 'gym');
      expect(q.tokens.where((t) => t.kind == QKind.dur).single.text, 'for 2h');
      expect(q.tokens.where((t) => t.kind == QKind.time).single.text, '6-7pm');
      final m = p('standup 9:30-10 15 min');
      expect((m.time, m.dur), (h(9, 30), 15));
      expect(m.title, 'standup');
      final t = p('study 6-7pm for 90 min', mode: QMode.task);
      expect((t.time, t.dur), (h(18), 90));
      expect(t.title, 'study');
    });
    test('no length typed: the range gives it, as before', () {
      final q = p('gym 6-7:30pm for real');
      expect((q.time, q.dur), (h(18), 90));
      expect(q.title, 'gym for real');
    });
  });

  group('am/pm from the other side', () {
    test('the start takes the end\'s half', () {
      expect(range('gym 6-7pm'), (h(18), 60));
      expect(range('run 6-7am'), (h(6), 60));
      expect(range('meet 9-11pm'), (h(21), 120));
    });
    test('unless that puts the start after the end', () {
      expect(range('lunch 11-1pm'), (h(11), 120));
      expect(range('brunch 11:30-12:30pm'), (h(11, 30), 60));
    });
    test('an end without am/pm takes the start\'s half', () {
      expect(range('gym 6pm-7'), (h(18), 60));
      expect(range('lunch 11am-1'), (h(11), 120));
    });
    test('neither side: "from" reads like "at" (before 8 is the evening); a colon reads as written', () {
      expect(range('dinner from 6 to 8'), (h(18), 120));
      expect(range('lab from 9 to 11'), (h(9), 120));
      expect(range('lab from 10 to 2'), (h(10), 240));
      expect(range('work 9:00-5:00'), (h(9), 480));
      expect(range('call 12:30-1:30'), (h(12, 30), 60));
    });
  });

  group('overnight', () {
    test('an end at or before the start is the next day', () {
      expect(range('party 10pm-2am'), (h(22), 240));
      expect(range('shift 22:00-06:00'), (h(22), 480));
      expect(range('party 10-2am'), (h(22), 240));
      expect(range('watch 11:30pm-12:15am'), (h(23, 30), 45));
    });
  });

  group('no false matches', () {
    for (final s in [
      'Invite 5-6 people',
      'Trip 2-3 days',
      'Match ended 3-1',
      'Call 98400-12345',
      'Call 044-2345',
      'Budget 250-300',
      'Read chapters 6-7',
      'Score 10-12',
      'Gym 6-7',
    ]) {
      test(s, () {
        final q = p(s);
        expect(q.time, isNull, reason: s);
        expect(q.dur, isNull, reason: s);
        expect(q.title, s, reason: 'the words stay in the title');
      });
    }
    test('not a time of day', () {
      expect(p('Gym 6-13pm').dur, isNull);
      expect(p('Gym 25:00-26:00').dur, isNull);
      expect(p('Gym 6:75-7pm').dur, isNull);
      expect(p('Gym 6pm-6pm').dur, isNull);
    });
    test('money mode reads no ranges', () {
      final q = p('Dinner 6-7pm 450', mode: QMode.spend);
      expect(q.time, isNull);
      expect(q.amount, 45000);
    });
    test('a single time still reads as before', () {
      expect(range('Gym 6pm'), (h(18), null));
      expect(range('Gym 6pm for 2h'), (h(18), 120));
      expect(range('Call at 5'), (h(17), null));
    });
  });

  group('dropping', () {
    test('both words are tokens', () {
      final q = p('gym 6-7pm');
      expect(q.tokens.where((t) => t.kind == QKind.time).single.text, '6-7pm');
      expect(q.tokens.where((t) => t.kind == QKind.dur).single.text, '6-7pm');
    });
    test('dropping the length keeps the start', () {
      final q = p('gym 6-7pm', ignore: {QKind.dur});
      expect(q.time, h(18));
      expect(q.dur, isNull);
      expect(q.title, 'gym');
    });
    test('dropping the time keeps the length', () {
      final q = p('gym 6-7pm', ignore: {QKind.time});
      expect(q.time, isNull);
      expect(q.dur, 60);
      expect(q.title, 'gym');
    });
    test('dropping both puts the words back in the title', () {
      final q = p('gym 6-7pm', ignore: {QKind.time, QKind.dur});
      expect(q.time, isNull);
      expect(q.dur, isNull);
      expect(q.title, 'gym 6-7pm');
    });
  });

  group('task mode', () {
    test('a range fills the time and the slot length', () {
      final q = p('gym 6-7:30pm', mode: QMode.task);
      expect(q.time, h(18));
      expect(q.dur, 90);
      expect(q.title, 'gym');
    });
  });

  group('the sheet', () {
    AppState fresh() => AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];

    Future<void> disposeApp(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    Future<void> openSheet(WidgetTester tester, AppState app, QMode mode) async {
      await tester.binding.setSurfaceSize(const Size(412, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late BuildContext ctx;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Scaffold(
                body: Builder(
                  builder: (c) {
                    ctx = c;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      unawaited(openQuickAdd(ctx, mode: mode));
      await tester.pumpAndSettle();
    }

    Future<void> add(WidgetTester tester, String cta) async {
      await tester.ensureVisible(find.textContaining(cta));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(cta));
      await tester.pumpAndSettle();
    }

    testWidgets('EVENT: gym 6-7pm fills start and length', (tester) async {
      final app = fresh();
      await openSheet(tester, app, QMode.event);
      await tester.enterText(find.byType(TextField).first, 'gym tomorrow 6-7pm');
      await tester.pumpAndSettle();
      expect(find.text('1 hr'), findsOneWidget, reason: 'the Length tool shows it');
      await add(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.title, 'gym');
      expect(ev.start, DateTime(2026, 11, 26, 18).millisecondsSinceEpoch);
      expect(ev.end - ev.start, 60 * kMin);
      await disposeApp(tester, app);
    });

    testWidgets('EVENT: the Length ✕ drops the length and keeps the start', (tester) async {
      final app = fresh();
      await openSheet(tester, app, QMode.event);
      await tester.enterText(find.byType(TextField).first, 'gym tomorrow 6-8pm');
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('^Clear 2 hr')));
      await tester.pumpAndSettle();
      await add(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.title, 'gym');
      expect(ev.start, DateTime(2026, 11, 26, 18).millisecondsSinceEpoch);
      expect(ev.end - ev.start, app.calendarPrefs.defaultEventLength * kMin);
      await disposeApp(tester, app);
    });

    testWidgets('TASK: gym 6-7:30pm is a task at 6 PM with a 90 min board slot', (tester) async {
      final app = fresh();
      await openSheet(tester, app, QMode.task);
      await tester.enterText(find.byType(TextField).first, 'gym tomorrow 6-7:30pm');
      await tester.pumpAndSettle();
      expect(find.text('Calendar · 6:00–7:30 PM'), findsOneWidget);
      await add(tester, 'ADD TASK + EVENT');
      final t = app.s.tasks.single;
      expect(t.time, h(18));
      expect(t.due, '2026-11-26');
      final ev = app.s.events.single;
      expect(ev.task, t.id);
      expect(ev.end - ev.start, 90 * kMin);
      await disposeApp(tester, app);
    });
  });
}
