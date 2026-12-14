// Calendar preferences: defaults, backup round-trip, week-start date math & views,
// 12/24-hour clock override, default event length + line in quick add and form.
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
import 'package:subwayboard/services/widget_bridge.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/form.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/settings_calendar.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';
import 'package:subwayboard/ui/widgets.dart';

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

  group('defaults & setters', () {
    testWidgets('calendar preferences start with current behaviour defaults', (tester) async {
      final app = fresh();
      expect(app.calendarPrefs.weekStart, DateTime.monday);
      expect(app.calendarPrefs.timeFormat, 'system');
      expect(app.calendarPrefs.defaultEventLength, 30);
      expect(app.calendarPrefs.defaultEventLine, app.s.lines.first.id);
      expect(app.use24h, isFalse);

      app.calendarPrefs.setDefaultEventLine('E');
      expect(app.calendarPrefs.defaultEventLine, 'E');
      // Deleting the chosen line falls back cleanly to the first remaining line.
      app.deleteLine('E');
      expect(app.calendarPrefs.defaultEventLine, app.s.lines.first.id);

      await disposeApp(tester, app);
    });
  });

  group('backup round-trip', () {
    testWidgets('new calendar preference keys survive backupJson -> readBackup -> restoreBackup', (tester) async {
      final app = fresh();
      app.calendarPrefs.setWeekStart(DateTime.sunday);
      app.calendarPrefs.setTimeFormat('24h');
      app.calendarPrefs.setDefaultEventLength(60);
      app.calendarPrefs.setDefaultEventLine('E');

      final jsonText = app.backupJson();
      final parsed = app.readBackup(jsonText);
      expect(parsed, isNotNull);

      final restored = fresh();
      restored.restoreBackup(parsed!.$1);
      expect(restored.calendarPrefs.weekStart, DateTime.sunday);
      expect(restored.calendarPrefs.timeFormat, '24h');
      expect(restored.calendarPrefs.defaultEventLength, 60);
      expect(restored.calendarPrefs.defaultEventLine, 'E');
      expect(restored.use24h, isTrue);

      // Widget snapshot also carries weekStart and timeFormat.
      final snap = jsonDecode(WidgetBridge.snapshot(restored.s)) as Map<String, dynamic>;
      expect(snap['weekStart'], DateTime.sunday);
      expect(snap['timeFormat'], '24h');
      expect(snap['use24h'], isTrue);

      // Old backups without extra keys load with defaults.
      final legacy = normalize({'events': <dynamic>[]});
      expect(weekStartFromSettings(legacy.settings), DateTime.monday);
      expect(timeFormatFromSettings(legacy.settings), 'system');
      expect(defaultEventLengthFromSettings(legacy.settings), 30);
      expect(defaultEventLineFromData(legacy), legacy.lines.first.id);

      await disposeApp(tester, app);
      await disposeApp(tester, restored);
    });
  });

  group('week-start date math', () {
    test('weekStartOf computes containing week across start days and year boundaries', () {
      // Wed 25 Nov 2026
      final wed = dms('2026-11-25');
      expect(dstr(weekStartOf(wed)), '2026-11-23');
      expect(dstr(weekStartOf(wed, DateTime.sunday)), '2026-11-22');
      expect(dstr(weekStartOf(wed, DateTime.saturday)), '2026-11-21');

      // Exact start day stays on itself
      expect(dstr(weekStartOf(dms('2026-11-23'))), '2026-11-23');
      expect(dstr(weekStartOf(dms('2026-11-22'), DateTime.sunday)), '2026-11-22');
      expect(dstr(weekStartOf(dms('2026-11-21'), DateTime.saturday)), '2026-11-21');

      // Year boundary: Fri 1 Jan 2027
      final jan1_27 = DateTime(2027, 1, 1, 23, 30).millisecondsSinceEpoch;
      expect(dstr(weekStartOf(jan1_27)), '2026-12-28');
      expect(dstr(weekStartOf(jan1_27, DateTime.sunday)), '2026-12-27');
      expect(dstr(weekStartOf(jan1_27, DateTime.saturday)), '2026-12-26');

      // Year boundary: Thu 1 Jan 2026
      final jan1_26 = dms('2026-01-01');
      expect(dstr(weekStartOf(jan1_26)), '2025-12-29');
      expect(dstr(weekStartOf(jan1_26, DateTime.sunday)), '2025-12-28');
      expect(dstr(weekStartOf(jan1_26, DateTime.saturday)), '2025-12-27');

      // Year boundary: Sun 3 Jan 2027 (end of Mon-start week, start of Sun-start week)
      final jan3_27 = dms('2027-01-03');
      expect(dstr(weekStartOf(jan3_27)), '2026-12-28');
      expect(dstr(weekStartOf(jan3_27, DateTime.sunday)), '2027-01-03');
      expect(dstr(weekStartOf(jan3_27, DateTime.saturday)), '2027-01-02');

      expect(weekdayInitials(), ['M', 'T', 'W', 'T', 'F', 'S', 'S']);
      expect(weekdayInitials(DateTime.sunday), ['S', 'M', 'T', 'W', 'T', 'F', 'S']);
      expect(weekdayInitials(DateTime.saturday), ['S', 'S', 'M', 'T', 'W', 'T', 'F']);
    });

    testWidgets('Board week/month, Today week, and pickDate honour weekStart', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = fresh()
        ..sel =
            '2026-11-25' // Wednesday
        ..calendarPrefs.setWeekStart(DateTime.sunday)
        ..setTodayView('week');

      // Today WEEK view starts on Sun Nov 22 -> Nov 22 – 28.
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Padding(padding: EdgeInsets.symmetric(horizontal: 18), child: TodayView()),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('NOV 22 – 28'), findsOneWidget);
      expect(find.text('SUN'), findsOneWidget);
      expect(find.text('NOV 22'), findsOneWidget);

      // Board WEEK view on Saturday start -> Sat Nov 21 – 27.
      app.calendarPrefs.setWeekStart(DateTime.saturday);
      app.setBoardView('week');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Padding(padding: EdgeInsets.symmetric(horizontal: 18), child: BoardView()),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('NOV 21 – 27'), findsOneWidget);
      expect(find.text('SAT'), findsOneWidget);
      expect(find.text('NOV 21'), findsOneWidget);

      // Board MONTH view grid follows Saturday start: Nov 7 (Sat) is col 0, Nov 1 (Sun) is col 1, Nov 2 (Mon) is col 2.
      app.setBoardView('month');
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getCenter(find.text('7')).dx, lessThan(tester.getCenter(find.text('1')).dx));
      expect(tester.getCenter(find.text('1')).dx, lessThan(tester.getCenter(find.text('2')).dx));

      // pickDate dialog respects weekStart (Saturday -> first weekday header in calendar is 'S').
      late BuildContext ctx;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      );
      unawaited(pickDate(ctx, DateTime(2026, 11, 25)));
      await tester.pumpAndSettle();
      // In Saturday-first CalendarDatePicker, Nov 1 2026 (Sunday) is column 1 (second column), Nov 2 (Monday) is column 2.
      final nov1X = tester.getCenter(find.text('1').last).dx;
      final nov2X = tester.getCenter(find.text('2').last).dx;
      final nov7X = tester.getCenter(find.text('7').last).dx; // Saturday -> column 0
      expect(nov7X, lessThan(nov1X));
      expect(nov1X, lessThan(nov2X));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await disposeApp(tester, app);
    });
  });

  group('12/24h override', () {
    testWidgets('app.use24h honours 12h and 24h overrides over system format', (tester) async {
      final app = fresh();
      // System = 12h
      app.use24h = false;
      expect(app.use24h, isFalse);
      app.calendarPrefs.setTimeFormat('24h');
      expect(app.use24h, isTrue);
      app.calendarPrefs.setTimeFormat('12h');
      expect(app.use24h, isFalse);

      // System = 24h
      app.use24h = true;
      app.calendarPrefs.setTimeFormat('system');
      expect(app.use24h, isTrue);
      app.calendarPrefs.setTimeFormat('12h');
      expect(app.use24h, isFalse);
      app.calendarPrefs.setTimeFormat('24h');
      expect(app.use24h, isTrue);

      final sampleMs = DateTime(2026, 11, 25, 17, 5).millisecondsSinceEpoch;
      expect(fmtT(sampleMs, use24h: app.use24h), '17:05');
      app.calendarPrefs.setTimeFormat('12h');
      expect(fmtT(sampleMs, use24h: app.use24h), '5:05 PM');

      await disposeApp(tester, app);
    });
  });

  group('default length & line in quick add and form', () {
    test('quick.dart helpers apply defaults when input omits duration and line', () {
      final s = AppData();
      s.settings.extra['defaultEventLength'] = 90;
      s.settings.extra['defaultEventLine'] = 'E';

      final plain = parseQuick('Catch up tomorrow 4pm', QMode.event, s, s.money, now: t0);
      expect(quickEventDur(plain, s), 90);
      expect(quickEventLine(plain, s), 'E');

      // Explicit duration and #line / keyword still override defaults.
      final explicit = parseQuick('Meet client tomorrow 4pm for 45m #focus', QMode.event, s, s.money, now: t0);
      expect(quickEventDur(explicit, s), 45);
      expect(quickEventLine(explicit, s), 'B');
    });

    testWidgets('quick add sheet and EventForm apply default length and default line', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = fresh()
        ..calendarPrefs.setDefaultEventLength(60)
        ..calendarPrefs.setDefaultEventLine('E');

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
      await tester.enterText(find.byType(TextField).first, 'Dentist checkup tomorrow 3pm');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ADD TO BOARD')); // the sheet scrolls in the test's 600-high view
      await tester.tap(find.text('ADD TO BOARD'));
      await tester.pumpAndSettle();

      expect(app.s.events, hasLength(1));
      final ev = app.s.events.single;
      expect(ev.end - ev.start, 60 * kMin);
      expect(ev.cat, 'E');

      // EventForm also uses default length and default line for a new event.
      app.openForm(null);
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
      expect(find.textContaining(' · 1 hr'), findsOneWidget); // the Ends chip: end time · length
      expect(find.text('Health'), findsOneWidget);

      await disposeApp(tester, app);
    });

    testWidgets('Calendar settings page edits all 4 new preferences without overflow at 1.5x text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = fresh();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: PalScope(pal: Pal.lightPal, child: w!),
            ),
            home: const CalendarSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Week starts on'), findsOneWidget);
      expect(find.text('Time format'), findsOneWidget);
      expect(find.text('Default event length'), findsOneWidget);
      expect(find.text('Default line'), findsOneWidget);

      await tester.tap(find.text('Week starts on'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sunday').last);
      await tester.pumpAndSettle();
      expect(app.calendarPrefs.weekStart, DateTime.sunday);

      await tester.tap(find.text('Time format'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('24-hour').last);
      await tester.pumpAndSettle();
      expect(app.calendarPrefs.timeFormat, '24h');
      expect(app.use24h, isTrue);

      await tester.tap(find.text('Default event length'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('45 min').last);
      await tester.pumpAndSettle();
      expect(app.calendarPrefs.defaultEventLength, 45);

      await tester.tap(find.text('Default line'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Health').last);
      await tester.pumpAndSettle();
      expect(app.calendarPrefs.defaultEventLine, 'E');

      await disposeApp(tester, app);
    });
  });
}
