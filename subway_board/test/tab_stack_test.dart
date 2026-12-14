import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/tab_stack.dart';

/// Counts its builds; rebuilds whenever the app notifies (through the gate).
class _Counter extends StatelessWidget {
  final String name;
  final Map<String, int> builds;
  const _Counter(this.name, this.builds);
  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    builds[name] = (builds[name] ?? 0) + 1;
    return Text('page $name');
  }
}

void main() {
  late AppState app;
  late Map<String, int> builds;

  Future<void> show(WidgetTester t, String tab) => t.pumpWidget(
    ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: TabStack(
          tab: tab,
          page: (n) => _Counter(n, builds),
          throwaway: (n) => n.startsWith('add'),
          instant: false,
        ),
      ),
    ),
  );

  setUp(() {
    app = AppState(Alerts(), GoogleAuth())..s.events = [];
    builds = {};
  });

  testWidgets('a visited tab stays alive, hidden, and is not rebuilt when shown again', (t) async {
    await show(t, 'today');
    await show(t, 'money');
    await t.pumpAndSettle();
    expect(find.text('page money'), findsOneWidget);
    expect(find.text('page today'), findsNothing); // offstage: not on screen
    expect(find.text('page today', skipOffstage: false), findsOneWidget);
    final before = Map.of(builds);
    await show(t, 'today');
    await t.pumpAndSettle();
    expect(builds['today'], before['today'], reason: 'nothing changed while it was hidden');
  });

  testWidgets('a hidden tab skips updates, then catches up once when shown', (t) async {
    await show(t, 'today');
    await show(t, 'money');
    await t.pumpAndSettle();
    final hidden = builds['today']!;
    for (var i = 0; i < 5; i++) {
      app.notifyListeners();
      await t.pump();
    }
    expect(builds['today'], hidden, reason: 'hidden: held back');
    expect(builds['money']! >= 5, isTrue, reason: 'shown: updates as usual');
    await show(t, 'today');
    await t.pumpAndSettle();
    expect(builds['today'], hidden + 1, reason: 'one rebuild for everything it missed');
  });

  testWidgets('a missed tick waits for the fade-in; a new picked day does not', (t) async {
    await show(t, 'today');
    await show(t, 'money');
    await t.pumpAndSettle();
    final hidden = builds['today']!;
    app.notifyListeners(); // like the minute tick
    await show(t, 'today');
    expect(builds['today'], hidden, reason: 'tick only: no rebuild in the first frame');
    await t.pumpAndSettle();
    expect(builds['today'], hidden + 1, reason: 'caught up once faded in');

    await show(t, 'money');
    await t.pumpAndSettle();
    app
      ..sel = '2031-01-02'
      ..notifyListeners();
    await show(t, 'today');
    expect(builds['today'], hidden + 2, reason: 'the picked day changed: up to date at once');
  });

  test('switching tabs does not move the entrance epoch (rows flip in once, not on every return)', () {
    final before = app.boardEpoch;
    app
      ..switchTab('money')
      ..switchTab('today')
      ..switchTab('tasks');
    expect(app.boardEpoch, before);
  });

  testWidgets('an epoch change while hidden catches the page up at once, so its entrance plays with the fade', (
    t,
  ) async {
    await show(t, 'today');
    app.switchTab('money');
    await show(t, 'money');
    await t.pumpAndSettle();
    final hidden = builds['today']!;
    app.setTodayView('week'); // moves the entrance epoch while today is hidden
    app.switchTab('today');
    await show(t, 'today');
    expect(builds['today'], hidden + 1, reason: 'rebuilt in the first frame of the fade');
    await t.pumpAndSettle();
    expect(builds['today'], hidden + 1, reason: 'no second catch-up after the fade');
  });

  testWidgets('the event form is dropped once left', (t) async {
    await show(t, 'today');
    await show(t, 'add1');
    await t.pumpAndSettle();
    await show(t, 'today');
    await t.pumpAndSettle();
    expect(find.text('page add1', skipOffstage: false), findsNothing);
  });

  testWidgets('switching back before the fade ends keeps both pages', (t) async {
    await show(t, 'today');
    await show(t, 'money');
    await t.pump(const Duration(milliseconds: 50));
    await show(t, 'today');
    await t.pumpAndSettle();
    expect(find.text('page today'), findsOneWidget);
    expect(find.text('page money', skipOffstage: false), findsOneWidget);
  });
}
