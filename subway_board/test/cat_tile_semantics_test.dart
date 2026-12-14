// 2.11 #9: a category tile's hold (edit) reaches TalkBack too.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/ui/pickers.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  final food = MCat(id: 'food', name: 'Food', emoji: '🍛', color: '#F59E0B');

  Future<void> pump(WidgetTester tester, {VoidCallback? onLongPress}) => tester.pumpWidget(
    MaterialApp(
      home: PalScope(
        pal: Pal.dark,
        child: Scaffold(
          body: Center(
            child: CatTile(food, selected: false, onTap: () {}, onLongPress: onLongPress),
          ),
        ),
      ),
    ),
  );

  testWidgets('TalkBack can hold the tile to edit it', (tester) async {
    final sem = tester.ensureSemantics();
    var held = 0;
    await pump(tester, onLongPress: () => held++);
    final node = tester.getSemantics(find.bySemanticsLabel('Food'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.longPress), isTrue);
    tester.semantics.longPress(find.semantics.byLabel('Food'));
    expect(held, 1);
    sem.dispose();
  });

  testWidgets('no hold, no action', (tester) async {
    final sem = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('Food'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.longPress), isFalse);
    sem.dispose();
  });
}
