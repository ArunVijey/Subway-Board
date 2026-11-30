// Accessibility and large-font layout verification for v2.5.0:
// verifies >= 48x48dp interactive hit targets and zero overflow errors at 1.5x text scale.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/motion.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState seedApp() {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = [
        Event(
          id: 'e1',
          source: 'local',
          title: 'Design Critique with Platform Team',
          cat: 'A',
          start: nowMs() - 10 * kMin,
          end: nowMs() + 35 * kMin,
          link: 'https://meet.google.com/abc-defg-hij',
        ),
        Event(
          id: 'e2',
          source: 'local',
          title: 'Offsite Day',
          cat: 'B',
          start: sod(nowMs()),
          end: sod(nowMs()) + kDay - 1,
          allDay: true,
        ),
      ]
      ..s.tasks = [
        Task(id: 't1', title: 'Review accessibility targets across sheets', cat: 'A', due: todayStr(), star: true, prio: 1),
      ];
    final m = app.s.money;
    m.accounts.addAll([
      Account(id: 'bank', name: 'Bank', type: 'bank', color: '#38bdf8', opening: 150000),
      Account(id: 'card', name: 'Card', type: 'credit', color: '#f87171', opening: -12000),
      Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e', opening: 4500),
    ]);
    m.cats.add(MCat(id: 'dining', name: 'Dining', emoji: '🍔', color: '#ff8a00'));
    m.budget = 3000000;
    m.defaultAcct = 'bank';
    return app;
  }

  Widget wrap(AppState app, Widget child, {double scale = 1.5, Size size = const Size(360, 800)}) {
    final pal = Pal.dark;
    return ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: ThemeData(brightness: Brightness.dark, scaffoldBackgroundColor: pal.bg),
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(size: size, textScaler: TextScaler.linear(scale)),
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

  testWidgets('Board, Today, Tasks, Money render without overflow at 1.5x font scale', (tester) async {
    final app = seedApp();
    await tester.binding.setSurfaceSize(const Size(360, 800));

    await tester.pumpWidget(wrap(app, const BoardView()));
    await tester.pump(const Duration(milliseconds: 600));

    final joinSize = tester.getSize(find.ancestor(of: find.text('JOIN'), matching: find.byType(Pressable)).first);
    expect(joinSize.width, greaterThanOrEqualTo(48));
    expect(joinSize.height, greaterThanOrEqualTo(48));
    final segSize = tester.getSize(find.byType(Segmented<String>));
    expect(segSize.height, greaterThanOrEqualTo(48));

    await tester.pumpWidget(wrap(app, const TodayView()));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.pumpWidget(wrap(app, const TasksView()));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.pumpWidget(wrap(app, const MoneyView()));
    await tester.pump(const Duration(milliseconds: 600));

    await disposeApp(tester, app);
  });

  testWidgets('QuickAdd sheet renders cleanly at 1.5x scale with >=48dp controls', (tester) async {
    final app = seedApp();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    late BuildContext ctx;
    await tester.pumpWidget(wrap(app, Builder(builder: (c) {
      ctx = c;
      return const SizedBox.expand();
    })));
    await tester.pump();

    openQuickAdd(ctx, mode: QMode.spend);
    await tester.pumpAndSettle();

    final allBtnSize = tester.getSize(find.bySemanticsLabel('All categories'));
    expect(allBtnSize.width, greaterThanOrEqualTo(48));
    expect(allBtnSize.height, greaterThanOrEqualTo(48));

    await tester.tap(find.text('TRANSFER'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('TASK'));
    await tester.pumpAndSettle();

    await disposeApp(tester, app);
  });
}
