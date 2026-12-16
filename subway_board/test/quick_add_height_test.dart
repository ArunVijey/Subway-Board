// The quick-add sheet keeps one height: switching TASK, EVENT and MONEY, and
// typing (the ALSO and bill rows, the amount chip, past titles, the example
// line going away) never moves its top edge. And a spend typed in TASK mode
// offers a one-tap switch to MONEY (2.9.4 audit #6 and #7).
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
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
import 'package:subwayboard/ui/widgets.dart' show SheetBtn;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(clearQuickDraft);

  // The app's own fonts, so heights are the phone's.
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

  // Wednesday 2 Dec 2026, 10:00.
  final wed = DateTime(2026, 12, 2, 10).millisecondsSinceEpoch;
  late int Function() origNow;
  setUp(() {
    origNow = nowMs;
    nowMs = () => wed;
  });
  tearDown(() => nowMs = origNow);

  /// Two accounts, and lunch logged under Food from SBI a few times before.
  AppState seedApp() {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    final m = app.s.money;
    m.accounts.addAll([
      Account(id: 'sbi', name: 'SBI Savings', type: 'bank', color: '#38bdf8', opening: 500000),
      Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e', opening: 100000),
    ]);
    m.defaultAcct = 'cash';
    final food = m.cats.firstWhere((c) => c.id == 'food').id;
    for (var i = 1; i <= 3; i++) {
      m.txns.add(Txn(id: 'l$i', title: 'Lunch', cat: food, at: wed - i * kDay, amount: 20000, acct: 'sbi'));
    }
    return app;
  }

  Future<BuildContext> host(WidgetTester tester, AppState app, double width) async {
    // The view itself, so the sheet's MediaQuery (and its height cap) is a phone's too.
    tester.view
      ..devicePixelRatio = 3
      ..physicalSize = Size(width * 3, 1000 * 3);
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: PalScope(
            pal: Pal.lightPal,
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
    return ctx;
  }

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> tapMode(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pumpAndSettle();
  }

  for (final width in [412.0, 448.0]) {
    testWidgets('the sheet keeps its height across modes and typing ($width dp)', (tester) async {
      final app = seedApp();
      final ctx = await host(tester, app, width);
      unawaited(openQuickAdd(ctx, mode: QMode.task));
      await tester.pumpAndSettle();
      double top() => tester.getTopLeft(find.text('TASK')).dy;
      final tops = <String, double>{'task': top()};
      await type(tester, 'lunch 250 tomorrow');
      tops['task typed'] = top();
      await type(tester, 'Pay rent 15000 5pm');
      tops['task bill + calendar'] = top();
      await type(tester, '');
      await tapMode(tester, 'EVENT');
      tops['event'] = top();
      await type(tester, 'Dinner fri 8pm ₹1200');
      tops['event typed'] = top();
      await type(tester, '');
      await tapMode(tester, 'MONEY');
      tops['money'] = top();
      await type(tester, 'Lu');
      tops['money past titles'] = top();
      await type(tester, 'lunch 250');
      tops['money typed'] = top();
      await tapMode(tester, 'TASK');
      tops['task again'] = top();
      for (final e in tops.entries) {
        expect(e.value, closeTo(tops['task']!, .5), reason: '${e.key}: $tops');
      }
      await done(tester, app);
    });
  }

  // 2.14.2 audit #1: with the keyboard up and a typed range, the column grew past
  // the sheet's height and the button scrolled half out of view. It's pinned now.
  for (final scale in [1.0, 1.3, 1.5]) {
    testWidgets('the button shows in full above the keyboard (font ×$scale)', (tester) async {
      final app = seedApp();
      // A 412 × 915 dp phone with a 330 dp keyboard up.
      tester.view
        ..devicePixelRatio = 3
        ..physicalSize = const Size(412 * 3, 915 * 3)
        ..viewInsets = const FakeViewPadding(bottom: 330 * 3);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      late BuildContext ctx;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.lightPal,
              child: Scaffold(
                resizeToAvoidBottomInset: false,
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
      unawaited(openQuickAdd(ctx, mode: QMode.event));
      await tester.pumpAndSettle();

      void expectButtonInFull(String when) {
        final btn = find.ancestor(of: find.textContaining('ADD TO BOARD'), matching: find.byType(SheetBtn));
        expect(btn, findsOneWidget, reason: when);
        final r = tester.getRect(btn);
        // Above the keyboard's top edge...
        expect(r.bottom, lessThanOrEqualTo(915.0 - 330 + .5), reason: '$when: $r');
        // ...and not cut by a scroll view it sits in.
        final views = find.ancestor(of: btn, matching: find.byType(Scrollable));
        for (var i = 0; i < views.evaluate().length; i++) {
          final v = tester.getRect(views.at(i));
          expect(r.top >= v.top - .5 && r.bottom <= v.bottom + .5, isTrue, reason: '$when: button $r, view $v');
        }
      }

      expectButtonInFull('empty');
      await type(tester, 'Deep work 10am-12pm');
      expectButtonInFull('typed range');
      await done(tester, app);
    });
  }

  group('#6 a spend typed in TASK mode', () {
    final chip = find.textContaining('Log as spend');

    testWidgets('a known spend title with an amount offers MONEY, and keeps text, category and account', (
      tester,
    ) async {
      final app = seedApp();
      final ctx = await host(tester, app, 412);
      unawaited(openQuickAdd(ctx, mode: QMode.task));
      await tester.pumpAndSettle();
      await type(tester, 'lunch 250 tomorrow');
      expect(find.text('Log as spend · Food'), findsOneWidget);
      // It doesn't switch by itself: still a task (a bill) until tapped.
      expect(find.textContaining('ADD BILL'), findsOneWidget);

      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(find.text('lunch 250 tomorrow'), findsOneWidget);
      expect(find.textContaining('LOG ₹250 · FOOD · SBI SAVINGS'), findsOneWidget);
      expect(chip, findsNothing);
      await done(tester, app);
    });

    testWidgets('no chip without an amount, for an unknown title, or outside TASK', (tester) async {
      final app = seedApp();
      final ctx = await host(tester, app, 412);
      unawaited(openQuickAdd(ctx, mode: QMode.task));
      await tester.pumpAndSettle();
      await type(tester, 'lunch tomorrow');
      expect(chip, findsNothing);
      await type(tester, 'Pay rent 15000 tomorrow');
      expect(chip, findsNothing);
      expect(find.textContaining('ADD BILL'), findsOneWidget, reason: 'unknown titles stay bills');
      await type(tester, 'lunch 250 tomorrow');
      await tapMode(tester, 'EVENT');
      expect(chip, findsNothing);
      await done(tester, app);
    });
  });
}
