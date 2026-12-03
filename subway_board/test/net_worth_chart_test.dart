// 2.11 #9: the net worth chart reads a day on a tap (not only a drag or a
// long-press), and TalkBack steps through the days.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/ui/money_charts.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  // Wed 25 Nov 2026, 10:00 local.
  final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  String cash(int v, {bool sign = false, bool compact = false}) => 'Rs $v';

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(
            body: ListView(
              children: [NetWorthCard(m: Money(), money: cash)],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder chart() => find.byType(CustomPaint).last;

  testWidgets('a tap reads the day under it; a tap on it again lets go', (tester) async {
    await pump(tester);
    expect(find.textContaining('TUE, NOV 24'), findsNothing);
    final r = tester.getRect(chart());
    await tester.tapAt(Offset(r.left + 4, r.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('TUE, NOV 24'), findsOneWidget, reason: 'the first day of the line');
    await tester.tapAt(Offset(r.left + 4, r.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('TUE, NOV 24'), findsNothing);
  });

  testWidgets('TalkBack: "Tap or drag", and swipe up / down steps a day', (tester) async {
    final sem = tester.ensureSemantics();
    await pump(tester);
    final label = find.bySemanticsLabel(RegExp('Net worth chart.*Tap or drag to read a day', dotAll: true));
    expect(label, findsOneWidget);
    final node = tester.getSemantics(label);
    final owner = tester.binding.pipelineOwner.semanticsOwner!;
    owner.performAction(node.id, SemanticsAction.decrease);
    await tester.pumpAndSettle();
    expect(find.textContaining('TUE, NOV 24'), findsOneWidget);
    expect(tester.getSemantics(label).value, 'Tue, Nov 24, Rs 0');
    owner.performAction(node.id, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(find.textContaining('WED, NOV 25'), findsOneWidget);
    sem.dispose();
  });
}
