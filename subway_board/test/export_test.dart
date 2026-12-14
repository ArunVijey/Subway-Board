// 2.12: export tasks, calendar events and transactions (any of the three) in
// a date range, as readable JSON.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/export.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/settings_backup.dart';
import 'package:subwayboard/ui/settings_export.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Thu 3 Dec 2026, 10:00 local.
  final t0 = DateTime(2026, 12, 3, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  int at(int m, int d, [int h = 12, int y = 2026]) => DateTime(y, m, d, h).millisecondsSinceEpoch;
  const nov = (from: '2026-11-01', to: '2026-11-30');

  AppData data() {
    final s = AppData()
      ..events = [
        Event(id: 'gym', title: 'Gym', cat: 'A', start: at(11, 10, 18), end: at(11, 10, 19), loc: 'Powerpac'),
        Event(id: 'oct', title: 'October talk', cat: 'A', start: at(10, 20, 9), end: at(10, 20, 10)),
        Event(id: 'dec', title: 'December trip', cat: 'A', start: at(12, 2, 9), end: at(12, 2, 10)),
        // Starts in October, ends in November: it touches November.
        Event(id: 'night', title: 'Night shift', cat: 'A', start: at(10, 31, 22), end: at(11, 1, 6)),
        Event(id: 'weekly', title: 'Lab', cat: 'A', start: at(9, 1, 14), end: at(9, 1, 16), repeat: Repeat('weekly')),
        Event(
          id: 'ended',
          title: 'Old class',
          cat: 'A',
          start: at(8, 1, 14),
          end: at(8, 1, 15),
          repeat: Repeat('weekly', '2026-10-15'),
        ),
        Event(id: 'trip', title: 'Goa', cat: 'A', allDay: true, start: at(11, 20, 0), end: at(11, 23, 0)),
        Event(id: 'fake', title: 'Sample', cat: 'A', start: at(11, 12), end: at(11, 12, 13), sample: true),
      ]
      ..tasks = [
        Task(id: 'hw', title: 'Submit HW', cat: 'A', due: '2026-11-05', time: 17 * 60, prio: 1)
          ..subs = [SubTask(id: 's1', title: 'Part A', done: true)],
        Task(id: 'rent', title: 'Rent', cat: 'A', due: '2026-12-01', repeat: 'monthly', amount: 1500000),
        Task(id: 'someday', title: 'Learn Tamil', cat: 'A', created: at(11, 15)),
        Task(id: 'old', title: 'Old idea', cat: 'A', created: at(9, 15)),
      ];
    final m = s.money;
    m.accounts.add(Account(id: 'hdfc', name: 'HDFC Credit', type: 'credit', color: '#f87171'));
    m.accounts.add(Account(id: 'sbi', name: 'SBI Savings', type: 'bank', color: '#22c55e'));
    final food = m.cats.firstWhere((c) => !c.income);
    m.txns = [
      Txn(id: 'lunch', title: 'Lunch', cat: food.id, at: at(11, 30, 13), amount: 24050, acct: 'hdfc'),
      Txn(id: 'first', title: 'Chai', cat: food.id, at: at(11, 1, 0), amount: 2000),
      Txn(id: 'dec', title: 'Dinner', cat: food.id, at: at(12, 1, 0), amount: 50000),
      Txn(
        id: 'pay',
        title: 'Card bill',
        cat: '',
        type: 'transfer',
        at: at(11, 20),
        amount: 260000,
        acct: 'sbi',
        to: 'hdfc',
      ),
    ];
    return s;
  }

  Map<String, dynamic> read(AppData s, Set<ExportKind> kinds, ExportRange r) =>
      jsonDecode(exportJson(s, kinds: kinds, range: r, version: '2.12.0', now: t0)) as Map<String, dynamic>;
  List<String> ids(List<dynamic> list) => [for (final x in list) (x as Map)['id'] as String];

  group('what is in a range', () {
    test('transactions: whole days, both ends in', () {
      final j = read(data(), {ExportKind.transactions}, nov);
      expect(ids(j['transactions'] as List), ['first', 'pay', 'lunch']);
    });

    test('events: touching the range, repeats that run into it, never the sample day', () {
      final j = read(data(), {ExportKind.events}, nov);
      expect(ids(j['events'] as List), ['weekly', 'night', 'gym', 'trip']);
    });

    test('tasks: by due day; with no date, by the day added', () {
      final j = read(data(), {ExportKind.tasks}, nov);
      expect(ids(j['tasks'] as List), ['hw', 'someday']);
    });

    test('all time has everything but the sample day', () {
      final j = read(data(), ExportKind.values.toSet(), kAllTime);
      expect((j['tasks'] as List).length, 4);
      expect((j['events'] as List).length, 7);
      expect((j['transactions'] as List).length, 4);
      expect(j['range'], {'from': null, 'to': null});
    });

    test('only the kinds picked', () {
      final j = read(data(), {ExportKind.tasks, ExportKind.transactions}, nov);
      expect(j.containsKey('tasks'), isTrue);
      expect(j.containsKey('events'), isFalse);
      expect(j.containsKey('transactions'), isTrue);
    });

    test('counts match the file', () {
      final s = data();
      expect(exportCounts(s, nov), {ExportKind.tasks: 2, ExportKind.events: 4, ExportKind.transactions: 3});
    });
  });

  group('readable', () {
    test('the head says what it is', () {
      final j = read(data(), {ExportKind.tasks}, nov);
      expect(j['app'], 'Subway Board');
      expect(j['version'], '2.12.0');
      expect(j['exported'], '2026-12-03T10:00');
      expect(j['range'], {'from': '2026-11-01', 'to': '2026-11-30'});
      expect(j['currency'], isNotEmpty);
    });

    test('a transaction: local date, the amount in rupees, names not ids', () {
      final j = read(data(), {ExportKind.transactions}, nov);
      final lunch = (j['transactions'] as List).cast<Map<String, dynamic>>().firstWhere((x) => x['id'] == 'lunch');
      expect(lunch['date'], '2026-11-30T13:00');
      expect(lunch['amount'], 240.5);
      expect(lunch['type'], 'spend');
      expect(lunch['account'], 'HDFC Credit');
      expect(lunch['category'], isA<String>());
      final pay = (j['transactions'] as List).cast<Map<String, dynamic>>().firstWhere((x) => x['id'] == 'pay');
      expect(pay['amount'], 2600);
      expect((pay['account'], pay['toAccount']), ('SBI Savings', 'HDFC Credit'));
      expect(pay.containsKey('category'), isFalse, reason: 'a transfer has none');
    });

    test('an event: times, the line by name, an all-day one by days', () {
      final j = read(data(), {ExportKind.events}, nov);
      final list = (j['events'] as List).cast<Map<String, dynamic>>();
      final gym = list.firstWhere((x) => x['id'] == 'gym');
      expect(
        (gym['start'], gym['end'], gym['allDay'], gym['location']),
        ('2026-11-10T18:00', '2026-11-10T19:00', false, 'Powerpac'),
      );
      expect(gym['line'], AppData().lineOf('A').name);
      final trip = list.firstWhere((x) => x['id'] == 'trip');
      expect(
        (trip['start'], trip['end']),
        ('2026-11-20', '2026-11-22'),
        reason: 'the last day, not the midnight after',
      );
      expect(list.firstWhere((x) => x['id'] == 'weekly')['repeat'], {'every': 'weekly'});
    });

    test('a task: due, time, priority, steps; a bill its amount', () {
      final j = read(data(), {ExportKind.tasks}, kAllTime);
      final list = (j['tasks'] as List).cast<Map<String, dynamic>>();
      final hw = list.firstWhere((x) => x['id'] == 'hw');
      expect((hw['due'], hw['time'], hw['priority'], hw['done']), ('2026-11-05', '17:00', 1, false));
      expect(hw['steps'], [
        {'title': 'Part A', 'done': true},
      ]);
      final rent = list.firstWhere((x) => x['id'] == 'rent');
      expect((rent['billAmount'], rent['repeat']), (15000, 'monthly'));
      expect(list.firstWhere((x) => x['id'] == 'someday')['due'], isNull);
    });

    test('the file name says the dates', () {
      expect(exportFileName(nov, t0), 'subway-board-2026-11-01-to-2026-11-30.json');
      expect(exportFileName(kAllTime, t0), 'subway-board-all-2026-12-03.json');
    });
  });

  group('presets', () {
    test('from Thu 3 Dec 2026', () {
      expect(ExportPreset.thisMonth.range(t0), (from: '2026-12-01', to: '2026-12-03'));
      expect(ExportPreset.lastMonth.range(t0), (from: '2026-11-01', to: '2026-11-30'));
      expect(ExportPreset.last3.range(t0), (from: '2026-10-01', to: '2026-12-03'));
      expect(ExportPreset.thisYear.range(t0), (from: '2026-01-01', to: '2026-12-03'));
      expect(ExportPreset.all.range(t0), kAllTime);
    });
    test('last month from January is December of the year before', () {
      final jan = DateTime(2027, 1, 15).millisecondsSinceEpoch;
      expect(ExportPreset.lastMonth.range(jan), (from: '2026-12-01', to: '2026-12-31'));
    });
  });

  group('the page', () {
    Future<AppState> pump(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final app = AppState(Alerts(), GoogleAuth());
      final s = data();
      app.s
        ..events = s.events
        ..tasks = s.tasks
        ..money = s.money;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: PalScope(pal: Pal.dark, child: ExportPage()),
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

    testWidgets('all three on, this month; the button counts what goes out', (tester) async {
      final app = await pump(tester);
      for (final t in ['Tasks', 'Calendar events', 'Transactions']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('This month'), findsOneWidget);
      // December: rent, the weekly lab, Dec trip, dinner.
      expect(find.text('EXPORT 4 ITEMS'), findsOneWidget);

      await tester.tap(find.text('Range'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last month').last);
      await tester.pumpAndSettle();
      expect(find.text('EXPORT 9 ITEMS'), findsOneWidget);

      await tester.tap(find.text('Calendar events'));
      await tester.pumpAndSettle();
      expect(find.text('EXPORT 5 ITEMS'), findsOneWidget);
      await tester.tap(find.text('Tasks'));
      await tester.tap(find.text('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('PICK WHAT TO EXPORT'), findsOneWidget);
      await done(tester, app);
    });

    testWidgets('Settings → Backup & export → Export to JSON opens it', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final app = AppState(Alerts(), GoogleAuth());
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: PalScope(pal: Pal.dark, child: BackupSettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export to JSON'));
      await tester.pumpAndSettle();
      expect(find.byType(ExportPage), findsOneWidget);
      await done(tester, app);
    });
  });
}
