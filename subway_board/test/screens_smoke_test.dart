// Every money page and sheet, the search and the whole shell, opened on the
// demo data in dark and light: each draws its key text without an error.
// These screens had no test at all in 2.9.0 (step 0's coverage report).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/demo.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/money_pages.dart';
import 'package:subwayboard/ui/quick_add.dart' show clearQuickDraft;
import 'package:subwayboard/ui/search.dart';
import 'package:subwayboard/ui/shell.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(clearQuickDraft);

  // The app's own fonts, not the test font (whose square glyphs are far wider
  // than Barlow Condensed), so an overflow here is one the phone would show.
  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
      await loader.load();
    }

    await load('BarlowCondensed', [
      'assets/fonts/BarlowCondensed-Bold.ttf',
      'assets/fonts/BarlowCondensed-ExtraBold.ttf',
    ]);
    await load('Inter', ['assets/fonts/Inter.ttf']);
  });

  AppState demoApp() {
    final app = AppState(Alerts(), GoogleAuth())..s = AppData();
    seedDemo(app.s);
    app.s.settings.notify = false;
    return app;
  }

  /// Opens [open] from a button on a blank page and waits for it to settle in.
  Future<AppState> openOn(WidgetTester tester, Pal pal, void Function(BuildContext, AppState) open) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = demoApp();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: pal, child: w!),
          home: Builder(
            builder: (context) => Scaffold(
              backgroundColor: pal.bg,
              body: Center(
                child: TextButton(onPressed: () => open(context, app), child: const Text('OPEN')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    return app;
  }

  Future<void> close(WidgetTester tester, AppState app) async {
    expect(tester.takeException(), isNull);
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  final screens = <String, (void Function(BuildContext, AppState), List<String>)>{
    'goal sheet': ((c, a) => openGoalSheet(c, a.s.money.goals.firstWhere((g) => !g.isLoan)), ['ADD MONEY', 'DETAILS']),
    'new goal': ((c, a) => openGoalSheet(c, null), ['NEW GOAL', 'CREATE GOAL']),
    'loan sheet': ((c, a) => openLoanSheet(c, a.s.money.goals.firstWhere((g) => g.isLoan)), ['REPAYMENT']),
    'new loan': ((c, a) => openLoanSheet(c, null), ['NEW LOAN', 'I LENT', 'ADD LOAN']),
    'trip budget': ((c, a) => openPlanSheet(c, a.s.money.plans.first), [a0]),
    'transactions': ((c, a) => openTxnList(c), ['Transactions'.toUpperCase()]),
    'to review': ((c, a) => openTxnList(c, review: true), ['To review'.toUpperCase()]),
    'accounts': ((c, a) => openAccountsList(c), ['ACCOUNTS', 'NET WORTH', 'ADD ACCOUNT']),
    'account sheet': ((c, a) => openAccountSheet(c, a.s.money.accounts.first), [a1]),
    'categories': ((c, a) => openCategories(c), ['CATEGORIES', 'SPENDING', 'INCOME']),
    'category sheet': ((c, a) => openCatSheet(c, a.s.money.cats.first), ['CATEGORY', 'SAVE']),
    'budget sheet': ((c, a) => openBudgetSheet(c), [a0]),
    'money tab sections': ((c, a) => openSectionsPage(c), ['MONEY TAB', 'SECTIONS SHOWN']),
    'search': ((c, a) => openSearch(c), ['Find anything']),
  };

  for (final (name, pal) in [('dark', Pal.dark), ('light', Pal.lightPal)]) {
    for (final MapEntry(key: screen, value: (open, texts)) in screens.entries) {
      testWidgets('$screen opens ($name)', (tester) async {
        final app = await openOn(tester, pal, open);
        for (final t in texts) {
          if (t.isEmpty) continue;
          expect(find.textContaining(t), findsWidgets, reason: '"$t" on $screen');
        }
        await close(tester, app);
      });
    }
  }

  testWidgets('search finds an event, a task and a transaction', (tester) async {
    final app = await openOn(tester, Pal.dark, (c, a) => openSearch(c));
    await tester.enterText(find.byType(TextField), 'pay');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('TASKS'), findsOneWidget);
    expect(find.text('Pay electricity bill'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'zzzz nothing');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Nothing matches'), findsOneWidget);
    await close(tester, app);
  });

  testWidgets('the whole shell: every tab, then quick add', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = demoApp()..s.settings.welcomed = true;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: Pal.dark, child: w!),
          home: const Shell(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    for (final tab in ['BOARD', 'TASKS', 'MONEY', 'TODAY']) {
      await tester.tap(find.text(tab).last);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(app.tab, tab.toLowerCase());
    }
    await tester.tap(find.bySemanticsLabel(RegExp('Add a task')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('TASK'), findsOneWidget); // the quick-add sheet's TASK | EVENT | MONEY
    expect(tester.takeException(), isNull);
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('the money tab draws every section', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = demoApp();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: Pal.lightPal, child: w!),
          home: const Scaffold(body: MoneyView()),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    for (final t in ['NET WORTH', 'UPCOMING BILLS', 'BUDGETS']) {
      expect(find.textContaining(t), findsWidgets, reason: t);
    }
    expect(tester.takeException(), isNull);
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}

/// No particular text to look for: opening without an error is the check.
const a0 = '';
const a1 = '';
