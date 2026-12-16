// Low-balance bill warnings: which bills their account can't cover (several
// bills on one account, paid ones, credit cards and loans, no account, the
// due window), the settings' defaults, the one notification per occurrence
// (privacy, the cap, no repeats) and the warning on Tasks and Today in light
// and dark. Times are local (the tests run in India time, as CI does).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/bill_warnings.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/summary.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/low_balance.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

class _FakeAlerts extends Alerts {
  List<Alert> last = const [];

  @override
  Future<void> init() async {}

  @override
  Future<bool> enabled() async => true;

  @override
  Future<void> schedule(List<Alert> alerts, {required bool sound}) async => last = List.of(alerts);

  @override
  Future<void> cancelAll() async => last = const [];
}

int at(int d, [int h = 12, int min = 0]) => DateTime(2026, 12, d, h, min).millisecondsSinceEpoch;

/// ₹ in minor units.
int r(int rupees) => rupees * 100;

/// Wed 16 Dec 2026, noon.
final now = at(16);

Task bill(String id, int day, int rupees, {String acct = 'hdfc', bool done = false}) => Task(
  id: id,
  title: id[0].toUpperCase() + id.substring(1),
  cat: 'A',
  due: '2026-12-${pad(day)}',
  amount: r(rupees),
  acct: acct,
  done: done,
);

/// HDFC ₹10,000 (₹12,000 opening less a ₹2,000 spend), a credit card, a loan
/// and an archived account, all empty.
Money money() => Money(currency: '₹')
  ..accounts.addAll([
    Account(id: 'hdfc', name: 'HDFC', color: '#1d6cf2', opening: r(12000)),
    Account(id: 'card', name: 'Card', type: 'credit', color: '#f87171'),
    Account(id: 'loan', name: 'Car loan', type: 'loan', color: '#f87171'),
    Account(id: 'old', name: 'Old bank', color: '#71717a', archived: true),
  ])
  ..txns.add(Txn(id: 'x', title: 'Shop', cat: 'shop', at: at(10), amount: r(2000), acct: 'hdfc'));

Map<String, LowBalance> low(List<Task> tasks, {int days = 3, String fallback = '', int? when}) =>
    lowBalanceBills(money(), tasks, now: when ?? now, days: days, fallbackAcct: fallback);

void main() {
  group('which bills', () {
    test('several bills on one account: each after the ones due before it', () {
      final found = low([bill('wifi', 19, 3000), bill('rent', 18, 8000), bill('gym', 25, 500)]);
      expect(found.keys, ['wifi'], reason: 'rent fits in ₹10,000; wifi gets the ₹2,000 left');
      final w = found['wifi']!;
      expect((w.balance, w.ahead, w.short), (r(10000), r(8000), r(1000)));
      expect(w.acct.name, 'HDFC');
      expect(w.key, 'wifi|2026-12-19');
    });

    test('an overdue unpaid bill is checked, and pays first', () {
      final found = low([bill('late', 10, 9500), bill('rent', 18, 8000)]);
      expect(found.keys, unorderedEquals(['rent']));
      expect(found['rent']!.ahead, r(9500));
      expect(low([bill('late', 10, 11000)]).keys, ['late']);
    });

    test('paid bills neither warn nor take from the balance', () {
      final found = low([bill('paid', 17, 50000, done: true), bill('rent', 18, 8000)]);
      expect(found, isEmpty);
    });

    test('credit cards, loans and archived accounts aren’t checked', () {
      final found = low([
        bill('card', 17, 20000, acct: 'card'),
        bill('emi', 17, 9000, acct: 'loan'),
        bill('o', 17, 1, acct: 'old'),
      ]);
      expect(found, isEmpty);
      expect(
        low([bill('card', 17, 20000, acct: 'card'), bill('rent', 18, 8000)]),
        isEmpty,
        reason: 'nothing taken from HDFC',
      );
    });

    test('no account: the default spend account, or nothing without one', () {
      final tasks = [bill('none', 17, 20000, acct: ''), bill('rent', 18, 8000)];
      expect(low(tasks), isEmpty);
      expect(low(tasks, fallback: 'hdfc').keys, unorderedEquals(['none', 'rent']));
      expect(low([bill('gone', 17, 20000, acct: 'deleted')], fallback: 'hdfc').keys, ['gone']);
    });

    test('the due window: 1, 3, 5 or 7 days ahead', () {
      final tasks = [bill('a', 17, 11000), bill('b', 21, 1)];
      expect(low(tasks, days: 1).keys, ['a']);
      expect(low(tasks).keys, ['a'], reason: 'three days by default');
      expect(low(tasks, days: 5).keys, unorderedEquals(['a', 'b']));
      expect(low([bill('c', 23, 20000)], days: 7).keys, ['c']);
      expect(low([bill('c', 24, 20000)], days: 7), isEmpty);
    });

    test('balance counts up to the end of today, not future-dated entries', () {
      final m = money()
        ..txns.add(
          Txn(
            id: 'pay',
            title: 'Salary',
            cat: 'inc-salary',
            at: at(18),
            amount: r(50000),
            type: 'income',
            acct: 'hdfc',
          ),
        );
      expect(lowBalanceBills(m, [bill('rent', 17, 11000)], now: now, days: 3, fallbackAcct: '').keys, ['rent']);
    });
  });

  group('text and timing', () {
    final w = low([bill('rent', 18, 8000), bill('wifi', 19, 3000)])['wifi']!;

    test('in-app line, with figures or hidden', () {
      expect(lowBalanceLine(w, '₹', hidden: false), 'Low balance · HDFC ₹10,000 · ₹1,000 short');
      expect(lowBalanceLine(w, '₹', hidden: true), 'Low balance · HDFC may not cover it');
    });

    test('notification: full, amounts hidden, App lock', () {
      final full = lowBalanceText(w, now, '₹');
      expect(full.title, 'Low balance for Wifi');
      expect(full.body, 'Due Sat · ₹3,000 from HDFC, which has ₹10,000, ₹8,000 of it for earlier bills (₹1,000 short)');
      final hidden = lowBalanceText(w, now, '₹', hideAmounts: true);
      expect(hidden.body, 'Due Sat · HDFC may not cover it (${maskedAmount('₹')})');
      expect('${hidden.title} ${hidden.body}', isNot(contains('3,000')));
      final private = lowBalanceText(w, now, '₹', private: true);
      for (final secret in ['Wifi', 'HDFC', '₹', '3,000']) {
        expect('${private.title} ${private.body}', isNot(contains(secret)), reason: secret);
      }
    });

    test('at the next bill reminder time by the due day, else in a minute', () {
      expect(lowBalanceAt(w, now, 9 * 60), at(17, 9));
      expect(lowBalanceAt(w, at(16, 8), 9 * 60), at(16, 9));
      final today = low([bill('today', 16, 20000)])['today']!;
      expect(lowBalanceAt(today, now, 9 * 60), now + kMin);
      final late = low([bill('late', 10, 20000)])['late']!;
      expect(lowBalanceAt(late, now, 9 * 60), now + kMin);
    });

    test('once per occurrence: shown ones stay out, waiting ones keep their moment', () {
      SummaryText text(LowBalance x, int _) => const SummaryText('t', 'b');
      expect(lowBalanceAlerts([w], {}, now: now, billTime: 540, text: text).single.at, at(17, 9));
      expect(lowBalanceAlerts([w], {w.key: now - 1}, now: now, billTime: 540, text: text), isEmpty);
      expect(lowBalanceAlerts([w], {w.key: at(18, 7)}, now: now, billTime: 540, text: text).single.at, at(18, 7));
      final next = Task(id: 'wifi', title: 'Wifi', cat: 'A', due: '2027-01-19', amount: 1);
      expect(lowBalKey(next), isNot(w.key), reason: 'the next month’s occurrence is a new one');
    });

    test('worded as of when it shows, not when it’s scheduled', () {
      // Scheduled Monday 10 PM to show Tuesday 9:00, for a bill due Tuesday.
      final monday = at(14, 22);
      final due = low([bill('wifi', 15, 11000)], when: monday)['wifi']!;
      SummaryText text(LowBalance x, int fire) => lowBalanceText(x, fire, '₹');
      final a = lowBalanceAlerts([due], {}, now: monday, billTime: 540, text: text).single;
      expect(a.at, at(15, 9));
      expect(a.text.body, startsWith('Due today · '));
    });

    test('the record: shown ones kept a week past due (or while still low), waiting ones replaced', () {
      final kept = lowBalanceLedger(
        {
          'a|2026-12-15': now - 1,
          'old|2026-12-01': now - 1,
          'lateLow|2026-12-01': now - 1,
          'waiting|2026-12-18': now + 1,
        },
        [LowBalanceAlert('new|2026-12-19', at(17, 9), const SummaryText('t', 'b'))],
        now,
        live: {'lateLow|2026-12-01'},
      );
      expect(kept, {'a|2026-12-15': now - 1, 'lateLow|2026-12-01': now - 1, 'new|2026-12-19': at(17, 9)});
    });
  });

  group('settings', () {
    test('defaults: warning on, 3 days, notification off; nothing saved until changed', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      final p = app.moneyPrefs;
      expect((p.lowBalWarn, p.lowBalDays, p.lowBalNotify), (true, 3, false));
      expect(p.lowBalSent, isEmpty);
      p
        ..setLowBalWarn(false)
        ..setLowBalDays(7)
        ..setLowBalNotify(true);
      expect(app.s.settings.extra, containsPair(kLowBalWarnKey, false));
      expect(app.s.settings.extra, containsPair(kLowBalDaysKey, 7));
      p
        ..setLowBalWarn(true)
        ..setLowBalDays(4)
        ..setLowBalNotify(false);
      expect(p.lowBalDays, 3, reason: 'not a choice: back to the default');
      for (final k in [kLowBalWarnKey, kLowBalDaysKey, kLowBalNotifyKey]) {
        expect(app.s.settings.extra.containsKey(k), isFalse, reason: k);
      }
      app.s.settings.extra[kLowBalDaysKey] = 'x';
      app.s.settings.extra[kLowBalSentKey] = {'a|2026-12-01': 5, 'bad': 'x', 3: 4};
      expect(p.lowBalDays, 3);
      expect(p.lowBalSent, {'a|2026-12-01': 5});
      app.dispose();
    });
  });

  group('notifications', () {
    late int Function() realNow;
    setUp(() {
      realNow = nowMs;
      nowMs = () => now;
    });
    tearDown(() => nowMs = realNow);

    AppState start(_FakeAlerts f, List<Task> tasks) => AppState(f, GoogleAuth())
      ..s.events = []
      ..s.tasks = tasks
      ..s.money = money()
      ..s.settings.notify = true
      ..s.settings.logReminder = false;

    List<Alert> lows(_FakeAlerts f) => f.last.where((a) => a.kind == kLowBalKind).toList();
    Future<void> settle(WidgetTester tester) => tester.pump(const Duration(seconds: 1));
    Future<void> done(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    testWidgets('off by default; once on, one per occurrence, never again once shown', (tester) async {
      final f = _FakeAlerts();
      final app = start(f, [bill('rent', 18, 8000), bill('wifi', 19, 3000)])..save();
      await settle(tester);
      expect(lows(f), isEmpty);

      app.moneyPrefs.setLowBalNotify(true);
      await settle(tester);
      expect(lows(f).single.at, at(17, 9));
      expect(lows(f).single.title, 'Low balance for Wifi');
      expect(app.moneyPrefs.lowBalSent, {'wifi|2026-12-19': at(17, 9)});

      // More edits before it shows: still the one, at the same moment.
      app.s.tasks.add(bill('gym', 25, 500));
      app.save();
      await settle(tester);
      expect(lows(f).single.at, at(17, 9));

      // Shown: no more for this occurrence, whatever else changes.
      nowMs = () => at(17, 10);
      app.resumed();
      await settle(tester);
      expect(lows(f), isEmpty);
      app.save();
      await settle(tester);
      expect(lows(f), isEmpty);
      expect(app.moneyPrefs.lowBalSent.keys, ['wifi|2026-12-19']);
      await done(tester, app);
    });

    testWidgets('topped up before it shows: dropped; turned off: dropped', (tester) async {
      final f = _FakeAlerts();
      final app = start(f, [bill('wifi', 19, 11000)]);
      app.moneyPrefs.setLowBalNotify(true);
      await settle(tester);
      expect(lows(f), hasLength(1));

      app.s.money.txns.add(
        Txn(id: 'in', title: 'In', cat: 'inc-other', at: now, amount: r(5000), type: 'income', acct: 'hdfc'),
      );
      app.save();
      await settle(tester);
      expect(lows(f), isEmpty);
      expect(app.moneyPrefs.lowBalSent, isEmpty);

      app.s.money.txns.removeWhere((t) => t.id == 'in');
      app.save();
      await settle(tester);
      expect(lows(f), hasLength(1));
      app.moneyPrefs.setLowBalNotify(false);
      await settle(tester);
      expect(lows(f), isEmpty);
      expect(app.moneyPrefs.lowBalSent, isEmpty);
      await done(tester, app);
    });

    testWidgets('takes the place of the same moment’s bill heads-up; App lock and Hide amounts', (tester) async {
      final f = _FakeAlerts();
      final app = start(f, [bill('wifi', 17, 11000)]);
      app.moneyPrefs.setLowBalNotify(true);
      await settle(tester);
      expect(lows(f).single.at, at(17, 9));
      expect(f.last.where((a) => a.title == 'Bill due today: Wifi'), isEmpty);
      expect(lows(f).single.body, startsWith('Due today · ₹11,000 from HDFC'));

      app.moneyPrefs.setHideAmountsByDefault(true);
      await settle(tester);
      expect(lows(f).single.body, isNot(contains('11,000')));

      app.s.settings.extra['appLock'] = true;
      app.save();
      await settle(tester);
      expect(lows(f).single.title, 'Low balance before a bill');
      expect(lows(f).single.body, isNot(contains('HDFC')));
      await done(tester, app);
    });

    testWidgets('net worth hidden with the eye: amounts masked, and back when shown', (tester) async {
      final f = _FakeAlerts();
      final app = start(f, [bill('wifi', 19, 11000)]);
      app.moneyPrefs.setLowBalNotify(true);
      await settle(tester);
      expect(lows(f).single.body, contains('11,000'));

      app.toggleHideNet();
      await settle(tester);
      expect(lows(f).single.body, contains(maskedAmount('₹')));
      expect(lows(f).single.body, isNot(contains('11,000')));
      expect(lows(f).single.body, isNot(contains('10,000')));

      app.toggleHideNet();
      await settle(tester);
      expect(lows(f).single.body, contains('11,000'));
      await done(tester, app);
    });

    testWidgets('a full week of reminders doesn’t push it or the summaries out', (tester) async {
      final f = _FakeAlerts();
      final app = start(f, [bill('wifi', 19, 11000)])
        ..s.events = [
          for (var i = 0; i < 80; i++)
            Event(id: 'e$i', title: 'E$i', cat: 'E', start: at(16, 12, 30) + i * kMin, end: at(16, 23)),
        ];
      app.summaryPrefs
        ..setMorning(true)
        ..setEvening(true);
      app.moneyPrefs.setLowBalNotify(true);
      await settle(tester);
      expect(f.last, hasLength(kMaxScheduledAlerts));
      expect(f.last.where((a) => a.kind == 'summary'), hasLength(2));
      expect(lows(f).single.at, at(17, 9));
      await done(tester, app);
    });
  });

  group('on screen', () {
    late int Function() realNow;
    late AppState app;
    setUp(() {
      realNow = nowMs;
      nowMs = () => now;
      app = AppState(_FakeAlerts(), GoogleAuth())
        ..s.events = []
        ..s.settings.notify = false
        ..s.money = money()
        ..s.tasks = [bill('rent', 16, 8000), bill('wifi', 19, 3000)]
        ..sel = '2026-12-16';
      for (final t in app.s.tasks) {
        t.cat = app.s.lines.first.id;
      }
    });
    tearDown(() => nowMs = realNow);

    Future<void> pump(WidgetTester tester, Pal pal, Widget body, {double scale = 1}) async {
      await tester.binding.setSurfaceSize(const Size(412, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: PalScope(pal: pal, child: w!),
            ),
            home: Scaffold(body: body),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
    }

    Future<void> done(WidgetTester tester) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    for (final (name, pal) in [('light', Pal.lightPal), ('dark', Pal.dark)]) {
      testWidgets('on the bill in Tasks and on Today ($name)', (tester) async {
        await pump(tester, pal, ListView(children: [for (final t in app.s.tasks) TaskRow(task: t)]));
        expect(find.byType(LowBalanceNote), findsOneWidget);
        expect(find.text('Low balance · HDFC ₹10,000 · ₹1,000 short'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            RegExp(r'Warning: low balance\. HDFC has ₹10,000, ₹8,000 of it for earlier bills; ₹1,000 short\.'),
          ),
          findsOneWidget,
        );
        final text = tester.widget<Text>(find.text('Low balance · HDFC ₹10,000 · ₹1,000 short'));
        expect(text.style!.color, pal.amber);

        await pump(tester, pal, const TodayView());
        expect(find.text('LOW BALANCE'), findsOneWidget, reason: 'wifi is due Saturday, not under TO DO');
        expect(find.text('Wifi'), findsOneWidget);
        expect(find.byType(LowBalanceNote), findsOneWidget);
        await done(tester);
      });
    }

    testWidgets('balances hidden, the setting off, and large text', (tester) async {
      app.s.settings.hideNet = true;
      await pump(tester, Pal.dark, ListView(children: [for (final t in app.s.tasks) TaskRow(task: t)]), scale: 2);
      expect(find.text('Low balance · HDFC may not cover it'), findsOneWidget);
      expect(tester.takeException(), isNull);

      app.moneyPrefs.setLowBalWarn(false);
      await tester.pump();
      expect(find.byType(LowBalanceNote), findsNothing);
      await pump(tester, Pal.dark, const TodayView());
      expect(find.text('LOW BALANCE'), findsNothing);
      await done(tester);
    });

    testWidgets('Money settings: the warning, its window and the notification', (tester) async {
      app.s.settings.notify = true;
      await pump(tester, Pal.dark, const MoneySettingsPage());
      await tester.pumpAndSettle();
      Future<void> show(String label) async {
        await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      }

      await show('Check bills due within');
      expect(find.text('Low-balance bill warning'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      await tester.tap(find.text('Check bills due within'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5 days').last);
      await tester.pumpAndSettle();
      expect(app.moneyPrefs.lowBalDays, 5);

      await show('Low balance before a bill');
      await tester.tap(find.text('Low balance before a bill'));
      await tester.pumpAndSettle();
      expect(app.moneyPrefs.lowBalNotify, isTrue);
      await done(tester);
    });
  });
}
