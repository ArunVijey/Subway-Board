// Tests for Money preferences: defaults, backup round-trip, budget cycle math
// (startDay 1/25/28, February, Dec->Jan rollover, boundary txns, budget left +
// rollover + alerts), default spend account fallback order, and hide-by-default.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/ledger.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/money_charts.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  final realNow = nowMs;
  final realCur = defaultCurrency;
  tearDown(() {
    nowMs = realNow;
    defaultCurrency = realCur;
  });

  AppState makeApp() => AppState(Alerts(), GoogleAuth());

  Money sampleMoney(int t0) {
    final m = Money(currency: '₹');
    m.cats.addAll([
      MCat(id: 'dining', name: 'Dining', emoji: '🍔', color: '#ff8a00'),
      MCat(id: 'transit', name: 'Transit', emoji: '🚌', color: '#1d6cf2'),
    ]);
    m.accounts.addAll([
      Account(id: 'slice', name: 'Slice', type: 'credit', color: '#f87171'),
      Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e', opening: 50000),
      Account(id: 'sbi', name: 'SBI', color: '#1d6cf2', opening: 100000),
    ]);
    m.defaultAcct = 'sbi';
    m.txns.addAll([
      Txn(id: 'l1', title: 'Lunch', cat: 'dining', at: t0 - 3 * kDay, amount: 15000, acct: 'slice'),
      Txn(id: 'c1', title: 'Cab', cat: 'transit', at: t0 - 2 * kDay, amount: 10000, acct: 'slice'),
    ]);
    return m;
  }

  group('defaults & backup round-trip', () {
    test('defaults match legacy behaviour', () {
      final app = makeApp();
      expect(app.moneyPrefs.defaultSpendAcct, '');
      expect(app.moneyPrefs.budgetStartDay, 1);
      expect(app.moneyPrefs.hideAmountsByDefault, isFalse);
      expect(app.s.settings.hideNet, isFalse);
      expect(app.todayAmountsHidden, isFalse);
    });

    test('settings survive JSON + backupJson/restoreBackup round-trip', () {
      final t0 = DateTime(2026, 11, 27, 10).millisecondsSinceEpoch;
      nowMs = () => t0;
      final app = makeApp();
      app.s.money.accounts.add(Account(id: 'sbi', name: 'SBI', color: '#1d6cf2'));
      app.moneyPrefs.setDefaultSpendAcct('sbi');
      app.moneyPrefs.setBudgetStartDay(25);
      app.moneyPrefs.setHideAmountsByDefault(true);

      // Simulate user temporarily revealing net worth before export.
      app.s.settings.hideNet = false;
      final jsonText = app.backupJson();

      final restored = makeApp();
      final parsed = restored.readBackup(jsonText)!;
      restored.restoreBackup(parsed.$1);

      expect(restored.moneyPrefs.defaultSpendAcct, 'sbi');
      expect(restored.moneyPrefs.budgetStartDay, 25);
      expect(restored.moneyPrefs.hideAmountsByDefault, isTrue);
      expect(restored.s.settings.hideNet, isTrue);
      expect(restored.todayAmountsHidden, isTrue);
      // Nov 27 with startDay 25 belongs to Dec 2026 cycle (25 Nov – 24 Dec).
      expect(restored.moneyMonth, DateTime(2026, 12).millisecondsSinceEpoch);

      // Deleted or archived account falls back cleanly to Learned from history.
      restored.s.money.accounts.first.archived = true;
      expect(restored.moneyPrefs.defaultSpendAcct, '');
    });
  });

  group('budget cycle date math', () {
    test('start day 1 matches calendar months exactly', () {
      for (final dt in [
        DateTime(2026),
        DateTime(2026, 2, 28, 23, 59),
        DateTime(2024, 2, 29, 12),
        DateTime(2026, 11, 21, 15),
        DateTime(2026, 12, 31, 23, 59),
      ]) {
        final ms = dt.millisecondsSinceEpoch;
        expect(cycleMonth(ms), monthStart(ms));
        final (from, to) = cycleRange(monthStart(ms));
        expect(from, monthStart(ms));
        expect(to, monthEnd(ms));
        expect(cycleDays(monthStart(ms)), daysInMonth(ms));
      }
    });

    test('start day 25 maps cycle ending in month M to month M and handles boundaries', () {
      final nov = DateTime(2026, 11).millisecondsSinceEpoch;
      final (from, to) = cycleRange(nov, startDay: 25);
      expect(from, DateTime(2026, 10, 25).millisecondsSinceEpoch);
      expect(to, DateTime(2026, 11, 25).millisecondsSinceEpoch);
      expect(cycleDays(nov, startDay: 25), 31);
      expect(cycleLabel(nov, startDay: 25), '25 Oct – 24 Nov');

      // Just before boundary -> Oct cycle.
      expect(
        cycleMonth(DateTime(2026, 10, 24, 23, 59, 59, 999).millisecondsSinceEpoch, startDay: 25),
        DateTime(2026, 10).millisecondsSinceEpoch,
      );
      // Exactly on boundary (00:00:00.000) -> Nov cycle.
      expect(
        cycleMonth(DateTime(2026, 10, 25).millisecondsSinceEpoch, startDay: 25),
        DateTime(2026, 11).millisecondsSinceEpoch,
      );
      // Just before next boundary -> Nov cycle.
      expect(
        cycleMonth(DateTime(2026, 11, 24, 23, 59, 59, 999).millisecondsSinceEpoch, startDay: 25),
        DateTime(2026, 11).millisecondsSinceEpoch,
      );
      // Exactly on next boundary -> Dec cycle.
      expect(
        cycleMonth(DateTime(2026, 11, 25).millisecondsSinceEpoch, startDay: 25),
        DateTime(2026, 12).millisecondsSinceEpoch,
      );
    });

    test('year rollover Dec -> Jan with start day 25', () {
      expect(
        cycleMonth(DateTime(2026, 12, 24, 23, 59).millisecondsSinceEpoch, startDay: 25),
        DateTime(2026, 12).millisecondsSinceEpoch,
      );
      final jan27 = DateTime(2027).millisecondsSinceEpoch;
      expect(cycleMonth(DateTime(2026, 12, 25).millisecondsSinceEpoch, startDay: 25), jan27);
      final (from, to) = cycleRange(jan27, startDay: 25);
      expect(from, DateTime(2026, 12, 25).millisecondsSinceEpoch);
      expect(to, DateTime(2027, 1, 25).millisecondsSinceEpoch);
      expect(cycleLabel(jan27, startDay: 25), '25 Dec – 24 Jan');
    });

    test('start day 28 handles February (non-leap and leap year)', () {
      // Feb 2026 cycle: 28 Jan – 27 Feb (31 days).
      final feb26 = DateTime(2026, 2).millisecondsSinceEpoch;
      expect(cycleLabel(feb26, startDay: 28), '28 Jan – 27 Feb');
      expect(cycleDays(feb26, startDay: 28), 31);
      expect(cycleMonth(DateTime(2026, 1, 28).millisecondsSinceEpoch, startDay: 28), feb26);
      expect(cycleMonth(DateTime(2026, 2, 27, 23, 59).millisecondsSinceEpoch, startDay: 28), feb26);

      // Mar 2026 cycle (non-leap): 28 Feb – 27 Mar (28 days).
      final mar26 = DateTime(2026, 3).millisecondsSinceEpoch;
      expect(cycleLabel(mar26, startDay: 28), '28 Feb – 27 Mar');
      expect(cycleDays(mar26, startDay: 28), 28);
      expect(cycleMonth(DateTime(2026, 2, 28).millisecondsSinceEpoch, startDay: 28), mar26);

      // Mar 2024 cycle (leap year): 28 Feb – 27 Mar (29 days); 29 Feb lands in Mar cycle.
      final mar24 = DateTime(2024, 3).millisecondsSinceEpoch;
      expect(cycleDays(mar24, startDay: 28), 29);
      expect(cycleMonth(DateTime(2024, 2, 29, 12).millisecondsSinceEpoch, startDay: 28), mar24);
    });
  });

  group('budget left, rollover, reports, and alerts with cycle', () {
    test('monthStats, rollover, cashflow, dailySpend, and netWorthSummary use startDay', () {
      final now = DateTime(2026, 11, 10, 12).millisecondsSinceEpoch;
      nowMs = () => now;
      final app = makeApp();
      app.moneyPrefs.setBudgetStartDay(25);
      final m = app.s.money;
      m.accounts.add(Account(id: 'bank', name: 'Bank', color: '#1d6cf2', opening: 100000));
      m.cats.firstWhere((c) => c.id == 'food').rollover = true;
      // Limits stored by calendar monthIndex ('YYYY-MM'): Oct = 2000, Nov = 1500.
      m.limits['2026-10'] = {'food': 200000};
      m.limits['2026-11'] = {'food': 150000};

      m.txns.addAll([
        // Oct cycle (25 Sep – 24 Oct): 500 spent on boundary 24 Oct -> 1500 rolls into Nov!
        Txn(
          id: 'oct-end',
          title: 'Dinner',
          cat: 'food',
          at: DateTime(2026, 10, 24, 23, 59).millisecondsSinceEpoch,
          amount: 50000,
          acct: 'bank',
        ),
        // Nov cycle (25 Oct – 24 Nov): 300 on exact boundary 25 Oct + 200 on 10 Nov = 500 spent.
        Txn(
          id: 'nov-start',
          title: 'Breakfast',
          cat: 'food',
          at: DateTime(2026, 10, 25).millisecondsSinceEpoch,
          amount: 30000,
          acct: 'bank',
        ),
        Txn(id: 'nov-mid', title: 'Lunch', cat: 'food', at: now, amount: 20000, acct: 'bank'),
        // Dec cycle (25 Nov – 24 Dec): 900 on 25 Nov -> excluded from Nov cycle.
        Txn(
          id: 'dec-start',
          title: 'Future',
          cat: 'food',
          at: DateTime(2026, 11, 25).millisecondsSinceEpoch,
          amount: 90000,
          acct: 'bank',
        ),
      ]);

      final nov = DateTime(2026, 11).millisecondsSinceEpoch;
      expect(app.moneyMonth, nov);

      final st = app.stats(nov);
      expect(st.spent, 50000);
      expect(st.byCat['food'], 50000);
      // Rollover: 2000 - 500 = 1500 + Nov's 1500 = 3000 (300000 minor).
      expect(st.limit['food'], 300000);
      expect(st.left, 300000 - 50000);
      // Nov 10 through Nov 24 inclusive = 15 days left.
      expect(st.daysLeft, 15);

      // Daily spend has 31 days (25 Oct .. 24 Nov); index 0 = Oct 25, index 16 = Nov 10.
      final daily = dailySpend(m, nov, startDay: 25);
      expect(daily.length, 31);
      expect(daily[0], 30000);
      expect(daily[16], 20000);
      expect(daily.fold(0, (a, b) => a + b), 50000);

      // Cashflow buckets Oct cycle and Nov cycle cleanly.
      final flow = cashflow(m, nov, 2, startDay: 25);
      expect(flow[0].month0, DateTime(2026, 10).millisecondsSinceEpoch);
      expect(flow[0].spent, 50000);
      expect(flow[1].month0, nov);
      expect(flow[1].spent, 50000);

      // Net worth change starts from Oct 25 (after oct-end 500 spent -> startNet 500; now 0 -> change -500).
      final nw = app.netWorthSummaryFor(nov);
      expect(nw.startNet, 50000);
      expect(nw.net, 0);
      expect(nw.change, -50000);
    });

    test('budget 80% alert fires across cycle boundary', () async {
      final now = DateTime(2026, 10, 26, 12).millisecondsSinceEpoch;
      nowMs = () => now;
      final app = makeApp();
      app.moneyPrefs.setBudgetStartDay(25);
      app.s.money.budget = 100000;
      // 50% on Oct 25 (in Nov cycle) -> no alert.
      app.saveTxn(
        Txn(
          id: 'a',
          title: 'Part 1',
          cat: 'food',
          at: DateTime(2026, 10, 25, 10).millisecondsSinceEpoch,
          amount: 50000,
        ),
      );
      expect(app.toast?.text, isNot(contains('80%')));

      // +35% on Oct 26 -> crosses 80% within the Nov cycle -> the alert
      // follows once the logged toast's UNDO has had its 5 s (2.9.5).
      app.saveTxn(Txn(id: 'b', title: 'Part 2', cat: 'food', at: now, amount: 35000));
      await Future<void>.delayed(const Duration(milliseconds: 5100));
      expect(app.toast?.text, contains('80%'));
      app.dispose();
    });
  });

  group('default account fallback order', () {
    test('Learned from history vs explicit pick in TitleMemory', () {
      final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
      nowMs = () => t0;
      final m = sampleMoney(t0);
      final mem = TitleMemory(m);

      // Learned from history (no fallbackAcct): title -> category -> m.newAcct.
      expect(mem.acctFor('Lunch', 'dining'), 'slice');
      expect(mem.acctFor('Bus pass', 'transit'), 'slice'); // learned from 'Cab' in transit
      expect(mem.acctFor('Unknown', 'fun'), 'sbi'); // m.newAcct

      // Explicit pick 'cash': title history still wins, otherwise explicit pick beats category & m.newAcct.
      expect(mem.acctFor('Lunch', 'dining', fallbackAcct: 'cash'), 'slice');
      expect(mem.acctFor('Bus pass', 'transit', fallbackAcct: 'cash'), 'cash');
      expect(mem.acctFor('Unknown', 'fun', fallbackAcct: 'cash'), 'cash');

      // Income ignores spend override.
      final memInc = TitleMemory(m, income: true);
      expect(memInc.acctFor('Salary', 'inc-salary'), 'sbi');
    });

    testWidgets('QuickAdd and TxnSheet apply defaultSpendAcct when title has no history', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
      nowMs = () => t0;
      final app = makeApp();
      app.s.money = sampleMoney(t0);
      app.moneyPrefs.setDefaultSpendAcct('cash');

      // QuickAdd: starts on Cash; typing "Bus pass 50" (transit) stays on Cash; typing "Lunch 180" switches to Slice.
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => openQuickAdd(ctx, mode: QMode.spend),
                      child: const Text('QA'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('QA'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Bus pass 50');
      await tester.pump();
      expect(find.textContaining('Cash'), findsWidgets);
      expect(find.textContaining('LOG ₹50 · TRANSPORT · CASH'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'Lunch 180');
      await tester.pump();
      expect(find.textContaining('LOG ₹180 · DINING · SLICE'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();

      // TxnSheet: starts on Cash, unknown title stays on Cash, known title "Lunch" switches to Slice.
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(onPressed: () => openTxnSheet(ctx, null), child: const Text('TXN')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('TXN'));
      await tester.pumpAndSettle();

      final titleField = find.byType(TextField).at(1);
      await tester.enterText(titleField, 'Bus pass');
      await tester.pump();
      expect(find.textContaining('Cash'), findsWidgets);

      await tester.enterText(titleField, 'Lunch');
      await tester.pump();
      expect(find.textContaining('Slice'), findsWidgets);

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });

  testWidgets('Daily Moons grid starts its weeks on the Calendar week-start day', (tester) async {
    // 1 Nov 2026 is a Sunday.
    final nov = DateTime(2026, 11).millisecondsSinceEpoch;
    Future<double> dayOneX(int weekStart) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(
              body: SizedBox(
                width: 350,
                child: MoonGrid(daily: List.filled(30, 0), month0: nov, today: -1, weekStart: weekStart),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getCenter(find.text('1')).dx;
    }

    final sunday = await dayOneX(DateTime.sunday);
    final monday = await dayOneX(DateTime.monday);
    expect(sunday, lessThan(60), reason: 'Sunday start: the 1st sits in the first column');
    expect(monday, greaterThan(290), reason: 'Monday start: Sunday the 1st sits in the last column');
  });

  group('hide amounts by default', () {
    test('load() sets hideNet and todayAmountsHidden when hideAmountsByDefault is true', () async {
      final dir = await AppPlatform.docsDir();
      final f = File('${dir.path}/subway3.json');
      final backup = f.existsSync() ? await f.readAsString() : null;
      addTearDown(() async {
        if (backup != null) {
          await f.writeAsString(backup);
        } else if (f.existsSync()) {
          await f.delete();
        }
      });

      final seed = AppData();
      seed.settings.hideNet = false;
      seed.settings.extra['hideAmounts'] = true;
      await f.writeAsString(jsonEncode(seed.toJson()));

      final app = makeApp();
      await app.load(headless: true);
      expect(app.moneyPrefs.hideAmountsByDefault, isTrue);
      expect(app.s.settings.hideNet, isTrue);
      expect(app.todayAmountsHidden, isTrue);

      app.revealTodayAmounts();
      expect(app.todayAmountsHidden, isFalse);
      app.dispose();
    });

    testWidgets('Today money hero masks amounts until tapped when hideAmountsByDefault is on', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = makeApp();
      app.s.events = [];
      app.s.money.accounts.add(Account(id: 'acc', name: 'Bank', color: '#1d6cf2', opening: 123456700));
      app.moneyPrefs.setHideAmountsByDefault(true);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Scaffold(body: TodayView()),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));

      expect(find.textContaining('12,34,567'), findsNothing);
      final masked = find.textContaining('••••••');
      expect(masked, findsOneWidget);

      await tester.ensureVisible(masked);
      await tester.tap(masked);
      await tester.pump();
      expect(app.todayAmountsHidden, isFalse, reason: 'tap should reveal Today amounts');
      await tester.pump(const Duration(seconds: 2));
      expect(find.textContaining('12,34,567'), findsWidgets);

      // Also check folded Today hero masks SPENT until tapped.
      app.moneyPrefs.setHideAmountsByDefault(true);
      app.s.settings.foldTodayNet = true;
      app.s.money.txns.add(Txn(id: 's1', title: 'Test', cat: 'food', at: nowMs(), amount: 45000, acct: 'acc'));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('SPENT ₹450'), findsNothing);
      final spentMasked = find.text('SPENT ₹ ••••••');
      expect(spentMasked, findsOneWidget);

      await tester.ensureVisible(spentMasked);
      await tester.tap(spentMasked);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('SPENT ₹450'), findsOneWidget);

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('MoneySettingsPage shows all 3 preferences cleanly at 1.5x scale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = makeApp()..s.settings.notify = false;
      app.s.money.accounts.add(Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e'));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: PalScope(pal: Pal.dark, child: w!),
            ),
            home: const MoneySettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PREFERENCES'), findsOneWidget);
      expect(find.text('Default spend account'), findsOneWidget);
      expect(find.text('Budget month starts'), findsOneWidget);
      expect(find.text('Hide net worth by default'), findsOneWidget);

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
