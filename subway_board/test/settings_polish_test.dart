// Phase 6 settings & copy polish tests:
// - Settings sections in clean order (DISPLAY, BOARD, TASKS, MONEY, NOTIFICATIONS, SYNC & BACKUP, ABOUT)
// - Preset accent names instead of "Custom" for built-in swatches
// - Notification-dependent switches disabled when Notifications is off
// - Scoped sync action button and no duplicate "Back up" vs "Back up now"
// - Copy polish: HRS, THIS MONTH, MARK ALL REVIEWED
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/accent.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/money_sections.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('accentPresetName identifies built-in swatches and Custom picks', () {
    expect(accentPresetName(null), 'Subway yellow');
    expect(accentPresetName(const Color(0xFF38BDF8)), 'Sky');
    expect(accentPresetName(const Color(0xFF4ADE80)), 'Mint');
    expect(accentPresetName(const Color(0xFF123456)), 'Custom');
  });

  testWidgets('Settings organizes sections, shows preset accent name, and disables dependent notification toggles', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 3200));
    addTearDown(() async {
      setAccent(null);
      await tester.binding.setSurfaceSize(null);
    });

    final app = AppState(Alerts(), GoogleAuth())..s.settings.notify = false;
    app.setAccentColor(const Color(0xFF38BDF8));

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: const SettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('DISPLAY'), findsOneWidget);
    expect(find.text('BOARD'), findsOneWidget);
    expect(find.text('TASKS'), findsOneWidget);
    expect(find.text('MONEY'), findsOneWidget);
    expect(find.text('NOTIFICATIONS'), findsOneWidget);
    expect(find.text('SYNC & BACKUP'), findsOneWidget);
    expect(find.text('ABOUT'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);
    expect(find.text('Sky'), findsOneWidget);
    expect(find.textContaining('GOOGLE_SETUP'), findsNothing);

    // Notification-dependent switches are disabled when Notifications is off.
    final billsRow = find.ancestor(of: find.text('Bills due'), matching: find.byType(Row)).first;
    final billsSwitch = tester.widget<PillSwitch>(find.descendant(of: billsRow, matching: find.byType(PillSwitch)));
    expect(billsSwitch.onChanged, isNull);

    // Sync button is clearly scoped rather than a generic SAVE button.
    expect(find.text('SYNC OFF'), findsOneWidget);
    expect(find.text('SAVE'), findsNothing);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Copy polish: BoardRow uses HRS and Money shows THIS MONTH and MARK ALL REVIEWED', (tester) async {
    await tester.binding.setSurfaceSize(const Size(380, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = nowMs();
    final app = AppState(Alerts(), GoogleAuth());
    final m = app.s.money;
    m.accounts.add(Account(id: 'bank', name: 'Bank', type: 'bank', color: '#38bdf8', opening: 50000));
    m.txns.add(Txn(id: 't1', title: 'Cafe', cat: m.fallbackCat, at: now - kHour, amount: 5000, acct: 'bank', review: true));
    final ev = Event(id: 'e1', title: 'Deep work', cat: 'A', start: now + 150 * kMin, end: now + 210 * kMin);

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(
            body: Builder(
              builder: (ctx) => ListView(children: [
                BoardRow(ev: ev, isToday: true, day0: sod(now), primaryLive: false, next: false, done: false, onTap: () {}),
                ...kSectionBuilders['review']!(ctx, MoneyCtx(app), true),
                ...kSectionBuilders['accounts']!(ctx, MoneyCtx(app), false),
              ]),
            ),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('HRS'), findsOneWidget);
    expect(find.text('MARK ALL REVIEWED'), findsOneWidget);
    expect(find.textContaining('THIS MONTH'), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
