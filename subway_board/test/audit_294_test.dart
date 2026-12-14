// Fixes from the independent 2.9.4 audit (released as 2.9.5).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/demo.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/money_charts.dart';
import 'package:subwayboard/ui/recovery.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';
import 'package:subwayboard/ui/welcome.dart';

void main() {
  /// A ledger with one entry of every kind, all on the selected day.
  AppState ledger() {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    final m = app.s.money;
    final d0 = sod(nowMs());
    m.accounts.addAll([
      Account(
        id: 'sbi',
        name: 'SBI Savings',
        type: 'bank',
        color: '#1d6cf2',
        opening: 10000000,
        created: addDays(d0, -40),
      ),
      Account(id: 'hdfc', name: 'HDFC Credit', type: 'credit', color: '#e11d48', created: addDays(d0, -40)),
    ]);
    m.goals.addAll([
      Goal(id: 'lap', name: 'Laptop', emoji: '💻', color: '#2563eb'),
      Goal(id: 'sam', name: 'Sam', emoji: '🤝', color: '#16a34a', kind: 'lent'),
      Goal(id: 'dad', name: 'Dad', emoji: '🏠', color: '#ea580c', kind: 'borrowed'),
    ]);
    final food = m.spendCats.first.id;
    final pay = m.cats.firstWhere((c) => c.income).id;
    var i = 0;
    Txn x(String title, String type, int amount, {String acct = 'sbi', String to = '', String goal = '', String? cat}) {
      i++;
      return Txn(
        id: 'x$i',
        title: title,
        cat: cat ?? food,
        type: type,
        at: d0 + (8 + i) * kHour,
        amount: amount * 100 + i,
        acct: acct,
        to: to,
        goal: goal,
        review: i == 1,
      );
    }

    m.txns.addAll([
      x('Lunch', 'spend', 250),
      x('Stipend', 'income', 37000, cat: pay),
      x('Shoes back', 'refund', 900),
      x('Card bill', 'transfer', 4000, to: 'hdfc'),
      x('', 'adjust', -120),
      x('To laptop fund', 'save', 15000, goal: 'lap'),
      x('From laptop', 'unsave', 500, goal: 'lap'),
      x('Lent Sam', 'lent', 3000, goal: 'sam'),
      x('Sam paid back', 'repay', 2000, goal: 'sam'),
      x('Dad loan', 'borrowed', 8000, goal: 'dad'),
      x('Paid dad', 'repay', 1000, goal: 'dad'),
    ]);
    return app;
  }

  Widget host(AppState app, Widget child) => ChangeNotifierProvider.value(
    value: app,
    child: MaterialApp(
      builder: (context, w) => PalScope(pal: Pal.lightPal, child: w!),
      home: Scaffold(body: child),
    ),
  );

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  /// The amount text's colour, found by its exact text.
  Color? colourOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text).first).style?.color;

  testWidgets('#1 week cards read money like the Money tab, kind by kind', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 4000));
    final handle = tester.ensureSemantics();
    final app = ledger()..todayView = 'week';
    final m = app.s.money;
    const pal = Pal.lightPal;

    // The Money tab's rows.
    await tester.pumpWidget(host(app, ListView(children: [for (final t in m.txns) TxnRow(txn: t)])));
    await tester.pump();
    final rows = <String, (String, Color?)>{};
    for (final t in m.txns) {
      final look = TxnLook(t, m);
      expect(find.bySemanticsLabel(look.label(app)), findsOneWidget, reason: t.type);
      expect(find.textContaining(look.kind), findsWidgets, reason: t.type);
      rows[t.id] = (look.amountText(app), colourOf(tester, look.amountText(app)));
    }

    // Today → WEEK: the same labels, kind lines, signs and colours.
    await tester.pumpWidget(host(app, const TodayView()));
    await tester.pump(const Duration(seconds: 2));
    for (final t in m.txns) {
      final look = TxnLook(t, m);
      expect(find.bySemanticsLabel(look.label(app)), findsOneWidget, reason: t.type);
      expect(find.textContaining(look.kind), findsWidgets, reason: t.type);
      final (amount, colour) = rows[t.id]!;
      expect(colourOf(tester, amount), colour, reason: t.type);
    }

    // The kinds the audit caught: words for TalkBack, signs and colours.
    String label(String id) => TxnLook(m.txns.firstWhere((t) => t.id == id), m).label(app);
    expect(label('x2'), contains('income'));
    expect(label('x4'), contains('transfer from SBI Savings to HDFC Credit'));
    expect(label('x6'), contains('saved into Laptop'));
    expect(label('x9'), contains('paid back by Sam'));
    expect(label('x9'), contains('+₹'));
    expect(label('x1'), endsWith('to review'));
    expect(rows['x4']!.$2, pal.sub);
    expect(rows['x6']!.$2, pal.sub);
    expect(rows['x2']!.$2, pal.green);
    expect(rows['x1']!.$2, pal.text);
    expect(find.text('SBI Savings → HDFC Credit'), findsNothing); // in the meta line with the time
    expect(find.textContaining('SBI Savings → HDFC Credit'), findsOneWidget);
    expect(find.byType(ReviewDot), findsOneWidget);

    handle.dispose();
    await done(tester, app);
  });

  testWidgets('#3 the week heading says SPENT, like DAY', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 4000));
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..todayView = 'week';
    final m = app.s.money;
    final d0 = sod(nowMs());
    m.txns
      ..add(Txn(id: 'a', title: 'Lunch', cat: m.spendCats.first.id, at: d0 + 9 * kHour, amount: 431700))
      ..add(
        Txn(
          id: 'b',
          title: 'Pay',
          cat: m.cats.firstWhere((c) => c.income).id,
          type: 'income',
          at: d0 + 10 * kHour,
          amount: 3700000,
        ),
      );
    await tester.pumpWidget(host(app, const TodayView()));
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('₹4,317 SPENT'), findsOneWidget);

    app.setTodayView('day');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('₹4,317 SPENT'), findsOneWidget);
    await done(tester, app);
  });

  group('#2 unreadable data', () {
    late Directory dir;
    late File data;
    const broken = '{"events": [ this is not json';

    setUp(() {
      dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-unreadable-$pid');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);
      AppPlatform.useStartArgs(['docs=${dir.path}']);
      data = File('${dir.path}${Platform.pathSeparator}subway3.json')..writeAsStringSync(broken);
    });
    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    List<String> names() => [for (final f in dir.listSync()) f.path.split(Platform.pathSeparator).last]..sort();

    testWidgets('nothing is written, a copy is kept, and the screen says so', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 915));
      // Made in real time: its futures must not belong to the test's fake clock.
      late final AppState app;
      await tester.runAsync(() async {
        app = AppState(Alerts(), GoogleAuth());
        await app.load();
        expect(app.held, isTrue);
        // Edits, a pause, a resume and the timers (write 350 ms, auto-backup 6 s): nothing lands.
        app.s.lines.first.name = 'Changed';
        app.save();
        app.paused();
        app.resumed();
        await app.flush();
        expect(await app.backupNow(), isFalse);
        await Future<void>.delayed(const Duration(milliseconds: 6500));
      });
      expect(data.readAsStringSync(), broken);
      final kept = names().where((n) => n.startsWith('subway3.json.corrupt-')).toList();
      expect(kept, hasLength(1));
      expect(File('${dir.path}${Platform.pathSeparator}${kept.single}').readAsStringSync(), broken);
      expect(names(), ['subway3.json', kept.single], reason: 'no save, tmp file or phone copy');
      expect(app.unreadable, endsWith(kept.single));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => PalScope(pal: Pal.lightPal, child: w!),
            home: const AppRoot(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RecoveryPage), findsOneWidget);
      expect(find.text('Your data couldn’t be read.'), findsOneWidget);
      expect(find.textContaining('A copy was kept.'), findsOneWidget);
      expect(find.text('RESTORE A BACKUP'), findsOneWidget);
      expect(find.text('START FRESH'), findsOneWidget);

      // Start fresh: writes again (the welcome next), and the copy stays.
      await tester.runAsync(() async {
        expect(app.startFresh(), isTrue);
        await app.flush();
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(app.held, isFalse);
      expect(find.byType(RecoveryPage), findsNothing);
      expect(data.readAsStringSync(), isNot(broken));
      expect(names().where((n) => n.startsWith('subway3.json.corrupt-')), hasLength(1));
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a restore from the screen keeps the file first when the copy had failed', (tester) async {
      late final AppState app;
      await tester.runAsync(() async {
        app = AppState(Alerts(), GoogleAuth());
        await app.load(headless: true); // the widget's worker: it writes at once, so it must not
        app.save();
        await app.flush();
      });
      expect(data.readAsStringSync(), broken);
      // As if the copy had failed at launch: nothing was kept yet.
      for (final f in dir.listSync().whereType<File>().where((f) => f.path.contains('.corrupt-'))) {
        f.deleteSync();
      }
      app.unreadable = '';

      final backup = AppData()..settings.welcomed = true;
      backup.lines.first.name = 'Restored line';
      await tester.runAsync(() async {
        app.restoreBackup(backup.toJson());
        await app.flush();
      });
      expect(app.held, isFalse);
      expect(names().where((n) => n.startsWith('subway3.json.corrupt-')), hasLength(1));
      expect(data.readAsStringSync(), contains('Restored line'));
      app.dispose();
    });
  });

  group('#4 UNDO from object copies', () {
    AppState demo() {
      final app = AppState(Alerts(), GoogleAuth())..s = AppData();
      seedDemo(app.s);
      app.s.settings.notify = false;
      app.s.money.txns.first.review = true; // one to mark reviewed
      return app;
    }

    /// Everything UNDO puts back, as JSON, to compare.
    String state(AppState app) => jsonEncode({
      'events': app.s.events,
      'lines': app.s.lines,
      'hidden': app.s.hidden,
      'pendingDeletes': app.s.pendingDeletes,
      'tasks': app.s.tasks,
      'money': app.s.money,
    });

    final edits = <String, void Function(AppState)>{
      'line add': (a) => a.saveLine(null, 'Gym', '#ff0000', 'gym', 'G'),
      'line delete': (a) => a.deleteLine(a.s.lines.last.id),
      'event save': (a) {
        final ev = a.s.events.firstWhere((e) => e.repeat == null && e.source == 'local');
        a.openForm(ev);
        a.saveEvent(
          FormValues(
            title: 'Renamed',
            cat: ev.cat,
            loc: 'Here',
            notes: '',
            start: ev.start,
            end: ev.end,
            allDay: ev.allDay,
            repeat: '',
            until: '',
            remind: null,
          ),
        );
      },
      'event delete': (a) {
        a.openForm(a.s.events.firstWhere((e) => e.repeat == null && e.source == 'local'));
        a.deleteEvent();
      },
      'task add': (a) => a.addTask(Task(id: 'new', title: 'New task', cat: a.s.lines.first.id)),
      'task tick': (a) => a.setTaskDone(a.s.tasks.firstWhere((t) => !t.done).id, true),
      'task edit': (a) => a.saveTask(a.s.tasks.first.copy()..title = 'Edited'),
      'task delete': (a) => a.deleteTask(a.s.tasks.first.id),
      'task postpone': (a) => a.postponeTask(a.s.tasks.firstWhere((t) => !t.done).id),
      'spend': (a) => a.saveTxn(
        Txn(id: 'sp', title: 'Lunch', cat: a.s.money.spendCats.first.id, at: nowMs(), amount: 25000, tags: ['x']),
      ),
      'txn edit': (a) => a.saveTxn(a.s.money.txns.first.copy()..tags.add('edited')),
      'txn delete': (a) => a.deleteTxn(a.s.money.txns.first.id),
      'budget': (a) => a.setMonthBudget(5000000),
      'category': (a) => a.saveMCat(a.s.money.cats.first.copy()..name = 'Renamed'),
      'account': (a) => a.saveAccount(a.s.money.accounts.first.copy()..name = 'Renamed'),
      'goal': (a) => a.saveGoal(Goal(id: 'g', name: 'Bike', color: '#000000')),
      'reviewed': (a) => a.markAllReviewed(),
    };

    for (final MapEntry(key: name, value: edit) in edits.entries) {
      testWidgets('after $name', (tester) async {
        final app = demo();
        final before = state(app);
        edit(app);
        expect(state(app), isNot(before), reason: 'the edit changed something');
        expect(app.toast?.action?.label, 'UNDO');
        app.runToastAction();
        expect(state(app), before);
        // The snapshot was copied back, not handed over: a later edit can't reach it.
        app.dispose();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(minutes: 1));
      });
    }

    test('a snapshot is a copy: later edits leave it as it was', () {
      final app = demo();
      final snap = app.snap();
      final before = jsonEncode(snap.money);
      app.s.money.txns.first.tags.add('later');
      app.s.money.limits['2026-12'] = {'food': 1};
      app.s.events.first.extra['x'] = 1;
      app.s.tasks.first.subs.add(SubTask(id: 's', title: 'Sub'));
      expect(jsonEncode(snap.money), before);
      expect(snap.events.first.extra.containsKey('x'), isFalse);
      expect(snap.tasks.first.subs.any((x) => x.id == 's'), isFalse);
      app.dispose();
    });
  });

  group('#5 spending pace', () {
    test("the key's colour is the line's: amber when over pace", () {
      const pal = Pal.lightPal;
      PaceChart chart(List<int> cum, int today) =>
          PaceChart(cum: cum, lastCum: const [], budget: 3000, today: today, money: (v) => '$v');
      // 30 days, ₹100 a day is even.
      final fast = [for (var i = 1; i <= 30; i++) i * 200];
      final slow = [for (var i = 1; i <= 30; i++) i * 50];
      expect(chart(fast, 9).ink(pal), pal.amber);
      expect(chart(slow, 9).ink(pal), pal.accentDeep);
      expect(chart(slow, 9).ink(Pal.dark), Pal.dark.accent);
      expect(PaceChart.aheadOf(fast, 3000, 10), isTrue);
      expect(PaceChart.aheadOf(fast, 0, 10), isFalse);
    });

    testWidgets('the Money tab says OVER PACE in amber, and its key matches', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 6000)); // wide: the test font is wider than Barlow
      final app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = [];
      final m = app.s.money..budget = 100000;
      m.txns.add(Txn(id: 'big', title: 'Laptop', cat: m.spendCats.first.id, at: nowMs() - 60000, amount: 90000));
      await tester.pumpWidget(host(app, const MoneyView()));
      await tester.pump(const Duration(seconds: 2));
      final over = find.textContaining('OVER PACE');
      expect(over, findsOneWidget);
      expect(find.textContaining('AHEAD'), findsNothing);
      expect(tester.widget<Text>(over).style?.color, Pal.lightPal.amber);
      // The first key (this month) is a short amber bar.
      final month = monthShort(app.moneyMonth).toUpperCase();
      final key = find.ancestor(of: find.text(month), matching: find.byType(Row)).first;
      final bar = tester.widget<Container>(find.descendant(of: key, matching: find.byType(Container)).first);
      expect((bar.decoration! as BoxDecoration).color, Pal.lightPal.amber);
      await done(tester, app);
    });
  });

  group('#9 nits', () {
    test('one due format: "Yesterday  ·  5:00 PM"', () {
      expect(dueWhen('Yesterday', 17 * 60), 'Yesterday  ·  5:00 PM');
      expect(dueWhen('', 17 * 60), '5:00 PM');
      expect(dueWhen('Yesterday', null), 'Yesterday');
    });

    testWidgets('Today: money oldest first, the review dot in words, the same due line on DAY and WEEK', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 3000));
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      final m = app.s.money;
      final d0 = sod(nowMs());
      final yesterday = dstr(addDays(d0, -1));
      app.s.tasks = [Task(id: 't', title: 'Late essay', cat: app.s.lines.first.id, due: yesterday, time: 17 * 60)];
      final food = m.spendCats.first.id;
      m.txns
        ..add(Txn(id: 'late', title: 'Dinner', cat: food, at: d0 + 20 * kHour, amount: 30000))
        ..add(Txn(id: 'early', title: 'Breakfast', cat: food, at: d0 + 8 * kHour, amount: 9000, review: true));
      await tester.pumpWidget(host(app, const TodayView()));
      await tester.pump(const Duration(seconds: 2));
      expect(
        tester.getTopLeft(find.text('Breakfast')).dy,
        lessThan(tester.getTopLeft(find.text('Dinner')).dy),
        reason: 'oldest first',
      );
      expect(find.textContaining('to review'), findsOneWidget);
      expect(find.textContaining('Yesterday  ·  5:00 PM', findRichText: true), findsOneWidget);

      app.setTodayView('week');
      await tester.pump(const Duration(seconds: 2));
      expect(
        tester.getTopLeft(find.text('Breakfast')).dy,
        lessThan(tester.getTopLeft(find.text('Dinner')).dy),
        reason: 'oldest first',
      );
      expect(find.textContaining('to review'), findsOneWidget);
      await done(tester, app);
    });

    testWidgets('Money tab: one NET WORTH heading, one link to the accounts list', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 6000));
      final app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = [];
      app.s.money.accounts.add(
        Account(
          id: 'a',
          name: 'Bank',
          type: 'bank',
          color: '#1d6cf2',
          opening: 1000000,
          created: addDays(sod(nowMs()), -40),
        ),
      );
      await tester.pumpWidget(host(app, const MoneyView()));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('NET WORTH'), findsOneWidget);
      expect(find.text('TREND'), findsOneWidget);
      expect(find.text('ACCOUNTS'), findsOneWidget, reason: 'the section heading; its ALL opens the list');
      await done(tester, app);
    });
  });

  group('#10 robustness', () {
    testWidgets('FLAG_SECURE stays on while App lock is on, and goes when it is turned off', (tester) async {
      final secure = <bool>[];
      const ch = MethodChannel('subwayboard/app');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
        switch (call.method) {
          case 'setSecure':
            secure.add(call.arguments as bool);
          case 'canLock' || 'authenticate':
            return true;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
      final app = AppState(Alerts(), GoogleAuth());
      app.s.settings.extra['appLock'] = true;
      app.lock.applyColdStart();
      expect(app.lock.locked, isTrue);
      expect(app.lock.secure, isTrue);
      await tester.runAsync(app.lock.unlock);
      expect(app.lock.locked, isFalse);
      expect(app.lock.secure, isTrue, reason: 'unlocked, but the recents thumbnail stays blank');
      expect(secure, [true]);
      await tester.runAsync(() => app.lock.setEnabled(false));
      expect(app.lock.secure, isFalse);
      expect(secure, [true, false]);
      await tester.runAsync(() => app.lock.setEnabled(true));
      expect(app.lock.secure, isTrue);
      expect(secure, [true, false, true]);
      app.dispose();
    });

    testWidgets('a budget alert waits for the UNDO toast instead of replacing it', (tester) async {
      final app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = [];
      app.s.settings.notify = false;
      final m = app.s.money;
      final food = m.cats.firstWhere((c) => c.id == 'food')..budget = 100000;
      app.saveTxn(Txn(id: 'big', title: 'Feast', cat: food.id, at: nowMs(), amount: 150000));
      expect(app.toast?.action?.label, 'UNDO');
      await tester.pump(const Duration(milliseconds: 4900));
      expect(app.toast?.action?.label, 'UNDO', reason: 'the full 5 s to undo');
      await tester.pump(const Duration(milliseconds: 200));
      expect(app.toast?.text, startsWith('⚠ Food is over budget'));

      // UNDO drops the alert: it was about the spend that's gone.
      app.saveTxn(Txn(id: 'big2', title: 'Feast', cat: food.id, at: nowMs(), amount: 150000));
      app.runToastAction();
      await tester.pump(const Duration(seconds: 6));
      expect(app.toast?.text ?? '', isNot(startsWith('⚠')));
      app.dispose();
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
