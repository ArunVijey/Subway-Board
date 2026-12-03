// 2.10.0 #5: an overdue task's one-tap reschedule, "Tomorrow" and "This
// weekend", under its meta line. The time of day stays; UNDO puts it back.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 25 Nov 2026, 10:00 local.
  final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  int on(int y, int m, int d) => DateTime(y, m, d, 10).millisecondsSinceEpoch;

  group('the dates', () {
    test('tomorrow, across a month and a year', () {
      expect(tomorrowDue(on(2026, 11, 25)), '2026-11-26');
      expect(tomorrowDue(on(2026, 11, 30)), '2026-12-01');
      expect(tomorrowDue(on(2026, 12, 31)), '2027-01-01');
      expect(tomorrowDue(DateTime(2026, 11, 25, 23, 59).millisecondsSinceEpoch), '2026-11-26');
    });
    test('this weekend: the coming Saturday, every weekday', () {
      // Mon 23 … Fri 27 Nov 2026 → Sat 28.
      for (var d = 23; d <= 27; d++) {
        expect(weekendDue(on(2026, 11, d)), '2026-11-28', reason: 'Nov $d');
      }
    });
    test('on a Saturday or Sunday: the next Saturday', () {
      expect(weekendDue(on(2026, 11, 28)), '2026-12-05');
      expect(weekendDue(on(2026, 11, 29)), '2026-12-05');
    });
    test('across a month and a year', () {
      expect(weekendDue(on(2026, 12, 30)), '2027-01-02');
      expect(weekendDue(on(2026, 12, 27)), '2027-01-02', reason: 'a Sunday at the year end');
      expect(weekendDue(on(2027, 1, 29)), '2027-01-30');
      expect(weekendDue(on(2027, 2, 27)), '2027-03-06', reason: 'a Saturday at the month end');
    });
  });

  group('moving', () {
    AppState fresh(List<Task> tasks) => AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = tasks;

    test('the time of day stays; UNDO puts the day back', () {
      final app = fresh([Task(id: 'hw', title: 'Submit HW', cat: 'A', due: '2026-11-23', time: 17 * 60)]);
      app.moveTask('hw', tomorrowDue(nowMs()));
      final t = app.s.tasks.single;
      expect(t.due, '2026-11-26');
      expect(t.time, 17 * 60);
      expect(app.toast!.text, 'Moved to tomorrow');
      app.toast!.action!.fn();
      expect(app.s.tasks.single.due, '2026-11-23');
      app.dispose();
    });

    test('a repeating task moves this occurrence only', () {
      final app = fresh([Task(id: 'gym', title: 'Gym', cat: 'A', due: '2026-11-24', repeat: 'daily')]);
      app.moveTask('gym', weekendDue(nowMs()));
      expect(app.s.tasks, hasLength(1), reason: 'no copies, nothing ticked');
      final t = app.s.tasks.single;
      expect(t.due, '2026-11-28');
      expect(t.repeat, 'daily');
      expect(t.done, isFalse);
      app.dispose();
    });

    test('its board slot moves with it', () {
      final app = fresh([]);
      final t = Task(id: 'call', title: 'Call bank', cat: 'A', due: '2026-11-24', time: 9 * 60);
      app.addLinked(task: t, event: app.eventFromTask(t));
      app.moveTask('call', '2026-11-26');
      final ev = app.s.events.single;
      expect(ev.start, DateTime(2026, 11, 26, 9).millisecondsSinceEpoch);
      app.dispose();
    });
  });

  group('on screen', () {
    AppState fresh() => AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [
        Task(id: 'late', title: 'Submit HW', cat: 'A', due: '2026-11-23', time: 17 * 60),
        Task(id: 'soon', title: 'Buy milk', cat: 'A', due: '2026-11-25'),
      ]
      ..sel = '2026-11-25';

    Future<void> pump(WidgetTester tester, AppState app, Widget view) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Scaffold(body: view),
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

    testWidgets('only the overdue row has them, and a tap moves it', (tester) async {
      final app = fresh();
      await pump(tester, app, const TodayView());
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('This weekend'), findsOneWidget);
      expect(find.byKey(const ValueKey('to-tomorrow-late')), findsOneWidget);
      expect(find.byKey(const ValueKey('to-tomorrow-soon')), findsNothing, reason: 'due today, not overdue');
      expect(find.bySemanticsLabel('Move Submit HW to tomorrow'), findsOneWidget);
      expect(find.bySemanticsLabel('Move Submit HW to Sat, Nov 28'), findsOneWidget);

      await tester.tap(find.text('This weekend'));
      await tester.pump(const Duration(seconds: 2));
      final t = app.taskById('late')!;
      expect(t.due, '2026-11-28');
      expect(t.time, 17 * 60);
      expect(app.toast!.text, 'Moved to Sat, Nov 28');
      expect(find.text('This weekend'), findsNothing, reason: 'no longer overdue');

      app.toast!.action!.fn();
      await tester.pump(const Duration(seconds: 2));
      expect(app.taskById('late')!.due, '2026-11-23');
      await tester.tap(find.text('Tomorrow'));
      await tester.pump(const Duration(seconds: 2));
      expect(app.taskById('late')!.due, '2026-11-26');
      expect(app.toast!.text, 'Moved to tomorrow');
      await done(tester, app);
    });

    testWidgets('not on done tasks or in compact lists (search, bills)', (tester) async {
      final app = fresh();
      final late = app.taskById('late')!;
      await pump(tester, app, TaskRow(task: late));
      expect(find.text('Tomorrow'), findsNothing, reason: 'no swipe: a compact list');
      await done(tester, app);

      final app2 = fresh();
      app2.taskById('late')!
        ..done = true
        ..doneAt = nowMs();
      await pump(tester, app2, TaskRow(task: app2.taskById('late')!, swipe: true));
      expect(find.text('Tomorrow'), findsNothing, reason: 'done');
      await done(tester, app2);
    });

    testWidgets('the row still opens and still swipes', (tester) async {
      // The swipe waits for its haptic, which the test binding never answers.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final app = fresh();
      await pump(tester, app, ListView(children: [TaskRow(task: app.taskById('late')!, swipe: true)]));
      // Swipe left: tomorrow, as before.
      await tester.drag(find.text('Submit HW'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(app.taskById('late')!.due, '2026-11-26');
      await done(tester, app);

      final app2 = fresh();
      await pump(tester, app2, ListView(children: [TaskRow(task: app2.taskById('late')!, swipe: true)]));
      // Swipe right: done.
      await tester.drag(find.text('Submit HW'), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(app2.taskById('late')!.done, isTrue);
      await done(tester, app2);

      final app3 = fresh();
      await pump(tester, app3, const TodayView());
      await tester.tap(find.text('Submit HW'));
      await tester.pumpAndSettle();
      expect(find.text('Submit HW'), findsWidgets);
      expect(find.byType(TextField), findsWidgets, reason: 'the task editor opened');
      await done(tester, app3);
    });
  });
}
