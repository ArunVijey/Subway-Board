// Whole stories, the way they're used, from typing the line in quick add to
// what the board, the task list and Money show after (2.10 audit #31). The
// linked task + event + bill story is in linked_add_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  // Wed 2 Dec 2026, 10:00.
  final t0 = DateTime(2026, 12, 2, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  late AppState app;

  setUp(() {
    clearQuickDraft();
    realNow = nowMs;
    nowMs = () => t0;
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..s.settings.notify = false;
    app.s.money.txns.clear();
  });
  tearDown(() => nowMs = realNow);

  /// Opens quick add in [mode], types [line] and presses the keyboard's Done.
  Future<void> type(WidgetTester tester, QMode mode, String line) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: Pal.dark, child: w!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => openQuickAdd(context, mode: mode),
                  child: const Text('+'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('+'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, line);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('rent: typed as a monthly bill, paid on the day, then undone', (tester) async {
    await type(tester, QMode.task, 'Pay rent ₹15000 1st monthly');

    final rent = app.s.tasks.single;
    expect(rent.title, 'Pay rent');
    expect(rent.amount, 1500000);
    expect(rent.isBill, isTrue);
    expect(rent.due, '2027-01-01', reason: 'the next 1st');

    // New Year's Day: ticked off.
    nowMs = () => DateTime(2027, 1, 1, 9).millisecondsSinceEpoch;
    app.setTaskDone(rent.id, true);
    expect(app.toast?.text, startsWith('Paid · next'));
    final paid = app.s.money.txns.single;
    expect(paid.amount, 1500000);
    expect(paid.task, rent.id);
    expect(app.s.tasks.firstWhere((t) => !t.done).due, '2027-02-01', reason: 'rolls on to the next 1st');
    expect(app.s.tasks.where((t) => t.done).single.txn, paid.id, reason: 'the history copy points at the payment');
    expect(app.stats(DateTime(2027).millisecondsSinceEpoch).spent, 1500000);

    // Wrong button: UNDO puts it all back.
    app.toast!.action!.fn();
    expect(app.s.money.txns, isEmpty);
    expect(app.s.tasks.single.due, '2027-01-01');
    expect(app.s.tasks.single.done, isFalse);
    await done(tester);
  });

  testWidgets('lunch: typed as a spend, lands in this month’s Food and today’s list', (tester) async {
    final spentBefore = app.stats().spent;
    await type(tester, QMode.spend, 'Lunch 180');

    final t = app.s.money.txns.single;
    expect(t.title, 'Lunch');
    expect(t.amount, 18000);
    expect(t.cat, 'food');
    expect(dstr(t.at), dstr(t0));
    expect(app.stats().spent - spentBefore, 18000);
    expect(app.toast?.text, 'Spend logged · ${app.cash(18000)}');

    // Deleted from the log: it's gone from the month too.
    app.deleteTxn(t.id);
    expect(app.stats().spent, spentBefore);
    await done(tester);
  });

  testWidgets('a class: typed as an event, on the board that day, gone after UNDO', (tester) async {
    await type(tester, QMode.event, 'Gym tomorrow 6pm for 1h');

    final ev = app.s.events.single;
    expect(ev.title, 'Gym');
    final start = DateTime.fromMillisecondsSinceEpoch(ev.start);
    expect(start, DateTime(2026, 12, 3, 18));
    expect(ev.end - ev.start, const Duration(hours: 1).inMilliseconds);
    final day = DateTime(2026, 12, 3).millisecondsSinceEpoch;
    final onBoard = occurrences(app.s, day, day + const Duration(days: 1).inMilliseconds);
    expect(onBoard.map((e) => e.title), ['Gym'], reason: 'on the board that day');

    app.toast!.action!.fn();
    expect(app.s.events, isEmpty);
    await done(tester);
  });
}
