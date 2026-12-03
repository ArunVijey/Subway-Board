// 2.10.0 #5: an overdue task's one-tap reschedule, "Tomorrow" and "This
// weekend", under its meta line. The time of day stays; UNDO puts it back.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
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
    test('Monday to Thursday: this weekend, the coming Saturday', () {
      // Mon 23 … Thu 26 Nov 2026 → Sat 28.
      for (var d = 23; d <= 26; d++) {
        expect(laterChoice(on(2026, 11, d)), (label: 'This weekend', due: '2026-11-28'), reason: 'Nov $d');
      }
    });
    test('never the same day as Tomorrow', () {
      // Fri 27: tomorrow is Saturday, so Sunday. Sat 28: tomorrow is
      // Sunday, so next week (Monday). Sun 29: next weekend.
      expect(laterChoice(on(2026, 11, 27)), (label: 'Sunday', due: '2026-11-29'));
      expect(laterChoice(on(2026, 11, 28)), (label: 'Next week', due: '2026-11-30'));
      expect(laterChoice(on(2026, 11, 29)), (label: 'Next weekend', due: '2026-12-05'));
      for (var d = 23; d <= 29; d++) {
        expect(laterChoice(on(2026, 11, d)).due, isNot(tomorrowDue(on(2026, 11, d))), reason: 'Nov $d');
      }
    });
    test('across a month and a year', () {
      expect(laterChoice(on(2026, 12, 30)).due, '2027-01-02');
      expect(laterChoice(on(2026, 12, 27)).due, '2027-01-02', reason: 'a Sunday at the year end');
      expect(laterChoice(on(2027, 1, 29)).due, '2027-01-31', reason: 'a Friday: Sunday');
      expect(laterChoice(on(2027, 2, 27)).due, '2027-03-01', reason: 'a Saturday at the month end: Monday');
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
      app.moveTask('gym', laterChoice(nowMs()).due);
      expect(app.s.tasks, hasLength(1), reason: 'no copies, nothing ticked');
      final t = app.s.tasks.single;
      expect(t.due, '2026-11-28');
      expect(t.repeat, 'daily');
      expect(t.done, isFalse);
      app.dispose();
    });

    // Moved, then ticked: the next one keeps the series' schedule.
    Task open(AppState app, String id) => app.s.tasks.firstWhere((t) => t.id == id && !t.done);

    test('a monthly bill moved and paid is next due on its own day', () {
      final app = fresh([
        Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly', amount: 1500000),
      ]);
      app.moveTask('rent', tomorrowDue(nowMs()));
      expect(open(app, 'rent').due, '2026-11-26');
      app.setTaskDone('rent', true);
      expect(open(app, 'rent').due, '2026-12-01', reason: 'the 1st, not the 26th');
      expect(app.toast!.text, startsWith('Paid · next'));
      app.setTaskDone('rent', true);
      expect(open(app, 'rent').due, '2027-01-01');
      app.dispose();
    });

    test('this weekend, then paid: the same', () {
      final app = fresh([
        Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly', amount: 1500000),
      ]);
      app.moveTask('rent', laterChoice(nowMs()).due);
      app.setTaskDone('rent', true);
      expect(open(app, 'rent').due, '2026-12-01');
      app.dispose();
    });

    test('swipe left (postpone) keeps the day too', () {
      final app = fresh([Task(id: 'sip', title: 'SIP', cat: 'A', due: '2026-11-20', repeat: 'monthly')]);
      app.postponeTask('sip');
      expect(open(app, 'sip').due, '2026-11-26');
      app.setTaskDone('sip', true);
      expect(open(app, 'sip').due, '2026-12-20');
      app.dispose();
    });

    test('the 31st still keeps to month ends', () {
      final app = fresh([Task(id: 'emi', title: 'EMI', cat: 'A', due: '2026-10-31', repeat: 'monthly')]);
      app.moveTask('emi', tomorrowDue(nowMs()));
      app.setTaskDone('emi', true);
      expect(open(app, 'emi').due, '2026-11-30');
      app.setTaskDone('emi', true);
      expect(open(app, 'emi').due, '2026-12-31');
      app.dispose();
    });

    test('weekly: back to its weekday', () {
      // Due Mon 23 Nov, moved to Sat 28.
      final app = fresh([Task(id: 'w', title: 'Report', cat: 'A', due: '2026-11-23', repeat: 'weekly')]);
      app.moveTask('w', laterChoice(nowMs()).due);
      app.setTaskDone('w', true);
      expect(open(app, 'w').due, '2026-11-30', reason: 'Monday again');
      app.dispose();
    });

    test('daily: the day after the one it was moved to', () {
      final app = fresh([Task(id: 'd', title: 'Walk', cat: 'A', due: '2026-11-24', repeat: 'daily')]);
      app.moveTask('d', tomorrowDue(nowMs()));
      app.setTaskDone('d', true);
      expect(open(app, 'd').due, '2026-11-27', reason: 'never before the day it was moved to');
      app.dispose();
    });

    test('moved twice: still counts from where it was first due', () {
      final app = fresh([Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly')]);
      app.moveTask('rent', '2026-11-26');
      app.moveTask('rent', '2026-11-28');
      expect(open(app, 'rent').repBase, '2026-11-01');
      app.moveTask('rent', '2026-11-01');
      expect(open(app, 'rent').repBase, '', reason: 'back on its day: not moved any more');
      app.dispose();
    });

    test('un-ticking the payment puts the moved day back', () {
      final app = fresh([Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly')]);
      app.moveTask('rent', '2026-11-26');
      app.setTaskDone('rent', true);
      final history = app.s.tasks.firstWhere((t) => t.done);
      app.setTaskDone(history.id, false);
      final t = open(app, 'rent');
      expect(t.due, '2026-11-26');
      expect(t.repBase, '2026-11-01');
      app.setTaskDone('rent', true);
      expect(open(app, 'rent').due, '2026-12-01');
      app.dispose();
    });

    test('a date set in the editor is the new schedule', () {
      final app = fresh([Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly')]);
      app.moveTask('rent', '2026-11-26');
      app.saveTask(app.taskById('rent')!.copy()..due = '2026-11-27');
      expect(open(app, 'rent').repBase, '');
      app.setTaskDone('rent', true);
      expect(open(app, 'rent').due, '2026-12-27');
      app.dispose();
    });

    test('saved and loaded; older files have no moved day', () {
      final app = fresh([Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-11-01', repeat: 'monthly')]);
      app.moveTask('rent', '2026-11-26');
      final json = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
      expect(normalize(json).tasks.single.repBase, '2026-11-01');
      (json['tasks'] as List).cast<Map<String, dynamic>>().single.remove('repBase');
      expect(normalize(json).tasks.single.repBase, '');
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

    testWidgets('on a Friday the second chip is Sunday', (tester) async {
      nowMs = () => DateTime(2026, 11, 27, 10).millisecondsSinceEpoch;
      final app = fresh()..sel = '2026-11-27';
      await pump(tester, app, const TodayView());
      expect(find.text('This weekend'), findsNothing);
      final later = find.byKey(const ValueKey('to-later-late'));
      expect(find.descendant(of: later, matching: find.text('Sunday')), findsOneWidget);
      expect(find.bySemanticsLabel('Move Submit HW to Sun, Nov 29'), findsOneWidget);
      await tester.tap(later);
      await tester.pump(const Duration(seconds: 2));
      expect(app.taskById('late')!.due, '2026-11-29');
      expect(app.toast!.text, 'Moved to Sun, Nov 29');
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

    testWidgets('TalkBack has the swipes as actions: Mark done, Move to tomorrow', (tester) async {
      final sem = tester.ensureSemantics();
      final app = fresh();
      await pump(tester, app, ListView(children: [TaskRow(task: app.taskById('late')!, swipe: true)]));
      final owner = tester.binding.pipelineOwner.semanticsOwner!;
      int action(String label) {
        final id = CustomSemanticsAction.getIdentifier(CustomSemanticsAction(label: label));
        SemanticsNode? hit;
        bool walk(SemanticsNode n) {
          if (n.getSemanticsData().customSemanticsActionIds?.contains(id) ?? false) hit = n;
          n.visitChildren(walk);
          return true;
        }

        walk(owner.rootSemanticsNode!);
        expect(hit, isNotNull, reason: 'the row offers "$label"');
        owner.performAction(hit!.id, SemanticsAction.customAction, id);
        return id;
      }

      action('Move to tomorrow');
      await tester.pump(const Duration(seconds: 2));
      expect(app.taskById('late')!.due, '2026-11-26');
      expect(app.toast!.text, isNotEmpty, reason: 'with UNDO, as the swipe');
      await done(tester, app);

      final app2 = fresh();
      await pump(tester, app2, ListView(children: [TaskRow(task: app2.taskById('late')!, swipe: true)]));
      action('Mark done');
      await tester.pump(const Duration(seconds: 2));
      expect(app2.taskById('late')!.done, isTrue);
      await done(tester, app2);

      final app3 = fresh();
      await pump(tester, app3, TaskRow(task: app3.taskById('late')!));
      final id = CustomSemanticsAction.getIdentifier(const CustomSemanticsAction(label: 'Move to tomorrow'));
      var any = false;
      bool walk(SemanticsNode n) {
        any |= n.getSemanticsData().customSemanticsActionIds?.contains(id) ?? false;
        n.visitChildren(walk);
        return true;
      }

      walk(owner.rootSemanticsNode!);
      expect(any, isFalse, reason: 'no swipe, no actions (compact lists)');
      await done(tester, app3);
      sem.dispose();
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
