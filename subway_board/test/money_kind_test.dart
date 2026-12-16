// v2.4.1: a day's net in the Money list, Spend / Income / Transfer right in
// the + sheet, and the sheet keeping one height across Task, Event and Money.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState fresh() {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    final m = app.s.money;
    m.cats.add(MCat(id: 'dining', name: 'Dining', emoji: '🍔', color: '#ff8a00'));
    m.accounts.addAll([
      Account(id: 'slice', name: 'Slice', type: 'credit', color: '#f87171'),
      Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e'),
    ]);
    m.defaultAcct = 'slice';
    return app;
  }

  group('day net', () {
    final m = fresh().s.money;
    final at = nowMs();
    Txn spend(int a) => Txn(id: uid(), title: 's', cat: 'dining', at: at, amount: a);

    test('income minus spending, like the screenshot: +1,000 − 1,020 = −20', () {
      final day = [
        spend(1000),
        spend(39000),
        spend(55000),
        spend(5000),
        spend(2000),
        Txn(id: 'i', title: 'Dharanya', cat: m.fallbackIncome, at: at, amount: 100000, income: true),
      ];
      expect(dayNet(day, m), (net: -2000, any: true));
      expect(fmtMoney(dayNet(day, m).net, '₹'), '−₹20');
    });

    test('more in than out is plus', () {
      final day = [
        spend(8600),
        Txn(id: 'i', title: 'Refund', cat: m.fallbackIncome, at: at, amount: 14200, income: true),
      ];
      expect(dayNet(day, m).net, 5600);
      expect(fmtMoney(5600, '₹', sign: true), '+₹56');
    });

    test('a refund gives back; transfers and left-out entries count for nothing', () {
      final day = [
        spend(10000),
        Txn(id: 'r', title: 'Return', cat: 'dining', at: at, amount: 4000, type: 'refund'),
        Txn(
          id: 't',
          title: 'Card bill',
          cat: m.fallbackCat,
          at: at,
          amount: 900000,
          type: 'transfer',
          acct: 'cash',
          to: 'slice',
        ),
        spend(50000)..excluded = true,
      ];
      expect(dayNet(day, m).net, -6000);
    });

    test('a day of only transfers shows nothing; an even day shows ₹0', () {
      final move = Txn(
        id: 't',
        title: 'x',
        cat: m.fallbackCat,
        at: at,
        amount: 500,
        type: 'transfer',
        acct: 'cash',
        to: 'slice',
      );
      expect(dayNet([move], m).any, isFalse);
      final even = [spend(500), Txn(id: 'i', title: 'x', cat: m.fallbackIncome, at: at, amount: 500, income: true)];
      expect(dayNet(even, m), (net: 0, any: true));
    });
  });

  Future<BuildContext> host(WidgetTester tester, AppState app) async {
    await tester.binding.setSurfaceSize(const Size(412, 1800));
    // The view too, so the sheet's height cap is this tall: a capped sheet
    // scrolls its controls (the button stays pinned), which moves TASK.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(412, 1800);
    addTearDown(tester.view.reset);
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
    return ctx;
  }

  Future<void> tapIt(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('income straight from +: one tap on INCOME, no editing afterwards', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Dharanya 1000');
    await tester.pumpAndSettle();
    await tapIt(tester, find.text('INCOME'));
    expect(find.text('INTO ACCOUNT'), findsOneWidget);
    await tapIt(tester, find.textContaining('LOG INCOME ₹1,000'));
    final x = app.s.money.txns.single;
    expect((x.type, x.amount, app.s.money.catOf(x.cat).income), ('income', 100000, true));
    await done(tester, app);
  });

  testWidgets('"+5000 refund" reads as income, and SPEND turns it back', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '+5000 refund');
    await tester.pumpAndSettle();
    expect(find.textContaining('LOG INCOME'), findsOneWidget);
    await tapIt(tester, find.text('SPEND'));
    await tapIt(tester, find.textContaining('LOG ₹5,000'));
    expect(app.s.money.txns.single.type, 'spend');
    await done(tester, app);
  });

  testWidgets('transfer from +: two accounts, never the same one', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Card bill 2000');
    await tester.pumpAndSettle();
    await tapIt(tester, find.text('TRANSFER'));
    // Nothing named: out of cash (not the credit card), into the other one.
    expect(find.text('MOVE ₹2,000 · CASH → SLICE'), findsOneWidget);
    // Slice picked as FROM too: the two swap.
    await tapIt(tester, find.textContaining('Slice').first);
    expect(find.text('MOVE ₹2,000 · SLICE → CASH'), findsOneWidget);
    await tapIt(tester, find.text('MOVE ₹2,000 · SLICE → CASH'));
    final x = app.s.money.txns.single;
    expect((x.type, x.acct, x.to, x.amount, x.title), ('transfer', 'slice', 'cash', 200000, 'Card bill'));
    await done(tester, app);
  });

  testWidgets('a title logged as income before comes up as income', (tester) async {
    final app = fresh();
    final m = app.s.money;
    m.txns.add(
      Txn(
        id: 'd1',
        title: 'Dharanya',
        cat: m.fallbackIncome,
        at: nowMs() - kDay,
        amount: 100000,
        income: true,
        acct: 'cash',
      ),
    );
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Dharanya 1000');
    await tester.pumpAndSettle();
    expect(find.textContaining('LOG INCOME ₹1,000'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Lunch 180');
    await tester.pumpAndSettle();
    expect(find.textContaining('LOG ₹180'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('an account named in the text is used, for spends and transfers', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Lunch 180 cash');
    await tester.pumpAndSettle();
    expect(find.textContaining('· CASH'), findsOneWidget); // not the default Slice
    await tapIt(tester, find.text('TRANSFER'));
    await tester.enterText(find.byType(TextField).first, 'Slice to cash 500');
    await tester.pumpAndSettle();
    expect(find.text('MOVE ₹500 · SLICE → CASH'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Top up to slice 500');
    await tester.pumpAndSettle();
    expect(find.text('MOVE ₹500 · CASH → SLICE'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('the account word is saved as the account, not in the title', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Lunch 180 from cash');
    await tester.pumpAndSettle();
    await tapIt(tester, find.textContaining('LOG ₹180'));
    final x = app.s.money.txns.single;
    expect((x.title, x.acct), ('Lunch', 'cash'));
    await done(tester, app);
  });

  testWidgets('no TRANSFER with only one account', (tester) async {
    final app = fresh();
    app.s.money.accounts.removeLast();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
    expect(find.text('TRANSFER'), findsNothing);
    expect(find.text('INCOME'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('Task, Event and every kind of Money are the same height', (tester) async {
    final app = fresh();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.task));
    await tester.pumpAndSettle();
    double gap() => tester.getTopLeft(find.byType(SheetBtn)).dy - tester.getTopLeft(find.text('TASK')).dy;
    final heights = <String, double>{'task': gap()};
    await tapIt(tester, find.text('EVENT'));
    heights['event'] = gap();
    await tapIt(tester, find.text('MONEY'));
    heights['spend'] = gap();
    await tapIt(tester, find.text('INCOME'));
    heights['income'] = gap();
    await tapIt(tester, find.text('TRANSFER'));
    heights['transfer'] = gap();
    expect(heights.values.toSet(), hasLength(1), reason: '$heights');
    // Event's own tools are there: length and repeat.
    await tapIt(tester, find.text('EVENT'));
    expect(find.text('Length'), findsOneWidget);
    expect(find.text('Repeat'), findsOneWidget);
    await done(tester, app);
  });
}
