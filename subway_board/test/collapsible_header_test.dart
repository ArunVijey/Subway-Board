// Verifies that Today, Board, Tasks, and Money use the shared CollapsingPage
// header which smoothly collapses into a compact bar on scroll and works in
// dark, light, and 1.5x font scale without overflow or duplicate controls.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/settings.dart' show GearButton;
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState seedApp() {
    final now = nowMs();
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = [
        for (var i = 0; i < 12; i++)
          Event(
            id: 'e$i',
            title: 'Departure $i',
            cat: 'A',
            start: now + (i + 1) * 30 * kMin,
            end: now + (i + 1) * 30 * kMin + 20 * kMin,
          ),
      ]
      ..s.tasks = [for (var i = 0; i < 15; i++) Task(id: 't$i', title: 'Task item $i', cat: 'A', due: todayStr())];
    final m = app.s.money;
    m.accounts.add(Account(id: 'bank', name: 'Bank', color: '#1d6cf2', opening: 100000));
    m.cats.add(MCat(id: 'dining', name: 'Dining', emoji: '🍔', color: '#ff8a00'));
    for (var i = 0; i < 15; i++) {
      m.txns.add(Txn(id: 'x$i', title: 'Coffee $i', cat: 'dining', at: now - i * kHour, amount: 5000, acct: 'bank'));
    }
    return app;
  }

  Widget wrap(AppState app, Widget child, {Pal pal = Pal.dark, double scale = 1.0}) {
    return ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: ThemeData(brightness: pal.light ? Brightness.light : Brightness.dark, scaffoldBackgroundColor: pal.bg),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: const Size(360, 720), textScaler: TextScaler.linear(scale)),
          child: PalScope(pal: pal, child: w!),
        ),
        home: Scaffold(backgroundColor: pal.bg, body: child),
      ),
    );
  }

  Future<void> disposeApp(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  for (final (name, build) in [
    ('Today', () => const TodayView()),
    ('Board', () => const BoardView()),
    ('Tasks', () => const TasksView()),
    ('Money', () => const MoneyView()),
  ]) {
    testWidgets('$name header collapses on scroll in dark, light, and 1.5x scale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      final app = seedApp();

      for (final (pal, scale) in [(Pal.dark, 1.0), (Pal.lightPal, 1.0), (Pal.lightPal, 1.5)]) {
        await tester.pumpWidget(wrap(app, build(), pal: pal, scale: scale));
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(GearButton), findsOneWidget);
        final scroll = find.byType(CustomScrollView);
        expect(scroll, findsOneWidget);

        final scrollable = Scrollable.of(tester.element(find.byType(SliverResizingHeader)));
        double headerH() =>
            (tester.renderObject(find.byType(SliverResizingHeader)) as RenderSliver).geometry!.paintExtent;
        final expandedH = headerH();
        final pageHeadRect = tester.getRect(find.byType(PageHead));
        expect(expandedH, closeTo(pageHeadRect.height, 2.0));

        scrollable.position.jumpTo(300);
        await tester.pump(const Duration(milliseconds: 50));

        final collapsedH = headerH();
        expect(collapsedH, lessThan(expandedH));
        expect(find.byType(GearButton), findsOneWidget);
        final gearRect = tester.getRect(find.byType(GearButton));
        expect(gearRect.right, closeTo(360.0 - 18.0, 1.0));

        scrollable.position.jumpTo(0);
        await tester.pump(const Duration(milliseconds: 50));
        expect(headerH(), equals(expandedH));
      }

      await disposeApp(tester, app);
    });
  }
}
