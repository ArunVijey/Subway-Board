// 2.9.4 TalkBack fixes: each control is read once, and the accent swatches
// have names.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/accent.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/settings_rows.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    builder: (context, w) => PalScope(pal: Pal.lightPal, child: w!),
    home: Scaffold(body: child),
  );

  testWidgets('a switch row reads its label once', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      wrap(SettingsSwitchRow(label: 'Vibration', subtitle: 'On ticks and swipes', value: true, onChanged: (_) {})),
    );
    final node = tester.getSemantics(find.byType(SettingsSwitchRow));
    final label = node.getSemanticsData().label;
    expect('Vibration'.allMatches(label).length, 1, reason: label);
    expect('On ticks and swipes'.allMatches(label).length, 1, reason: label);
    handle.dispose();
  });

  testWidgets('a day heading is one announcement and still opens the day', (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    final day = DateTime.parse('${todayStr()}T00:00:00').millisecondsSinceEpoch;
    await tester.pumpWidget(wrap(DayHeader(day: day, count: 3, first: true, onTap: () => opened++)));
    final data = tester.getSemantics(find.byType(DayHeader)).getSemanticsData();
    expect(data.label, contains('today'));
    expect(data.label, contains('3 departures'));
    expect(data.label, isNot(contains('DEPARTURES')));
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(find.byType(DayHeader));
    expect(opened, 1);
    handle.dispose();
  });

  testWidgets('every accent swatch has its colour name', (tester) async {
    final handle = tester.ensureSemantics();
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: wrap(
          Builder(
            builder: (c) => TextButton(onPressed: () => openAccentPicker(c), child: const Text('open')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(); // the sheet's glow repeats, so no pumpAndSettle
    await tester.pump(const Duration(seconds: 1));
    for (final (_, name) in kAccentNamedSwatches) {
      expect(find.bySemanticsLabel(name), findsOneWidget, reason: name);
    }
    handle.dispose();
  });
}
