// 2.10.0 #4: "Still going? · +30 min" on an event that just ended. One tap
// pushes its end 30 minutes (UNDO puts it back); a repeating event changes
// this occurrence only; read-only events never offer it.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/today.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 25 Nov 2026, 18:10 local.
  final t0 = DateTime(2026, 11, 25, 18, 10).millisecondsSinceEpoch;
  var clock = t0;
  late int Function() realNow;
  setUp(() {
    clock = t0;
    realNow = nowMs;
    nowMs = () => clock;
  });
  tearDown(() => nowMs = realNow);

  int at(int h, [int m = 0, int day = 25]) => DateTime(2026, 11, day, h, m).millisecondsSinceEpoch;

  AppState fresh(List<Event> events) => AppState(Alerts(), GoogleAuth())
    ..s.events = events
    ..s.tasks = []
    ..sel = '2026-11-25';

  Event gym({String id = 'gym', int? end, Repeat? repeat, String source = 'local'}) =>
      Event(id: id, title: 'Gym', cat: 'A', start: at(17), end: end ?? at(18), repeat: repeat, source: source);

  group('when it shows', () {
    test('in the 30 minutes after the end', () {
      final ev = gym();
      expect(offersStillGoing(ev, at(17, 30), readOnly: false), isFalse, reason: 'still on');
      expect(offersStillGoing(ev, at(18), readOnly: false), isFalse, reason: 'live until its last minute');
      expect(offersStillGoing(ev, at(18, 1), readOnly: false), isTrue);
      expect(offersStillGoing(ev, at(18, 30), readOnly: false), isTrue);
      expect(offersStillGoing(ev, at(18, 31), readOnly: false), isFalse, reason: 'gone by itself');
    });
    test('not on read-only or all-day events', () {
      expect(offersStillGoing(gym(), at(18, 10), readOnly: true), isFalse);
      final allDay = Event(id: 'd', title: 'Trip', cat: 'A', allDay: true, start: at(0), end: at(0, 0, 26));
      expect(offersStillGoing(allDay, at(0, 10, 26), readOnly: false), isFalse);
    });
    test('twice at most', () {
      final ev = gym()..extra['stillGoing'] = 1;
      expect(offersStillGoing(ev, at(18, 10), readOnly: false), isTrue);
      ev.extra['stillGoing'] = 2;
      expect(offersStillGoing(ev, at(18, 10), readOnly: false), isFalse);
    });
    test('a synced iCal event (read-only) never offers it', () {
      final app = fresh([gym(source: 'ical')])..s.settings.mode = 'ical';
      expect(app.canStillGo(app.s.events.single), isFalse);
      app.dispose();
    });
  });

  group('extending', () {
    test('the end moves 30 min; UNDO puts it back', () {
      final app = fresh([gym()]);
      app.stillGoing(app.s.events.single);
      final ev = app.s.events.single;
      expect(ev.end, at(18, 30));
      expect(ev.start, at(17));
      expect(stillGoingTimes(ev), 1);
      expect(app.toast!.text, 'Event extended');
      expect(app.toast!.action!.label, 'UNDO');
      expect(app.canStillGo(ev), isFalse, reason: 'live again');

      app.toast!.action!.fn();
      final back = app.s.events.single;
      expect(back.end, at(18));
      expect(stillGoingTimes(back), 0);
      app.dispose();
    });

    test('saves, and older files (no count) still load', () {
      final app = fresh([gym()]);
      app.stillGoing(app.s.events.single);
      final json = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
      final back = normalize(json).events.single;
      expect(back.end, at(18, 30));
      expect(stillGoingTimes(back), 1);

      (json['events'] as List).cast<Map<String, dynamic>>().single.remove('stillGoing');
      final old = normalize(json).events.single;
      expect(stillGoingTimes(old), 0);
      expect(old.end, at(18, 30));
      app.dispose();
    });

    test('twice, then it stops offering', () {
      final app = fresh([gym()]);
      app.stillGoing(app.s.events.single);
      clock = at(18, 40);
      expect(app.canStillGo(app.s.events.single), isTrue);
      app.stillGoing(app.s.events.single);
      expect(app.s.events.single.end, at(19));
      clock = at(19, 5);
      expect(app.canStillGo(app.s.events.single), isFalse, reason: 'an hour extra is enough');
      app.dispose();
    });

    test('a repeating event: this occurrence only', () {
      // Daily since Monday.
      final app = fresh([
        gym(repeat: Repeat('daily'))
          ..start = at(17, 0, 23)
          ..end = at(18, 0, 23),
      ]);
      final today = occurrences(app.s, at(0), at(0, 0, 26)).single;
      expect(today.seriesId, 'gym');
      expect(app.canStillGo(today), isTrue);
      app.stillGoing(today);

      final now = occurrences(app.s, at(0), at(0, 0, 26));
      expect(now, hasLength(1), reason: 'the occurrence became a one-off, not a second copy');
      expect(now.single.seriesId, isNull);
      expect(now.single.start, at(17));
      expect(now.single.end, at(18, 30));
      expect(now.single.repeat, isNull);

      final tomorrow = occurrences(app.s, at(0, 0, 26), at(0, 0, 27)).single;
      expect(tomorrow.seriesId, 'gym');
      expect(tomorrow.end - tomorrow.start, kHour, reason: 'the rest of the series keeps its times');
      final yesterday = occurrences(app.s, at(0, 0, 24), at(0)).single;
      expect(yesterday.end - yesterday.start, kHour);

      // UNDO: the series is whole again.
      app.toast!.action!.fn();
      expect(app.s.events, hasLength(1));
      expect(occurrences(app.s, at(0), at(0, 0, 26)).single.end, at(18));
      app.dispose();
    });
  });

  group('on screen', () {
    Future<void> pump(WidgetTester tester, AppState app, Widget view) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: view),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
    }

    Future<void> done(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    final chip = find.text('Still going? · +30 min');

    testWidgets('Today DAY: on the just-ended row; a tap makes it live again', (tester) async {
      final app = fresh([gym()]);
      await pump(tester, app, const TodayView());
      expect(find.text('Gym'), findsOneWidget, reason: 'just ended: out, not folded away');
      expect(chip, findsOneWidget);
      expect(find.text('LIVE'), findsNothing);
      await tester.tap(chip);
      await tester.pump(const Duration(seconds: 2));
      expect(app.s.events.single.end, at(18, 30));
      expect(chip, findsNothing);
      expect(find.text('LIVE'), findsOneWidget);
      await done(tester, app);
    });

    testWidgets('Today DAY: not before the end, and gone 30 min after', (tester) async {
      clock = at(17, 50);
      final app = fresh([gym()]);
      await pump(tester, app, const TodayView());
      expect(chip, findsNothing);
      await done(tester, app);

      clock = at(18, 31);
      final later = fresh([gym()]);
      await pump(tester, later, const TodayView());
      expect(chip, findsNothing);
      expect(find.text('1 ENDED'), findsOneWidget, reason: 'folded away with the rest');
      await done(tester, later);
    });

    testWidgets('Today WEEK: under the card', (tester) async {
      final app = fresh([gym()])..setTodayView('week');
      await pump(tester, app, const TodayView());
      expect(chip, findsOneWidget);
      expect(find.bySemanticsLabel('Still going? Add 30 minutes to Gym'), findsOneWidget);
      await tester.tap(chip);
      await tester.pump(const Duration(seconds: 2));
      expect(app.s.events.single.end, at(18, 30));
      await done(tester, app);
    });

    testWidgets('Board: on the row, with a TalkBack action; read-only events get none', (tester) async {
      final app = fresh([gym(), gym(id: 'ro', source: 'ical')..title = 'Lecture'])..s.settings.mode = 'ical';
      await pump(tester, app, const BoardView());
      expect(find.text('Gym'), findsOneWidget);
      expect(chip, findsOneWidget, reason: 'one chip: the read-only event has none');
      final row = tester.getSemantics(find.ancestor(of: find.text('Gym'), matching: find.byType(BoardRow)).first);
      expect(
        row.getSemanticsData().customSemanticsActionIds,
        isNotEmpty,
        reason: 'the chip is a row action for TalkBack',
      );
      await tester.tap(chip);
      await tester.pump(const Duration(seconds: 2));
      expect(app.s.events.firstWhere((e) => e.id == 'gym').end, at(18, 30));
      expect(app.s.events.firstWhere((e) => e.id == 'ro').end, at(18));
      await done(tester, app);
    });
  });
}
