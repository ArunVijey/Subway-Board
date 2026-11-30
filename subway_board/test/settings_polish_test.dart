// Settings hub + sub-pages tests & copy polish tests:
// - Settings hub: Calendar, Tasks, Money area cards with live summaries, General group, About
// - Calendar, Tasks, Money, Backup sub-pages: all settings moved, NotificationsOffBanner, sticky sync bar
// - Copy polish: HRS, THIS MONTH, MARK ALL REVIEWED
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/accent.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/money_sections.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/settings_backup.dart';
import 'package:subwayboard/ui/settings_calendar.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/settings_rows.dart';
import 'package:subwayboard/ui/settings_tasks.dart';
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

  testWidgets('Settings hub shows area cards, General group, and About', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1200));
    addTearDown(() async {
      setAccent(null);
      await tester.binding.setSurfaceSize(null);
    });

    final app = AppState(Alerts(), GoogleAuth())..s.settings.notify = false;
    app.s.money.budget = 3000000;
    app.s.tasks.add(Task(id: 't1', title: 'Done', cat: 'A', done: true, doneAt: nowMs()));
    app.setAccentColor(const Color(0xFF38BDF8));

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: const SettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Money'), findsOneWidget);
    expect(find.text('This device only · 6 lines'), findsOneWidget);
    expect(find.text('Sorted by due date · 1 completed'), findsOneWidget);
    expect(find.textContaining('budget'), findsOneWidget);
    expect(find.text('GENERAL'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Accent colour'), findsOneWidget);
    expect(find.text('Sky'), findsOneWidget);
    expect(find.text('Vibration'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Add widget to home screen'), findsOneWidget);
    expect(find.text('Backup & restore'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Settings hub card transitions to sub-page, reverses, and respects disableAnimations', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: const SettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    // Tap Calendar hub card -> opens CalendarSettingsPage via container-transform Hero route.
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarSettingsPage), findsOneWidget);

    // Pop back -> reverses cleanly to SettingsPage.
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(CalendarSettingsPage), findsNothing);

    // Hub summary updates cleanly when tasks sort changes.
    app.taskSort = 'prio';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('Sorted by priority'), findsOneWidget);
    await tester.pumpAndSettle();

    // With disableAnimations: plain short fade without Hero flight.
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: PalScope(pal: Pal.dark, child: w!),
        ),
        home: const SettingsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(TasksSettingsPage), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Calendar, Tasks, Money and Backup sub-pages show moved settings, banner, and sticky sync bar', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth())..s.settings.notify = false;
    app.s.tasks.add(Task(id: 't1', title: 'Old', cat: 'A', done: true, doneAt: nowMs()));

    Widget wrap(Widget child) => ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(home: PalScope(pal: Pal.dark, child: child)),
        );

    // Calendar page: sticky sync bar hidden when mode is 'none' and not dirty.
    await tester.pumpWidget(wrap(const CalendarSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('BOARD'), findsOneWidget);
    expect(find.text('ALERTS'), findsOneWidget);
    expect(find.text('SYNC'), findsOneWidget);
    expect(find.text('IMPORT & EXPORT'), findsOneWidget);
    expect(find.byType(NotificationsOffBanner), findsOneWidget);
    expect(find.text('APPLY SYNC SETTINGS'), findsNothing);
    expect(find.text('SYNC NOW'), findsNothing);

    // Switch sync method to iCal -> sticky bar appears.
    await tester.tap(find.text('Method'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('iCal links (read-only)').last);
    await tester.pumpAndSettle();
    expect(find.text('APPLY & SYNC NOW'), findsOneWidget);

    // Tasks page.
    await tester.pumpWidget(wrap(const TasksSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('Default sort'), findsOneWidget);
    expect(find.text('Clear 1 completed task'), findsOneWidget);
    expect(find.byType(NotificationsOffBanner), findsOneWidget);

    // Money page.
    await tester.pumpWidget(wrap(const MoneySettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('Currency'), findsOneWidget);
    expect(find.text('Monthly budget'), findsOneWidget);
    expect(find.text('Categories & limits'), findsOneWidget);
    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Money tab'), findsOneWidget);
    expect(find.byType(NotificationsOffBanner), findsOneWidget);
    final billsRow = find.ancestor(of: find.text('Bills due'), matching: find.byType(Row)).first;
    final billsSwitch = tester.widget<PillSwitch>(find.descendant(of: billsRow, matching: find.byType(PillSwitch)));
    expect(billsSwitch.onChanged, isNull);

    // Backup page.
    await tester.pumpWidget(wrap(const BackupSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('Auto-backup daily'), findsOneWidget);
    expect(find.text('Save backup file (.json)'), findsOneWidget);
    expect(find.text('Restore from backup'), findsOneWidget);

    // 1.5x font scale renders cleanly on hub and sub-pages.
    await tester.binding.setSurfaceSize(const Size(360, 800));
    for (final page in const [SettingsPage(), CalendarSettingsPage(), TasksSettingsPage(), MoneySettingsPage(), BackupSettingsPage()]) {
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: PalScope(pal: Pal.lightPal, child: w!),
          ),
          home: page,
        ),
      ));
      await tester.pumpAndSettle();
    }

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Settings hub card transitions to sub-page, reverses, and respects disableAnimations', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: const SettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    // Tap Calendar hub card -> opens CalendarSettingsPage via container-transform Hero route.
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarSettingsPage), findsOneWidget);

    // Pop back -> reverses cleanly to SettingsPage.
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(CalendarSettingsPage), findsNothing);

    // Hub summary updates cleanly when tasks sort changes.
    app.taskSort = 'prio';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('Sorted by priority'), findsOneWidget);
    await tester.pumpAndSettle();

    // With disableAnimations: plain short fade without Hero flight.
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: PalScope(pal: Pal.dark, child: w!),
        ),
        home: const SettingsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(TasksSettingsPage), findsOneWidget);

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

  testWidgets('Settings hub card transitions to sub-page, reverses, and respects disableAnimations', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: const SettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    // Tap Calendar hub card -> opens CalendarSettingsPage via container-transform Hero route.
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarSettingsPage), findsOneWidget);

    // Pop back -> reverses cleanly to SettingsPage.
    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(CalendarSettingsPage), findsNothing);

    // Hub summary updates cleanly when tasks sort changes.
    app.taskSort = 'prio';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('Sorted by priority'), findsOneWidget);
    await tester.pumpAndSettle();

    // With disableAnimations: plain short fade without Hero flight.
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: PalScope(pal: Pal.dark, child: w!),
        ),
        home: const SettingsPage(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(TasksSettingsPage), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
