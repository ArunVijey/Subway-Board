// Fixes from the independent 2.9.4 audit (released as 2.9.5).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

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
}
