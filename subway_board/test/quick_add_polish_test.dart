// Phase 5 quick-add polish tests:
// - no duplicate parsed chips alongside active sheet controls
// - explicit date-shift notice when switching between Task/Event and Money
// - honest fallback category wording before a keyword/history match
// - transfer mode shows live FROM -> TO balance summary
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
import 'package:subwayboard/ui/motion.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wednesday 18 Nov 2026: "fri" is Fri Nov 20 for Task/Event, Fri Nov 13 for Money.
  final wed = DateTime(2026, 11, 18, 10).millisecondsSinceEpoch;
  late int Function() origNow;
  setUp(() {
    origNow = nowMs;
    nowMs = () => wed;
  });
  tearDown(() => nowMs = origNow);

  AppState seedApp() {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    final m = app.s.money;
    m.accounts.addAll([
      Account(id: 'bank', name: 'Bank', type: 'bank', color: '#38bdf8', opening: 500000),
      Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e', opening: 100000),
    ]);
    m.defaultAcct = 'bank';
    return app;
  }

  Future<BuildContext> host(WidgetTester tester, AppState app) async {
    await tester.binding.setSurfaceSize(const Size(412, 1800));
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
    return ctx;
  }

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('task quick add does not duplicate parsed date, time, repeat, or prio chips', (tester) async {
    final app = seedApp();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.task));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Pay bill tomorrow 5pm weekly !1');
    await tester.pumpAndSettle();

    // Shown once in their dedicated controls, never duplicated as an extra chip row.
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('5:00 PM'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('P1'), findsOneWidget);

    await done(tester, app);
  });

  testWidgets('a parsed value shown on a control can still be dropped with its ✕', (tester) async {
    final app = seedApp();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.task));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pay bill tomorrow 5pm weekly !1');
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Clear 5:00 PM'));
    await tester.pumpAndSettle();
    expect(find.text('5:00 PM'), findsNothing);
    expect(find.text('Time'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Clear Weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Weekly'), findsNothing);
    expect(find.text('Repeat'), findsOneWidget);
    // The text still says "5pm weekly"; dropping keeps it dropped.
    expect(find.text('P1'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('event time lives in one place: the time row (presets or Other…)', (tester) async {
    final app = seedApp();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.event));
    await tester.pumpAndSettle();
    expect(find.text('Time'), findsNothing); // no separate Time tool
    expect(find.text('Other…'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Gym fri 6pm');
    await tester.pumpAndSettle();
    expect(find.textContaining('6:00 PM'), findsNothing); // only the "6 PM" preset, highlighted
    expect(find.bySemanticsLabel('At 6:00 PM, tap to clear'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Gym fri 7:30pm');
    await tester.pumpAndSettle();
    expect(find.text('7:30 PM'), findsOneWidget); // a non-preset time takes the Other slot
    expect(find.text('Other…'), findsNothing);
    await tester.tap(find.text('7:30 PM'));
    await tester.pumpAndSettle();
    expect(find.text('7:30 PM'), findsNothing);
    expect(find.text('Other…'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('switching modes with a weekday word explains when the parsed date shifts', (tester) async {
    final app = seedApp();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.task));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'Lunch fri 200');
    await tester.pumpAndSettle();
    expect(find.textContaining('Date shifted'), findsNothing);

    await tester.tap(find.text('MONEY'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Date shifted to'), findsOneWidget);
    expect(find.textContaining('past for money'), findsOneWidget);

    await done(tester, app);
  });

  testWidgets('spend shows honest default category label and transfer shows live FROM -> TO balances', (tester) async {
    final app = seedApp();
    final ctx = await host(tester, app);
    unawaited(openQuickAdd(ctx, mode: QMode.spend));
    await tester.pumpAndSettle();

    // Nothing typed yet: no note. A title nothing is known about: says it's a default.
    expect(find.text('Default category · tap to change'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Zqx 50');
    await tester.pumpAndSettle();
    expect(find.text('Default category · tap to change'), findsOneWidget);

    final allRect = tester.getRect(find.bySemanticsLabel('All categories'));
    final segRect = tester.getRect(find.byType(Segmented<String>).last);
    expect(allRect.right, closeTo(412.0 - 18.0, 2.0));
    expect(allRect.left, greaterThanOrEqualTo(segRect.right + 4.0));

    await tester.enterText(find.byType(TextField).first, 'Transfer 1000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('TRANSFER'));
    await tester.pumpAndSettle();

    expect(find.text('₹5,000 → ₹4,000'), findsOneWidget);
    expect(find.text('₹1,000 → ₹2,000'), findsOneWidget);

    await done(tester, app);
  });
}
