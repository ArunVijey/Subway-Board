// 2.10.0 #3: "Make it a bill · Monthly". A MONEY line that reads like a
// recurring bill offers a one-tap switch to TASK, where the bill path makes it.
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
import 'package:subwayboard/ui/theme.dart';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 25 Nov 2026, 10:00 local.
  final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  AppState fresh() {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    app.s.money
      ..currency = '₹'
      ..accounts = [
        Account(id: 'sbi', name: 'SBI', color: '#1d6cf2'),
        Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e'),
      ];
    return app;
  }

  Future<void> disposeApp(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> openMoney(WidgetTester tester, AppState app) async {
    await tester.binding.setSurfaceSize(const Size(412, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late BuildContext ctx;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pumpAndSettle();
  }

  Future<void> tapIt(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  String field(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField).first).controller!.text;

  final chip = find.byKey(const ValueKey('make-bill'));

  group('shown and hidden', () {
    testWidgets('an amount and a repeat word: the chip, with the repeat', (tester) async {
      final app = fresh();
      await openMoney(tester, app);
      await type(tester, 'rent 15000 1st monthly');
      expect(find.text('Make it a bill · Monthly'), findsOneWidget);
      expect(find.bySemanticsLabel('Make it a bill that repeats monthly, in tasks'), findsOneWidget);
      await type(tester, 'netflix 649 every month');
      expect(find.text('Make it a bill · Monthly'), findsOneWidget);
      await type(tester, 'gym fee 1200 weekly');
      expect(find.text('Make it a bill · Weekly'), findsOneWidget);
      await type(tester, 'insurance 24000 yearly');
      expect(find.text('Make it a bill · Yearly'), findsOneWidget);
      await disposeApp(tester, app);
    });

    testWidgets('no repeat word, no amount, or income: no chip', (tester) async {
      final app = fresh();
      await openMoney(tester, app);
      for (final s in ['rent 15000 1st', 'lunch 180', 'rent monthly', 'salary 50000 monthly', '+5000 monthly']) {
        await type(tester, s);
        expect(chip, findsNothing, reason: s);
      }
      await disposeApp(tester, app);
    });

    testWidgets('the chip shares the amount row: the sheet keeps its height', (tester) async {
      final app = fresh();
      await openMoney(tester, app);
      await type(tester, 'rent 15000 1st');
      final sheetTop = tester.getTopLeft(find.byType(TextField).first).dy;
      await type(tester, 'rent 15000 1st monthly');
      expect(chip, findsOneWidget);
      expect(tester.getTopLeft(find.byType(TextField).first).dy, sheetTop);
      // Amount and chip on one line.
      expect(tester.getCenter(chip).dy, closeTo(tester.getCenter(find.text('₹15,000')).dy, 1));
      await disposeApp(tester, app);
    });
  });

  testWidgets('not tapped: MONEY logs the spend as it always has', (tester) async {
    final app = fresh();
    await openMoney(tester, app);
    await type(tester, 'rent 15000 1st monthly');
    await tapIt(tester, find.textContaining('LOG ₹15,000'));
    expect(app.s.tasks, isEmpty);
    final x = app.s.money.txns.single;
    expect(x.amount, 1500000);
    // The repeat word was never read in MONEY; it stays in the title, as before.
    expect(x.title, 'rent monthly');
    expect(dstr(x.at), '2026-11-01', reason: 'MONEY reads "1st" as the last one');
    await disposeApp(tester, app);
  });

  testWidgets('tapped: TASK with the text, and the bill it makes', (tester) async {
    final app = fresh();
    await openMoney(tester, app);
    await type(tester, 'rent 15000 1st monthly');
    await tapIt(tester, find.bySemanticsLabel('Cash')); // the account picked by hand
    await tapIt(tester, chip);
    expect(field(tester), 'rent 15000 1st monthly', reason: 'the text is kept');
    expect(find.text('Monthly'), findsOneWidget, reason: 'the Repeat tool');
    await tapIt(tester, find.textContaining('ADD BILL · ₹15,000'));
    expect(app.s.money.txns, isEmpty, reason: 'nothing logged until it is paid');
    final t = app.s.tasks.single;
    expect(t.title, 'rent');
    expect(t.amount, 1500000);
    expect(t.repeat, 'monthly');
    expect(t.due, '2026-12-01', reason: 'TASK reads "1st" as the next one');
    expect(t.mcat, 'bills');
    expect(t.acct, 'cash');
    await disposeApp(tester, app);
  });

  testWidgets('a category picked by hand rides along', (tester) async {
    final app = fresh();
    await openMoney(tester, app);
    await type(tester, 'netflix 649 every month');
    await tapIt(tester, find.text('Fun').first);
    await tapIt(tester, chip);
    await tapIt(tester, find.textContaining('ADD BILL'));
    final t = app.s.tasks.single;
    expect(t.title, 'netflix');
    expect(t.amount, 64900);
    expect(t.repeat, 'monthly');
    expect(t.mcat, 'fun');
    await disposeApp(tester, app);
  });

  testWidgets('a small amount TASK would not read keeps its amount', (tester) async {
    final app = fresh();
    await openMoney(tester, app);
    await type(tester, 'icloud 75 monthly');
    await tapIt(tester, chip);
    expect(field(tester), 'icloud ₹75 monthly');
    await tapIt(tester, find.textContaining('ADD BILL'));
    final t = app.s.tasks.single;
    expect(t.title, 'icloud');
    expect(t.amount, 7500);
    expect(t.repeat, 'monthly');
    await disposeApp(tester, app);
  });

  testWidgets('TASK: a repeating line is a bill, so no "Log as spend" back', (tester) async {
    final app = fresh();
    app.saveTxn(Txn(id: 'r', title: 'rent', cat: 'bills', at: t0 - kDay, amount: 1500000));
    await openMoney(tester, app);
    await type(tester, 'rent 15000 1st monthly');
    await tapIt(tester, chip);
    expect(find.textContaining('Log as spend'), findsNothing);
    await disposeApp(tester, app);
  });
}
