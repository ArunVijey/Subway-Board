import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/settings_tasks.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

class _FakeAlerts extends Alerts {
  bool isEnabled = true;
  int scheduleCalls = 0;
  List<Alert> lastAlerts = const [];

  @override
  Future<void> init() async {}

  @override
  Future<bool> enabled() async => isEnabled;

  @override
  Future<void> schedule(List<Alert> alerts, {required bool sound}) async {
    scheduleCalls++;
    lastAlerts = List.of(alerts);
  }

  @override
  Future<void> cancelAll() async {
    lastAlerts = const [];
  }
}

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  // Sat 21 Nov 2026, 11:00 local.
  final t0 = DateTime(2026, 11, 21, 11).millisecondsSinceEpoch;
  final realNow = nowMs;
  setUp(() => nowMs = () => t0);
  tearDown(() => nowMs = realNow);

  AppState fresh({_FakeAlerts? alerts}) => AppState(alerts ?? _FakeAlerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = []
    ..s.money.txns.clear();

  Future<void> settle(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  test('defaults match original behaviour', () {
    final app = fresh();
    expect(app.taskPrefs.taskRemindTime, isNull);
    expect(app.taskPrefs.taskAutoClearDays, 0);
    expect(app.taskPrefs.showDoneOnToday, isTrue);

    final untimed = Task(id: 'u1', title: 'Untimed', cat: 'A', due: '2026-11-22');
    expect(untimed.reminders, isEmpty);
    expect(untimed.remindTime, isNull);

    final timed = Task(id: 't1', title: 'Timed', cat: 'A', due: '2026-11-22', time: 15 * 60);
    expect(timed.reminders, [0]);
    expect(timed.remindAt(0), dms('2026-11-22') + 15 * kHour);
    app.dispose();
  });

  test('backup round-trip preserves new settings keys and task remindTime', () {
    final app = fresh();
    app.taskPrefs.setTaskRemindTime(10 * 60 + 30);
    app.taskPrefs.setTaskAutoClearDays(7);
    app.taskPrefs.setShowDoneOnToday(false);
    app.addTask(Task(id: 't1', title: 'Call bank', cat: 'A', due: '2026-11-22'));

    final raw = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
    final restoredData = normalize(raw);
    final restored = AppState(_FakeAlerts(), GoogleAuth())..s = restoredData;

    expect(restored.taskPrefs.taskRemindTime, 630);
    expect(restored.taskPrefs.taskAutoClearDays, 7);
    expect(restored.taskPrefs.showDoneOnToday, isFalse);

    final task = restored.taskById('t1')!;
    expect(task.remind, [0]);
    expect(task.remindTime, 630);
    expect(task.remindAt(0), dms('2026-11-22') + 630 * kMin);

    // Resetting to defaults removes the extra keys and restores defaults on reload.
    restored.taskPrefs.setTaskRemindTime(null);
    restored.taskPrefs.setTaskAutoClearDays(0);
    restored.taskPrefs.setShowDoneOnToday(true);
    final reloaded = AppState(_FakeAlerts(), GoogleAuth())
      ..s = normalize(jsonDecode(jsonEncode(restored.s.toJson())) as Map<String, dynamic>);
    expect(reloaded.taskPrefs.taskRemindTime, isNull);
    expect(reloaded.taskPrefs.taskAutoClearDays, 0);
    expect(reloaded.taskPrefs.showDoneOnToday, isTrue);

    app.dispose();
    restored.dispose();
    reloaded.dispose();
  });

  testWidgets('default reminder applies only when no explicit reminder, schedules alerts, and works via relay', (
    tester,
  ) async {
    final alerts = _FakeAlerts();
    final app = fresh(alerts: alerts)..s.settings.notify = true;

    // Default Off: untimed dated task gets no reminder.
    app.addTask(Task(id: 'off1', title: 'Off task', cat: 'A', due: '2026-11-22'));
    expect(app.taskById('off1')!.remind, isNull);
    expect(app.taskById('off1')!.reminders, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(alerts.lastAlerts.where((a) => a.title.contains('Off task')), isEmpty);

    // Enable 10:30 AM default reminder.
    app.taskPrefs.setTaskRemindTime(10 * 60 + 30);

    // 1) Dated untimed task without explicit reminder gets [0] at 10:30 AM and schedules an Alert.
    app.addTask(Task(id: 'def1', title: 'Default task', cat: 'A', due: '2026-11-22'));
    final def1 = app.taskById('def1')!;
    expect(def1.remind, [0]);
    expect(def1.remindTime, 630);
    expect(def1.remindAt(0), dms('2026-11-22') + 630 * kMin);
    await tester.pump(const Duration(seconds: 1));
    final scheduled = alerts.lastAlerts.where((a) => a.title.contains('Default task')).toList();
    expect(scheduled, hasLength(1));
    expect(scheduled.single.at, dms('2026-11-22') + 630 * kMin);

    // 2) Explicit reminder is preserved, and comes at the default time rather than 9:00.
    app.addTask(Task(id: 'exp1', title: 'Explicit task', cat: 'A', due: '2026-11-22', remind: [1440]));
    expect(app.taskById('exp1')!.remind, [1440]);
    expect(app.taskById('exp1')!.remindTime, 630);
    expect(app.taskById('exp1')!.remindAt(1440), dms('2026-11-21') + 630 * kMin);

    // 3) Explicit empty reminder (user cleared) is preserved.
    app.addTask(Task(id: 'none1', title: 'Muted task', cat: 'A', due: '2026-11-22', remind: const []));
    expect(app.taskById('none1')!.remind, isEmpty);
    expect(app.taskById('none1')!.remindTime, isNull);

    // 4) Timed task keeps its due time reminder, not overwritten by default day reminder.
    app.addTask(Task(id: 'timed1', title: 'Timed task', cat: 'A', due: '2026-11-22', time: 17 * 60));
    expect(app.taskById('timed1')!.reminders, [0]);
    expect(app.taskById('timed1')!.remindAt(0), dms('2026-11-22') + 17 * kHour);

    // 5) Undated task gets no reminder until saveTask gives it a due date.
    final undated = Task(id: 'und1', title: 'Later', cat: 'A');
    app.saveTask(undated);
    expect(app.taskById('und1')!.remind, isNull);
    app.saveTask(undated.copy()..due = '2026-11-23');
    expect(app.taskById('und1')!.remind, [0]);
    expect(app.taskById('und1')!.remindTime, 630);

    // 6) Widget quick add relay applies default only when no explicit reminder.
    final relayed = <Map<String, dynamic>>[];
    app.relay = (a) async => relayed.add(a);
    app.addLinked(
      task: Task(id: 'rel1', title: 'Widget default', cat: 'A', due: '2026-11-23'),
    );
    app.addLinked(
      task: Task(id: 'rel2', title: 'Widget muted', cat: 'A', due: '2026-11-23', remind: const []),
    );
    expect((relayed[0]['task'] as Map)['remind'], [0]);
    expect((relayed[0]['task'] as Map)['remindTime'], 630);
    expect((relayed[1]['task'] as Map)['remind'], isEmpty);

    await settle(tester, app);
  });

  testWidgets('quick add and task editor apply default reminder unless explicitly cleared', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = fresh()..taskPrefs.setTaskRemindTime(9 * 60 + 30);

    Widget host(Widget child) => ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(body: child),
        ),
      ),
    );

    // Quick add: dated task without explicit reminder gets 9:30 AM default.
    await tester.pumpWidget(
      host(
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => openQuickAdd(ctx, mode: QMode.task),
            child: const Text('QA'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('QA'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Buy milk tomorrow');
    await tester.pumpAndSettle();
    expect(find.text('9:30 AM'), findsOneWidget);
    await tester.ensureVisible(find.text('ADD TASK')); // the sheet scrolls in the test's 600-high view
    await tester.tap(find.text('ADD TASK'));
    await tester.pumpAndSettle();

    final qa1 = app.s.tasks.singleWhere((t) => t.title == 'Buy milk');
    expect(qa1.remind, [0]);
    expect(qa1.remindTime, 570);

    // Quick add: clearing the default reminder pill saves explicit empty list.
    await tester.tap(find.text('QA'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Silent task tomorrow');
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Clear 9:30 AM'));
    await tester.pumpAndSettle();
    expect(find.text('No reminder'), findsOneWidget);
    await tester.ensureVisible(find.text('ADD TASK')); // the sheet scrolls in the test's 600-high view
    await tester.tap(find.text('ADD TASK'));
    await tester.pumpAndSettle();

    final qa2 = app.s.tasks.singleWhere((t) => t.title == 'Silent task');
    expect(qa2.remind, isEmpty);

    // Task editor: picking a due date applies default reminder chip, removable with close button.
    await tester.pumpWidget(
      host(
        Builder(
          builder: (ctx) => TextButton(onPressed: () => openTaskSheet(ctx, null), child: const Text('ED')),
        ),
      ),
    );
    await tester.tap(find.text('ED'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Editor default');
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(find.textContaining('9:30 AM'), findsOneWidget);
    await tester.ensureVisible(find.text('ADD TASK'));
    await tester.tap(find.text('ADD TASK'));
    await tester.pumpAndSettle();

    final ed1 = app.s.tasks.singleWhere((t) => t.title == 'Editor default');
    expect(ed1.remind, [0]);
    expect(ed1.remindTime, 570);

    await tester.tap(find.text('ED'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Editor cleared');
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    // Remove the default reminder chip inside REMIND ME.
    final chipText = find.text('On the day, 9:30 AM');
    final chipRow = find.ancestor(of: chipText, matching: find.byType(Row)).first;
    final closeBtn = find.descendant(of: chipRow, matching: find.byIcon(Icons.close));
    await tester.ensureVisible(closeBtn);
    await tester.tap(closeBtn);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ADD TASK'));
    await tester.tap(find.text('ADD TASK'));
    await tester.pumpAndSettle();

    final ed2 = app.s.tasks.singleWhere((t) => t.title == 'Editor cleared');
    expect(ed2.remind, isEmpty);

    await settle(tester, app);
  });

  testWidgets(
    'auto-clear respects boundaries, recurring masters, linked events, undone tasks, bills, and runs on start & resume',
    (tester) async {
      final app = fresh()..taskPrefs.setTaskAutoClearDays(7);
      final cat = app.s.lines.first.id;
      final billTxn = Txn(
        id: 'tx-bill',
        title: 'Internet',
        cat: app.s.money.fallbackCat,
        at: t0 - 10 * kDay,
        amount: 99900,
        task: 'bill-old',
      );
      app.s.money.txns.add(billTxn);

      app.s.tasks.addAll([
        Task(id: 'old-1', title: 'Old done', cat: cat, done: true, doneAt: t0 - 7 * kDay - 1),
        Task(id: 'bound', title: 'Exact 7d', cat: cat, done: true, doneAt: t0 - 7 * kDay),
        Task(id: 'recent', title: 'Recent 6d', cat: cat, done: true, doneAt: t0 - 6 * kDay),
        Task(id: 'undone', title: 'Still open', cat: cat, doneAt: t0 - 30 * kDay),
        Task(id: 'rep-master', title: 'Daily habit', cat: cat, done: true, doneAt: t0 - 30 * kDay, repeat: 'daily'),
        Task(id: 'linked-old', title: 'Linked old', cat: cat, done: true, doneAt: t0 - 10 * kDay),
        Task(
          id: 'bill-old',
          title: 'Internet',
          cat: cat,
          done: true,
          doneAt: t0 - 10 * kDay,
          amount: 99900,
          txn: 'tx-bill',
        ),
      ]);
      app.s.events = [
        Event(
          id: 'ev-linked',
          title: 'Linked old',
          cat: cat,
          start: t0 - 10 * kDay,
          end: t0 - 10 * kDay + kHour,
          task: 'linked-old',
        ),
      ];

      app.resumed();
      expect(app.toast?.text, 'Cleared 3 old completed tasks');
      expect(app.s.tasks.map((t) => t.id).toSet(), {'bound', 'recent', 'undone', 'rep-master'});
      expect(app.s.events.single.id, 'ev-linked');
      expect(app.s.events.single.task, isNull, reason: 'linked event stays, unlinked like clearCompleted');
      expect(app.s.money.txns.single.id, 'tx-bill', reason: 'bill spend remains');

      // Second resume removes nothing and shows no toast.
      app.toast = null;
      app.resumed();
      expect(app.toast, isNull);

      // Also verify auto-clear runs on app start (load).
      await tester.runAsync(() async {
        final dir = await AppPlatform.docsDir();
        final f = File('${dir.path}/subway3.json');
        final prev = f.existsSync() ? await f.readAsString() : null;
        try {
          final startData = AppData()
            ..tasks = [
              Task(id: 's-old', title: 'Start old', cat: cat, done: true, doneAt: t0 - 2 * kDay),
              Task(id: 's-keep', title: 'Start new', cat: cat, done: true, doneAt: t0 - 12 * kHour),
            ]
            ..settings.extra['taskAutoClearDays'] = 1;
          await f.writeAsString(jsonEncode(startData.toJson()));

          final started = AppState(_FakeAlerts(), GoogleAuth());
          await started.load();
          expect(started.toast?.text, 'Cleared 1 old completed task');
          expect(started.s.tasks.map((t) => t.id).toList(), ['s-keep']);
          started.dispose();
        } finally {
          if (prev != null) {
            await f.writeAsString(prev);
          } else if (f.existsSync()) {
            await f.delete();
          }
        }
      });

      await settle(tester, app);
    },
  );

  testWidgets('Today visibility toggles completed tasks on Today', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = fresh();
    final cat = app.s.lines.first.id;
    final day = dstr(t0);
    app.sel = day;
    app.s.tasks.addAll([
      Task(id: 'open1', title: 'Open item', cat: cat, due: day),
      Task(id: 'done1', title: 'Finished item', cat: cat, due: day, done: true, doneAt: t0 - kHour),
    ]);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: Scaffold(backgroundColor: Colors.black, body: TodayView()),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Open item'), findsOneWidget);
    expect(find.text('Finished item'), findsOneWidget);

    app.taskPrefs.setShowDoneOnToday(false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open item'), findsOneWidget);
    expect(find.text('Finished item'), findsNothing);

    app.taskPrefs.setShowDoneOnToday(true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Finished item'), findsOneWidget);

    await settle(tester, app);
  });

  testWidgets('TasksSettingsPage displays and edits all new settings cleanly', (tester) async {
    await tester.binding.setSurfaceSize(const Size(600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = fresh();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: PalScope(pal: Pal.dark, child: TasksSettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Default reminder'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Auto-clear completed'), findsOneWidget);
    expect(find.text('Never'), findsOneWidget);
    expect(find.text('Show completed on Today'), findsOneWidget);

    // Change Auto-clear completed -> After 7 days.
    await tester.tap(find.text('Auto-clear completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('After 7 days'));
    await tester.pumpAndSettle();
    expect(app.taskPrefs.taskAutoClearDays, 7);
    expect(find.text('After 7 days'), findsOneWidget);

    // Toggle Show completed on Today -> false.
    await tester.tap(find.text('Show completed on Today'));
    await tester.pumpAndSettle();
    expect(app.taskPrefs.showDoneOnToday, isFalse);

    // Pick Default reminder time (opens Material TimePicker; confirm default 9:00 AM).
    await tester.tap(find.text('Default reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(app.taskPrefs.taskRemindTime, 9 * 60);
    expect(find.text('9:00 AM'), findsOneWidget);

    // Turn Default reminder back Off.
    await tester.tap(find.text('Default reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(app.taskPrefs.taskRemindTime, isNull);

    // Verify 1.5x text scale in light theme has no overflow.
    await tester.binding.setSurfaceSize(const Size(360, 800));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: PalScope(pal: Pal.lightPal, child: w!),
          ),
          home: const TasksSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await settle(tester, app);
  });
}
