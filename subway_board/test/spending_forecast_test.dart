// Spending forecast: the month-end projection under the spending pace chart.
// Its maths on top of MonthStats (cycle start days, bills paid and still due,
// transfers and goal moves left out, no budget, the first days of a cycle,
// over / under / about even), and the line on the Money tab in light and dark.
// Times are local (the tests run in India time, as CI does).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/forecast.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/money_forecast.dart';
import 'package:subwayboard/ui/money_sections.dart';
import 'package:subwayboard/ui/theme.dart';

int at(int m, int d, [int h = 12]) => DateTime(m == 13 ? 2027 : 2026, m == 13 ? 1 : m, d, h).millisecondsSinceEpoch;

/// ₹ in minor units.
int r(int rupees) => rupees * 100;

Txn spend(String id, int when, int rupees, {String? task, String type = 'spend', String cat = 'food'}) =>
    Txn(id: id, title: id, cat: cat, at: when, amount: r(rupees), type: type, task: task);

Task bill(String id, String due, int rupees, {bool done = false}) =>
    Task(id: id, title: id, cat: 'A', due: due, amount: r(rupees), done: done);

SpendForecast? forecast(Money m, List<Task> tasks, int now, {int startDay = 1}) {
  final month0 = cycleMonth(now, startDay: startDay);
  final st = monthStats(m, tasks, month0, now, startDay: startDay);
  return spendForecast(m, st, month0, now, startDay: startDay);
}

/// Wed 16 Dec 2026, noon: day 16 of a calendar-month cycle (15 days after today).
final now = at(12, 16);

/// ₹8,000 day-to-day, a ₹5,000 bill paid, and moves that never count.
Money december({int budget = 30000}) => Money(currency: '₹', budget: r(budget))
  ..goals.add(Goal(id: 'g', name: 'Trip', color: '#1d6cf2'))
  ..txns.addAll([
    spend('groceries', at(12, 2), 5000),
    spend('lunch', at(12, 15), 3000),
    spend('rent', at(12, 1), 5000, task: 'rent'),
    spend('to savings', at(12, 5), 10000, type: 'transfer'),
    Txn(id: 'goal', title: 'goal', cat: 'food', at: at(12, 6), amount: r(2000), type: 'save', goal: 'g'),
    Txn(id: 'adjust', title: 'adjust', cat: 'food', at: at(12, 7), amount: r(4000), type: 'adjust'),
    spend('november', at(11, 30), 9000),
  ]);

final tasks = [
  bill('wifi', '2026-12-20', 3000),
  bill('insurance', '2027-01-05', 9000),
  bill('paid', '2026-12-22', 7000, done: true),
];

void main() {
  group('maths', () {
    test('spent + day-to-day pace × days after today + bills still due', () {
      final f = forecast(december(), tasks, now)!;
      expect(f.spent, r(13000), reason: 'spends and the bill paid; transfers, goal saves, adjustments out');
      expect(f.billsPaid, r(5000));
      expect(f.discretionary, r(8000));
      expect(f.daysGone, 16);
      expect(f.daysAfter, 15);
      expect(f.perDay, r(500));
      expect(f.billsAhead, r(3000), reason: 'only the unpaid bill due this cycle');
      expect(f.projected, r(13000 + 500 * 15 + 3000));
      expect(f.diff, r(-6500));
      expect(forecastHeadline(f, '₹'), 'At this pace you’ll finish ₹6,500 under');
    });

    test('over the budget', () {
      final f = forecast(december(budget: 20000), tasks, now)!;
      expect(f.diff, r(3500));
      expect(forecastHeadline(f, '₹'), 'At this pace you’ll finish ₹3,500 over');
    });

    test('within 2% either way is about on budget', () {
      final f = forecast(december(budget: 23600), tasks, now)!;
      expect(f.even, isTrue);
      expect(forecastHeadline(f, '₹'), 'At this pace you’ll finish about on budget');
    });

    test('bills due later in the cycle count; paid ones and next cycle’s don’t', () {
      final without = forecast(december(), const [], now)!;
      final with_ = forecast(december(), tasks, now)!;
      expect(with_.projected - without.projected, r(3000));
      final overdue = forecast(december(), [...tasks, bill('late', '2026-12-10', 1000)], now)!;
      expect(overdue.billsAhead, r(4000), reason: 'an overdue unpaid bill is still to pay');
    });

    test('a bill paid this cycle doesn’t set the day-to-day pace', () {
      final m = december()..txns.add(spend('big bill', at(12, 14), 16000, task: 'loan'));
      final f = forecast(m, tasks, now)!;
      expect(f.perDay, r(500));
      expect(f.projected, r(29000 + 500 * 15 + 3000));
    });

    test('a spend dated after today counts once and doesn’t set the pace', () {
      final m = Money(currency: '₹', budget: r(40000))
        ..txns.addAll([spend('so far', at(12, 3), 2500), spend('trip', at(12, 28), 15000)]);
      final f = forecast(m, const [], at(12, 5))!;
      expect(f.spent, r(17500));
      expect(f.perDay, r(500));
      expect(f.projected, r(30500));
      // Later today is not the future.
      m.txns.add(spend('dinner', at(12, 5, 21), 500));
      expect(forecast(m, const [], at(12, 5))!.perDay, r(600));
    });

    test('a bill payment dated after today is taken out of the pace once', () {
      final m = december()..txns.add(spend('loan', at(12, 28), 2000, task: 'loan'));
      final f = forecast(m, tasks, now)!;
      expect(f.discretionary, r(8000));
      expect(f.perDay, r(500));
      expect(f.projected, r(15000 + 500 * 15 + 3000));
    });

    test('a cycle starting on the 25th uses its own days and spending', () {
      final m = Money(currency: '₹', budget: r(5000))
        ..txns.addAll([spend('in', at(11, 30), 2200), spend('before', at(11, 20), 1000)]);
      final f = forecast(
        m,
        [bill('due 24th', '2026-12-24', 1500), bill('due 25th', '2026-12-25', 800)],
        now,
        startDay: 25,
      )!;
      expect(f.daysGone, 22, reason: '25 Nov – 16 Dec');
      expect(f.daysAfter, 8, reason: '17 – 24 Dec');
      expect(f.spent, r(2200));
      expect(f.perDay, r(100));
      expect(f.billsAhead, r(1500), reason: 'the 25th is next cycle');
      expect(f.diff, r(2200 + 800 + 1500 - 5000));
    });

    test('nothing in the first three days of a cycle', () {
      final m = december();
      expect(forecast(m, tasks, at(12, 1)), isNull);
      expect(forecast(m, tasks, at(12, 3, 23)), isNull);
      expect(forecast(m, tasks, at(12, 4, 0)), isNotNull);
      expect(forecast(m, tasks, at(12, 27), startDay: 25), isNull, reason: 'day 3 of 25 Dec – 24 Jan');
      expect(forecast(m, tasks, at(12, 28), startDay: 25), isNotNull);
    });

    test('nothing without a budget, or for a cycle that isn’t this one', () {
      expect(forecast(december(budget: 0), tasks, now), isNull);
      final m = december();
      final st = monthStats(m, tasks, at(11, 1, 0), now);
      expect(spendForecast(m, st, monthStart(at(11, 1)), now), isNull);
    });

    test('category limits stand in for the budget, as in MonthStats', () {
      final m = december(budget: 0);
      m.cats.firstWhere((c) => c.id == 'food').budget = r(20000);
      expect(forecast(m, tasks, now)!.budget, r(20000));
    });

    test('rounding and the working', () {
      expect(roundForecast(234567), 230000);
      expect(roundForecast(-4560), -5000);
      expect(roundForecast(99400), 99000);
      final f = forecast(december(), tasks, now)!;
      expect(forecastWorking(f, '₹').split('\n'), [
        'Spent ₹13,000 so far (₹5,000 of it bills)',
        '+ ₹500 a day day-to-day × 15 more days',
        '+ ₹3,000 of bills still due',
        '= ₹23,500 against a ₹30,000 budget.',
        'Transfers, goal savings and repayments aren’t counted.',
      ]);
    });
  });

  group('on the Money tab', () {
    late int Function() realNow;
    late AppState app;
    setUp(() {
      realNow = nowMs;
      nowMs = () => now;
      app = AppState(Alerts(), GoogleAuth())
        ..s.events = []
        ..s.settings.notify = false
        ..s.money = december(budget: 20000)
        ..s.tasks = List.of(tasks);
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
              body: Builder(
                builder: (context) => ListView(children: kSectionBuilders['pace']!(context, MoneyCtx(app), true)),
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
      testWidgets('under the pace chart; tap for the working ($name)', (tester) async {
        await pump(tester, pal);
        expect(find.text('SPENDING PACE'), findsOneWidget);
        expect(find.text('At this pace you’ll finish ₹3,500 over'), findsOneWidget);
        expect(find.textContaining('tap for the working'), findsOneWidget);
        final text = tester.widget<Text>(find.text('At this pace you’ll finish ₹3,500 over'));
        expect(text.style!.color, pal.amber, reason: 'over reads as a warning');
        expect(
          find.bySemanticsLabel('At this pace you’ll finish ₹3,500 over'),
          findsOneWidget,
          reason: 'TalkBack reads the headline as a button',
        );

        await tester.tap(find.byType(ForecastLine));
        await tester.pumpAndSettle();
        expect(find.textContaining('= ₹23,500 against a ₹20,000 budget.'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'^At this pace .* Spent ₹13,000 so far')), findsOneWidget);
        await done(tester);
      });
    }

    testWidgets('hidden early in the cycle and with no budget', (tester) async {
      nowMs = () => at(12, 2);
      await pump(tester, Pal.dark);
      expect(find.byType(ForecastLine), findsNothing);
      await done(tester);
    });

    testWidgets('large text and reduced motion lay out', (tester) async {
      await pump(tester, Pal.lightPal, scale: 1.5, reduce: true);
      await tester.tap(find.byType(ForecastLine));
      await tester.pump();
      expect(find.textContaining('against a ₹20,000 budget'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });
}
