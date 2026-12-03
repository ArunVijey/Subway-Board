// 2.9.3 audit fixes: TalkBack reads a task's title once, the Week view keeps
// empty days to their heading, and switching tabs leaves the entrance alone.
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  Widget wrap(AppState app, Widget child) => ChangeNotifierProvider.value(
    value: app,
    child: MaterialApp(
      builder: (context, w) => PalScope(pal: Pal.lightPal, child: w!),
      home: Scaffold(body: child),
    ),
  );

  testWidgets('a task row says its title once', (tester) async {
    final handle = tester.ensureSemantics();
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [Task(id: 't1', title: 'Submit structures HW 4', cat: 'A', due: todayStr())];
    await tester.pumpWidget(wrap(app, const TasksView()));
    await tester.pump(const Duration(seconds: 1));
    final row = tester.getSemantics(find.text('Submit structures HW 4'));
    final label = row.getSemanticsData().label;
    expect(label, contains('Submit structures HW 4'));
    expect('Submit structures HW 4'.allMatches(label).length, 1, reason: label);
    expect(row.getSemanticsData().hasFlag(SemanticsFlag.isButton), isTrue);
    handle.dispose();
  });

  testWidgets('week view: an empty day is one quiet heading, no empty card', (tester) async {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    app.s.settings.view = 'week'; // not setBoardView: that starts a save timer
    await tester.pumpWidget(wrap(app, const BoardView()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('NO DEPARTURES', skipOffstage: false), findsNWidgets(7));
    expect(find.byType(DayHeader, skipOffstage: false), findsNWidgets(7));
  });

  test('the Other category draws a tag, not an empty dot', () {
    final other = MCat(id: 'other', name: 'Other', emoji: '•', color: '#71717a');
    expect(other.glyph, '🏷️');
    expect(MCat(id: 'x', name: 'Food', emoji: '🍜', color: '#000000').glyph, '🍜');
  });
}
