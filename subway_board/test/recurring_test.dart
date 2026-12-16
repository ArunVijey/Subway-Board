// Recurring spend detection: spends on a steady beat that aren't a bill yet.
// The rules (monthly with drift and month ends, weekly, yearly, the amount
// tolerance, too few, irregular, titles that differ only in case, emoji or
// numbers, existing bills, moves and income left out), "Not a bill" and when
// it comes back, the setting, LOOKS RECURRING on the Money tab in light and
// dark, "Make it a bill" through quick add, and a speed check.
// Times are local (the tests run in India time, as CI does).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/recurring.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/money_sections.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/theme.dart';

int at(int y, int m, int d, [int h = 12]) => DateTime(y, m, d, h).millisecondsSinceEpoch;

/// ₹ in minor units.
int r(int rupees) => rupees * 100;

Txn sp(
  String title,
  int when,
  int rupees, {
  String type = 'spend',
  String? task,
  String cat = 'fun',
  String acct = 'sbi',
  String goal = '',
}) =>
    Txn(id: uid(), title: title, cat: cat, at: when, amount: r(rupees), type: type, task: task, acct: acct, goal: goal);

/// Wed 16 Dec 2026, noon.
final now = at(2026, 12, 16);

Money money(List<Txn> txns) => Money(currency: '₹')
  ..accounts = [Account(id: 'sbi', name: 'SBI', color: '#1d6cf2')]
  ..txns.addAll(txns);

List<Recurring> detect(List<Txn> txns, {List<Task> tasks = const [], int? when}) =>
    detectRecurring(money(txns), tasks, now: when ?? now);

/// Netflix, ₹649, on the 5th give or take a couple of days.
List<Txn> netflix() => [
  sp('Netflix', at(2026, 9, 5), 649),
  sp('Netflix', at(2026, 10, 7), 649),
  sp('Netflix', at(2026, 11, 4), 649),
  sp('Netflix', at(2026, 12, 6), 649),
];

void main() {
  group('monthly', () {
    test('day drift within ±3 days: the day it keeps to, the next one, account and category', () {
      final x = detect(netflix()).single;
      expect(x.key, 'netflix');
      expect(x.title, 'Netflix');
      expect(x.every, RecurEvery.monthly);
      expect(x.amount, r(649));
      expect(x.count, 4);
      expect(x.last, '2026-12-06');
      expect(x.next, '2027-01-05', reason: 'the median day, 5th');
      expect(x.cat, 'fun');
      expect(x.acct, 'sbi');
    });

    test('more than 3 days off breaks the run', () {
      final txns = netflix()..[1] = sp('Netflix', at(2026, 10, 12), 649);
      expect(detect(txns), isEmpty, reason: 'only Nov and Dec are left in a row');
    });

    test('month ends: 31st → 30th → 31st is one schedule', () {
      final x = detect([
        sp('Rent', at(2026, 8, 31), 15000),
        sp('Rent', at(2026, 9, 30), 15000),
        sp('Rent', at(2026, 10, 31), 15000),
        sp('Rent', at(2026, 11, 30), 15000),
      ]).single;
      expect(x.every, RecurEvery.monthly);
      expect(x.next, '2026-12-31');
    });

    test('month ends through February: 31st → 28th, next on the 31st', () {
      final x = detect([
        sp('Rent', at(2026, 12, 31), 15000),
        sp('Rent', at(2027, 1, 31), 15000),
        sp('Rent', at(2027, 2, 28), 15000),
      ], when: at(2027, 3, 10)).single;
      expect(x.count, 3);
      expect(x.next, '2027-03-31');
    });

    test('paid early across the month line (30th for the 1st)', () {
      final x = detect([
        sp('Gym', at(2026, 9, 1), 1200),
        sp('Gym', at(2026, 9, 30), 1200),
        sp('Gym', at(2026, 11, 2), 1200),
        sp('Gym', at(2026, 12, 1), 1200),
      ]).single;
      expect(x.count, 4);
      expect(x.next, '2027-01-01');
    });

    test('an extra charge in between doesn’t break it', () {
      final x = detect([...netflix(), sp('Netflix', at(2026, 11, 20), 199)]).single;
      expect(x.count, 4);
      expect(x.amount, r(649));
    });

    test('stopped: the next date passed more than 10 days ago', () {
      final old = [for (final t in netflix().take(3)) t];
      expect(detect(old), isEmpty, reason: 'expected 5 Dec, now 16 Dec');
      expect(detect(old, when: at(2026, 12, 15)), hasLength(1), reason: 'within the grace');
    });
  });

  test('weekly: 4 in a row (±1 day); 3 is too few', () {
    final yoga = [
      sp('Yoga class', at(2026, 11, 21), 500),
      sp('Yoga class', at(2026, 11, 28), 500),
      sp('Yoga class', at(2026, 12, 6), 500), // a Sunday, one day late
      sp('Yoga class', at(2026, 12, 12), 500),
    ];
    final x = detect(yoga).single;
    expect(x.every, RecurEvery.weekly);
    expect(x.next, '2026-12-19');
    expect(detect(yoga.sublist(1)), isEmpty);
  });

  test('daily at one price is not "weekly"', () {
    expect(detect([for (var d = 0; d < 40; d++) sp('Coffee', at(2026, 11, 6 + d), 150)]), isEmpty);
  });

  test('yearly: three renewals (±7 days)', () {
    final x = detect([
      sp('Car insurance', at(2024, 1, 10), 24000, cat: 'bills'),
      sp('Car insurance', at(2025, 1, 14), 24000, cat: 'bills'),
      sp('Car insurance', at(2026, 1, 8), 24000, cat: 'bills'),
    ]).single;
    expect(x.every, RecurEvery.yearly);
    expect(x.next, '2027-01-08');
    expect(detect([sp('Gift', at(2025, 1, 8), 2000), sp('Gift', at(2026, 1, 8), 2000)]), isEmpty);
  });

  group('amounts', () {
    test('within 5% of the latest is the same; the latest is what it shows', () {
      final txns = netflix()..[3] = sp('Netflix', at(2026, 12, 6), 680);
      final x = detect(txns).single;
      expect(x.amount, r(680));
      expect(recurSameAmount(r(649), r(680)), isTrue);
    });

    test('more than 5% apart is not the same', () {
      final txns = [
        sp('Netflix', at(2026, 10, 5), 649),
        sp('Netflix', at(2026, 11, 5), 649),
        sp('Netflix', at(2026, 12, 5), 700),
      ];
      expect(detect(txns), isEmpty);
      expect(recurSameAmount(1100, 1000), isTrue, reason: '10%, but never less than ₹1');
    });
  });

  test('too few and irregular: nothing', () {
    expect(detect(netflix().sublist(2)), isEmpty);
    expect(
      detect([
        sp('Haircut', at(2026, 8, 5), 300),
        sp('Haircut', at(2026, 9, 20), 300),
        sp('Haircut', at(2026, 10, 2), 300),
        sp('Haircut', at(2026, 12, 6), 300),
      ]),
      isEmpty,
    );
  });

  test('titles differing in case, emoji, punctuation and numbers are one group', () {
    final x = detect([
      sp('Netflix', at(2026, 9, 5), 649),
      sp('NETFLIX 🎬', at(2026, 10, 5), 649),
      sp('netflix.', at(2026, 11, 5), 649),
      sp('Netflix #4', at(2026, 12, 5), 649),
    ]).single;
    expect(x.key, 'netflix');
    expect(x.title, 'Netflix #4', reason: 'as last typed');
    expect(detect([...netflix(), sp('Spotify', at(2026, 12, 6), 649)]), hasLength(1));
  });

  test('spends with no words in the title group by category', () {
    final x = detect([sp('🎬', at(2026, 10, 9), 199), sp('', at(2026, 11, 9), 199), sp('#12', at(2026, 12, 9), 199)])
        .single;
    expect(x.key, '#fun');
  });

  group('already a bill', () {
    Task bill(String title, {String repeat = 'monthly', String mcat = '', int amount = 649, bool done = false}) => Task(
      id: uid(),
      title: title,
      cat: 'A',
      due: '2027-01-05',
      repeat: repeat,
      amount: r(amount),
      mcat: mcat,
      done: done,
    );

    test('a bill with the same name, or one naming it in other words', () {
      expect(detect(netflix(), tasks: [bill('Netflix')]), isEmpty);
      expect(detect(netflix(), tasks: [bill('Pay netflix premium')]), isEmpty);
      expect(detect(netflix(), tasks: [bill('Net')]), hasLength(1), reason: 'not a whole-word match');
    });

    test('same category, amount and beat under another name', () {
      expect(detect(netflix(), tasks: [bill('TV', mcat: 'fun')]), isEmpty);
      expect(
        detect(
          netflix(),
          tasks: [bill('TV', mcat: 'fun', repeat: 'weekly')],
        ),
        hasLength(1),
      );
      expect(detect(netflix(), tasks: [bill('TV', mcat: 'fun', amount: 999)]), hasLength(1));
    });

    test('a one-off bill already paid doesn’t count; to-dos without an amount aren’t bills', () {
      expect(detect(netflix(), tasks: [bill('Netflix', repeat: '', done: true)]), hasLength(1));
      expect(detect(netflix(), tasks: [bill('Netflix', amount: 0)]), hasLength(1));
    });

    test('payments a bill logged are never counted', () {
      expect(detect([for (final t in netflix()) t..task = 'bill-1']), isEmpty);
    });
  });

  test('transfers, income, refunds, goal saves and repayments are left out', () {
    for (final type in ['transfer', 'income', 'refund', 'save', 'repay', 'adjust', 'lent', 'borrowed']) {
      final txns = [for (final t in netflix()) t..type = type];
      expect(detect(txns), isEmpty, reason: type);
    }
    expect(detect([for (final t in netflix()) t..goal = 'g']), isEmpty);
  });

  group('Not a bill', () {
    final x = detect(netflix()).single;

    test('stays dismissed until the beat or the amount (>10%) changes', () {
      final no = recurDismiss({}, x, now);
      expect(recurDismissed(x, no), isTrue);
      Recurring like({RecurEvery? every, int? amount}) => Recurring(
        key: x.key,
        title: x.title,
        every: every ?? x.every,
        amount: amount ?? x.amount,
        count: 3,
        cat: x.cat,
        acct: x.acct,
        last: x.last,
        next: x.next,
      );
      expect(recurDismissed(like(amount: r(699)), no), isTrue, reason: '+7.7%');
      expect(recurDismissed(like(amount: r(749)), no), isFalse, reason: '+15%: a new price');
      expect(recurDismissed(like(every: RecurEvery.weekly), no), isFalse);
    });

    test('kept small: at most 40, none older than two years', () {
      var no = <String, RecurNo>{'ancient': RecurNo('monthly', 100, now - 800 * kDay)};
      for (var i = 0; i < 50; i++) {
        no = recurDismiss(
          no,
          Recurring(
            key: 'k$i',
            title: 'k$i',
            every: RecurEvery.monthly,
            amount: 100,
            count: 3,
            cat: 'fun',
            acct: '',
            last: '',
            next: '',
          ),
          now + i,
        );
      }
      expect(no, hasLength(kRecurNoMax));
      expect(no.containsKey('ancient'), isFalse);
      expect(no.containsKey('k49'), isTrue);
      expect(no.containsKey('k0'), isFalse, reason: 'the oldest go first');
    });

    test('saved in settings, read back after a restart; bad entries dropped', () {
      final app = AppState(Alerts(), GoogleAuth())..s.money = money(netflix());
      addTearDown(app.dispose);
      final realNow = nowMs;
      nowMs = () => now;
      addTearDown(() => nowMs = realNow);
      expect(app.recurringSuggestions(), hasLength(1));
      app.dismissRecurring(app.recurringSuggestions().single);
      expect(app.recurringSuggestions(), isEmpty);
      expect(app.recurringSpends(), hasLength(1), reason: 'still found, just not shown');
      final saved = jsonDecode(jsonEncode(app.s.settings.extra)) as Map<String, Object?>;
      final back = recurNoFrom(saved[kRecurNoKey]);
      expect(back['netflix']?.every, 'monthly');
      expect(back['netflix']?.amount, r(649));
      expect(
        recurNoFrom({
          'x': 'bad',
          'y': {'e': 1},
        }),
        isEmpty,
      );
      app.moneyPrefs.undismissRecur('netflix');
      expect(app.recurringSuggestions(), hasLength(1), reason: 'UNDO');
      app.dismissRecurring(app.recurringSuggestions().single);
      // A price rise brings it back, once the new price is a pattern of its own.
      nowMs = () => at(2027, 1, 6);
      app.s.money.txns.add(sp('Netflix', at(2027, 1, 5), 799));
      app.save();
      expect(app.recurringSuggestions(), isEmpty, reason: 'one at the new price is no pattern yet');
      nowMs = () => at(2027, 3, 6);
      app.s.money.txns.addAll([sp('Netflix', at(2027, 2, 5), 799), sp('Netflix', at(2027, 3, 5), 799)]);
      app.save();
      expect(app.recurringSuggestions().single.amount, r(799));
    });

    test('the setting turns suggestions off (default on, saves nothing)', () {
      final app = AppState(Alerts(), GoogleAuth())..s.money = money(netflix());
      addTearDown(app.dispose);
      final realNow = nowMs;
      nowMs = () => now;
      addTearDown(() => nowMs = realNow);
      expect(app.moneyPrefs.recurOn, isTrue);
      expect(app.s.settings.extra.containsKey(kRecurOffKey), isFalse);
      app.moneyPrefs.setRecurOn(false);
      expect(app.recurringSuggestions(), isEmpty);
      app.moneyPrefs.setRecurOn(true);
      expect(app.s.settings.extra.containsKey(kRecurOffKey), isFalse);
      expect(app.recurringSuggestions(), hasLength(1));
    });
  });

  test('the bill line quick add reads', () {
    final x = detect(netflix()).single;
    expect(recurBillText(x, '₹'), 'Netflix ₹649');
    expect(recurBillText(x, 'AED '), 'Netflix 649/-');
  });

  test('speed: 5,000 transactions in well under a frame budget per change, and kept', () {
    final rnd = [for (var i = 0; i < 5000; i++) (i * 7919) % 997];
    final txns = <Txn>[
      for (var i = 0; i < 4900; i++)
        sp(['Lunch', 'Uber', 'Groceries', 'Coffee', 'Shop ${i % 300}'][i % 5], now - (i % 700) * kDay, 50 + rnd[i]),
      for (var g = 0; g < 4; g++)
        for (var mo = 0; mo < 24; mo++) sp('Sub ${'ABCD'[g]}', at(2025, 1 + mo, 8 + g), 100 + g),
    ];
    final m = money(txns);
    detectRecurring(m, const [], now: now); // warm up
    final sw = Stopwatch()..start();
    final found = detectRecurring(m, const [], now: now);
    sw.stop();
    expect(found.map((x) => x.key), containsAll(['sub a', 'sub b', 'sub c', 'sub d']));
    expect(sw.elapsedMilliseconds, lessThan(250), reason: 'took ${sw.elapsedMilliseconds} ms');

    final app = AppState(Alerts(), GoogleAuth())..s.money = m;
    addTearDown(app.dispose);
    expect(identical(app.recurringSpends(), app.recurringSpends()), isTrue, reason: 'worked out once per change');
  });

  group('LOOKS RECURRING on the Money tab', () {
    late int Function() realNow;
    late AppState app;
    setUp(() {
      clearQuickDraft();
      realNow = nowMs;
      nowMs = () => now;
      app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.tasks = []
        ..s.settings.notify = false
        ..s.money = money(netflix());
      app.moneyMonth = cycleMonth(now);
    });
    tearDown(() => nowMs = realNow);

    Future<void> pump(WidgetTester tester, Pal pal, {double scale = 1, bool reduce = false}) async {
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: reduce),
              child: PalScope(pal: pal, child: w!),
            ),
            home: Scaffold(
              body: Consumer<AppState>(
                builder: (context, a, _) => ListView(children: kSectionBuilders['bills']!(context, MoneyCtx(a), true)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    for (final (name, pal) in [('light', Pal.lightPal), ('dark', Pal.dark)]) {
      testWidgets('title, amount, beat, next date and account; read as one ($name)', (tester) async {
        await pump(tester, pal);
        expect(find.text('LOOKS RECURRING'), findsOneWidget);
        expect(find.text('Netflix'), findsOneWidget);
        expect(find.text('₹649'), findsOneWidget);
        expect(find.text('Monthly · next Jan 5, 2027 · SBI'), findsOneWidget);
        expect(find.text('Make it a bill'), findsOneWidget);
        expect(find.text('Not a bill'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Looks recurring: Netflix, ₹649, monthly, next Jan 5, 2027, from SBI. Seen 4 times.'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Make Netflix a bill that repeats monthly'), findsOneWidget);
        expect(find.bySemanticsLabel('Not a bill: stop suggesting Netflix'), findsOneWidget);
        await done(tester);
      });
    }

    testWidgets('amounts hide with net worth', (tester) async {
      app.s.settings.hideNet = true;
      await pump(tester, Pal.dark);
      expect(find.text('₹649'), findsNothing);
      expect(find.text('₹ ••••••'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Netflix, amount hidden')), findsOneWidget);
      await done(tester);
    });

    testWidgets('Not a bill: gone, remembered, and UNDO brings it back', (tester) async {
      await pump(tester, Pal.lightPal);
      await tester.tap(find.text('Not a bill'));
      await tester.pumpAndSettle();
      expect(find.text('LOOKS RECURRING'), findsNothing);
      expect(app.moneyPrefs.recurNo.keys, ['netflix']);
      expect(app.toast?.text, 'Won’t suggest it again');
      app.toast!.action!.fn();
      await tester.pumpAndSettle();
      expect(find.text('LOOKS RECURRING'), findsOneWidget);
      await done(tester);
    });

    testWidgets('Make it a bill: quick add in TASK, filled in; the bill it adds; then gone', (tester) async {
      await pump(tester, Pal.dark);
      await tester.tap(find.text('Make it a bill'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField).first).controller!.text;
      expect(field, 'Netflix ₹649');
      expect(find.text('Monthly'), findsWidgets, reason: 'the Repeat tool');
      final add = find.textContaining('ADD BILL · ₹649');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      final t = app.s.tasks.single;
      expect(t.title, 'Netflix');
      expect(t.amount, r(649));
      expect(t.repeat, 'monthly');
      expect(t.due, '2027-01-05');
      expect(t.mcat, 'fun');
      expect(t.acct, 'sbi');
      expect(app.s.money.txns, hasLength(4), reason: 'nothing logged until it is paid');
      expect(app.recurringSuggestions(), isEmpty);
      expect(find.text('LOOKS RECURRING'), findsNothing);
      await done(tester);
    });

    testWidgets('a kept draft and its note stay out of the bill, and stay kept', (tester) async {
      await pump(tester, Pal.lightPal);
      final context = tester.element(find.text('LOOKS RECURRING'));
      unawaited(resumeQuickAdd(context, QMode.spend, 'lunch 120', 'with Sam'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(TextField).first)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make it a bill'));
      await tester.pumpAndSettle();
      final add = find.textContaining('ADD BILL · ₹649');
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(app.s.tasks.single.title, 'Netflix');
      expect(app.s.tasks.single.notes, isEmpty);
      unawaited(openQuickAdd(context));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'lunch 120');
      Navigator.of(tester.element(find.byType(TextField).first)).pop();
      await tester.pumpAndSettle();
      clearQuickDraft();
      await done(tester);
    });

    testWidgets('closed without adding: still suggested', (tester) async {
      await pump(tester, Pal.dark);
      await tester.tap(find.text('Make it a bill'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(TextField).first)).pop();
      await tester.pumpAndSettle();
      expect(app.s.tasks, isEmpty);
      expect(find.text('LOOKS RECURRING'), findsOneWidget);
      await done(tester);
    });

    testWidgets('off in settings: nothing', (tester) async {
      app.moneyPrefs.setRecurOn(false);
      await pump(tester, Pal.dark);
      expect(find.text('LOOKS RECURRING'), findsNothing);
      await done(tester);
    });

    testWidgets('Money settings: the switch, and bringing dismissed ones back', (tester) async {
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      app.dismissRecurring(app.recurringSuggestions().single);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: const MaterialApp(
            home: PalScope(pal: Pal.lightPal, child: MoneySettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> show(String label) async {
        await tester.scrollUntilVisible(find.text(label), 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
      }

      await show('Dismissed as not a bill');
      await tester.tap(find.text('Dismissed as not a bill'));
      await tester.pumpAndSettle();
      expect(app.moneyPrefs.recurNo, isEmpty);
      expect(find.text('Dismissed as not a bill'), findsNothing);
      await show('Spot recurring spends');
      await tester.tap(find.text('Spot recurring spends'));
      await tester.pumpAndSettle();
      expect(app.moneyPrefs.recurOn, isFalse);
      expect(app.s.settings.extra[kRecurOffKey], isTrue);
      await done(tester);
    });

    testWidgets('large text and reduced motion lay out', (tester) async {
      await pump(tester, Pal.lightPal, scale: 2, reduce: true);
      expect(find.text('LOOKS RECURRING'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });
}
