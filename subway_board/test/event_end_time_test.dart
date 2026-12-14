// 2.10.0 #1: an event's end time. The form's Ends row (end time and length,
// overnight, the start moving the end with it) and quick add's longer
// lengths and Custom… end time.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/form.dart';
import 'package:subwayboard/ui/form_rows.dart';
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

  AppState fresh() => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = [];

  Future<void> disposeApp(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> showForm(WidgetTester tester, AppState app, {double width = 412}) async {
    await tester.binding.setSurfaceSize(Size(width, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(body: EventForm()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Sets the open time picker to [h]:[m] [pm] by typing it, then OK.
  Future<void> typeTime(WidgetTester tester, int h, int m, {required bool pm}) async {
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(of: find.byType(Dialog), matching: find.byType(TextField));
    await tester.enterText(fields.at(0), '$h');
    await tester.enterText(fields.at(1), m.toString().padLeft(2, '0'));
    await tester.tap(find.text(pm ? 'PM' : 'AM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  /// Taps [text], scrolled into view first (option sheets run long).
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  int at(int h, [int m = 0, int day = 25]) => DateTime(2026, 11, day, h, m).millisecondsSinceEpoch;

  group('length from an end time', () {
    test('an end after the start is the time between', () {
      expect(lengthToEnd(18 * 60, 21 * 60 + 30), 210);
      expect(lengthToEnd(9 * 60, 9 * 60 + 15), 15);
    });
    test('an end at or before the start is the next day (overnight)', () {
      expect(lengthToEnd(18 * 60, 60), 7 * 60);
      expect(lengthToEnd(22 * 60, 2 * 60), 4 * 60);
      expect(lengthToEnd(23 * 60 + 45, 0), 15);
    });
    test('the same time is a full day: 24 hr is the cap, never more', () {
      expect(lengthToEnd(9 * 60, 9 * 60), kMaxEventMin);
      for (var s = 0; s < 24 * 60; s += 37) {
        for (var e = 0; e < 24 * 60; e += 41) {
          final len = lengthToEnd(s, e);
          expect(len, inInclusiveRange(1, kMaxEventMin));
        }
      }
    });
    test('the Ends chip says the end time and the length', () {
      expect(endsLabel(at(18), 210), '9:30 PM · 3 hr 30 min');
      expect(endsLabel(at(18), 7 * 60), '1:00 AM tomorrow · 7 hr');
      expect(endsLabel(at(23), 60), '12:00 AM tomorrow · 1 hr');
      expect(endsLabel(at(9), 30), '9:30 AM · 30 min');
      expect(endsLabel(at(18), 7 * 60, use24h: true), '01:00 tomorrow · 7 hr');
      // An old event longer than a day (made before the cap) still reads right.
      expect(endsLabel(at(9), 30 * 60), '3:00 PM tomorrow · 30 hr');
      expect(endsLabel(at(9), 50 * 60), '11:00 AM Fri · 50 hr');
    });
  });

  group('event form: Ends row', () {
    testWidgets('end after start, start moves the end, overnight; saves and reloads exactly', (tester) async {
      final app = fresh()..sel = '2026-11-25';
      app.openForm(null);
      await showForm(tester, app);
      expect(find.text('Duration'), findsNothing);
      expect(find.text('Ends'), findsOneWidget);
      expect(find.text('10:30 AM · 30 min'), findsOneWidget);

      // A later end: the length follows.
      await tester.tap(find.text('10:30 AM · 30 min'));
      await tester.pumpAndSettle();
      expect(find.text('ENDS'), findsOneWidget, reason: 'the picker says which time it sets');
      await typeTime(tester, 1, 30, pm: true);
      expect(find.text('1:30 PM · 3 hr 30 min'), findsOneWidget);

      // Moving the start keeps the length, so the end moves with it.
      await tester.tap(find.text('10:00 AM'));
      await tester.pumpAndSettle();
      await typeTime(tester, 6, 0, pm: true);
      expect(find.text('9:30 PM · 3 hr 30 min'), findsOneWidget);

      // An end before the start: the next day.
      await tester.tap(find.text('9:30 PM · 3 hr 30 min'));
      await tester.pumpAndSettle();
      await typeTime(tester, 1, 0, pm: false);
      expect(find.text('1:00 AM tomorrow · 7 hr'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Night shoot');
      await tapText(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.start, at(18));
      expect(ev.end, at(1, 0, 26));

      // Back from storage exactly as saved.
      final back = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>).events.single;
      expect(back.start, ev.start);
      expect(back.end, ev.end);
      expect(back.allDay, isFalse);
      await disposeApp(tester, app);
    });

    testWidgets('the hint stays on one line, even beside an overnight end on a narrow phone', (tester) async {
      final ev = Event(
        id: 'late',
        title: 'Night shift',
        cat: 'A',
        start: DateTime(2026, 11, 25, 18).millisecondsSinceEpoch,
        end: DateTime(2026, 11, 26, 7).millisecondsSinceEpoch,
      );
      final app = fresh()..s.events = [ev];
      app.openForm(ev);
      await showForm(tester, app, width: 360);
      expect(find.text('7:00 AM tomorrow · 13 hr'), findsOneWidget);
      final hint = find.text('Quick lengths');
      final line = tester.widget<Text>(hint).style!.fontSize! * 1.4;
      expect(tester.getSize(hint).height, lessThan(line * 1.5), reason: 'one line');
      expect(tester.takeException(), isNull);
      await disposeApp(tester, app);
    });

    testWidgets('a long overnight end gets room to show whole on a 412 dp phone', (tester) async {
      final ev = Event(
        id: 'late',
        title: 'Dinner',
        cat: 'A',
        start: DateTime(2026, 11, 25, 23, 25).millisecondsSinceEpoch,
        end: DateTime(2026, 11, 26, 0, 45).millisecondsSinceEpoch,
      );
      final app = fresh()..s.events = [ev];
      app.openForm(ev);
      // The chip's usual cap reads the screen from MediaQuery, which the
      // surface size alone leaves at 800 dp.
      tester.view
        ..physicalSize = const Size(412 * 3, 1800 * 3)
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await showForm(tester, app);
      final chip = find.text('12:45 AM tomorrow · 1 hr 20 min');
      expect(chip, findsOneWidget);
      // The test font is far wider than the app's, so check the room the
      // chip gets (the real text needs about 250 dp; checked on the emulator).
      final room = tester.getSize(find.ancestor(of: chip, matching: find.byType(FormChip))).width;
      expect(room, greaterThan(260), reason: 'the chip takes 4/5 of the row, past its usual 55 % cap');
      await disposeApp(tester, app);
    });

    testWidgets('changing the end changes the length; held: a quick length up to 8 hr', (tester) async {
      final app = fresh()..sel = '2026-11-25';
      app.openForm(null);
      await showForm(tester, app);
      expect(find.text('Quick lengths'), findsOneWidget);

      await tester.longPress(find.text('10:30 AM · 30 min'));
      await tester.pumpAndSettle();
      for (final l in ['15 min', '4 hr', '5 hr', '6 hr', '8 hr']) {
        expect(find.text(l), findsOneWidget);
      }
      await tapText(tester, '8 hr');
      expect(find.text('6:00 PM · 8 hr'), findsOneWidget);

      await tester.tap(find.text('6:00 PM · 8 hr'));
      await tester.pumpAndSettle();
      await typeTime(tester, 11, 15, pm: false);
      expect(find.text('11:15 AM · 1 hr 15 min'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Workshop');
      await tapText(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.end - ev.start, 75 * kMin);
      await disposeApp(tester, app);
    });

    testWidgets('"Quick lengths" under Ends: the visible twin of the hold, a 48 dp link', (tester) async {
      final app = fresh()..sel = '2026-11-25';
      app.openForm(null);
      await showForm(tester, app);
      final link = find.text('Quick lengths');
      expect(find.ancestor(of: link, matching: find.byType(GestureDetector)), findsWidgets);
      final box = find.ancestor(of: link, matching: find.byType(ConstrainedBox)).first;
      expect(tester.getSize(box).height, greaterThanOrEqualTo(48));
      await tester.tap(link);
      await tester.pumpAndSettle();
      await tapText(tester, '2 hr');
      expect(find.text('12:00 PM · 2 hr'), findsOneWidget);
      await disposeApp(tester, app);
    });

    testWidgets('an old event longer than 4 hr opens, shows and saves its length unchanged', (tester) async {
      final app = fresh();
      app.s.events = [
        Event(id: 'long', title: 'Hackathon', cat: app.s.lines.first.id, start: at(9), end: at(15)),
        Event(id: 'longer', title: 'Fest', cat: app.s.lines.first.id, start: at(9), end: at(9) + 20 * kHour),
      ];
      app.openForm(app.s.events.first);
      await showForm(tester, app);
      expect(find.text('3:00 PM · 6 hr'), findsOneWidget);
      await tester.tap(find.text('SAVE CHANGES'));
      await tester.pumpAndSettle();
      expect(app.s.events.first.end - app.s.events.first.start, 6 * kHour);

      app.openForm(app.s.events.last);
      await tester.pumpWidget(const SizedBox());
      await showForm(tester, app);
      expect(find.text('5:00 AM tomorrow · 20 hr'), findsOneWidget);
      await disposeApp(tester, app);
    });

    testWidgets('a read-only event shows the row with no tap action', (tester) async {
      final app = fresh()..s.settings.mode = 'ical';
      app.s.events = [
        Event(id: 'ro', title: 'Lecture', cat: app.s.lines.first.id, source: 'ical', start: at(14), end: at(16)),
      ];
      app.openForm(app.s.events.single);
      await showForm(tester, app);
      expect(find.text('4:00 PM · 2 hr'), findsOneWidget);
      expect(find.text('Quick lengths'), findsNothing);
      await tester.tap(find.text('4:00 PM · 2 hr'));
      await tester.pumpAndSettle();
      expect(find.text('ENDS'), findsNothing);
      await disposeApp(tester, app);
    });

    testWidgets('all-day events keep the Lasts day picker', (tester) async {
      final app = fresh();
      app.s.events = [
        Event(id: 'ad', title: 'Trip', cat: app.s.lines.first.id, allDay: true, start: at(0), end: at(0, 0, 28)),
      ];
      app.openForm(app.s.events.single);
      await showForm(tester, app);
      expect(find.text('Lasts'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('Ends'), findsNothing);
      await disposeApp(tester, app);
    });
  });

  group('quick add: Length', () {
    Future<void> openSheet(WidgetTester tester, AppState app) async {
      await tester.binding.setSurfaceSize(const Size(412, 2600));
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
      unawaited(openQuickAdd(ctx, mode: QMode.event));
      await tester.pumpAndSettle();
    }

    testWidgets('5, 6 and 8 hr, then Custom… last', (tester) async {
      final app = fresh();
      await openSheet(tester, app);
      await tester.enterText(find.byType(TextField).first, 'Hike tomorrow 6am');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Length'));
      await tester.pumpAndSettle();
      final labels = [for (final w in tester.widgetList<Text>(find.byType(Text))) ?w.data]
          .where((t) => t.endsWith('hr') || t.endsWith('min') || t == 'Custom…')
          .toList();
      expect(labels.sublist(labels.length - 4), ['5 hr', '6 hr', '8 hr', 'Custom…']);
      await tapText(tester, '8 hr');
      await tapText(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.start, at(6, 0, 26));
      expect(ev.end - ev.start, 8 * kHour);
      await disposeApp(tester, app);
    });

    testWidgets('Custom… picks an end time from the start; overnight counts', (tester) async {
      final app = fresh();
      await openSheet(tester, app);
      await tester.enterText(find.byType(TextField).first, 'Gym tomorrow 6pm');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Length'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Custom…');
      expect(find.text('ENDS'), findsOneWidget);
      await typeTime(tester, 9, 30, pm: true);
      expect(find.text('3 hr 30 min'), findsOneWidget, reason: 'the Length tool shows the new length');

      // Again, past midnight: the next day.
      await tester.tap(find.text('3 hr 30 min'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Custom…');
      await typeTime(tester, 1, 0, pm: false);
      expect(find.text('7 hr'), findsOneWidget);

      await tapText(tester, 'ADD TO BOARD');
      final ev = app.s.events.single;
      expect(ev.start, at(18, 0, 26));
      expect(ev.end, at(1, 0, 27));
      await disposeApp(tester, app);
    });

    test('typed lengths still read up to 24 hr', () {
      final s = AppData();
      int? dur(String text) => parseQuick(text, QMode.event, s, s.money, now: t0).dur;
      expect(dur('Shift tomorrow 9am 6h'), 360);
      expect(dur('Drive for 2h 30m'), 150);
      expect(dur('Flight 8h'), 480);
      expect(dur('Fest 24h'), 24 * 60);
      expect(dur('Fest 25h'), isNull);
    });
  });
}
