// Settings hub + sub-pages tests & copy polish tests:
// - Settings hub: Calendar, Tasks, Money area cards with live summaries, General group, version
// - Calendar, Tasks, Money, Backup sub-pages: all settings moved, NotificationsOffBanner, sticky sync bar
// - Settings motion: Hero container-transform, summary & row crossfades, sticky sync bar slide/spinner/✓, reduce-motion
// - Copy polish: HRS, THIS MONTH, MARK ALL REVIEWED
import 'dart:async';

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

  testWidgets('Settings hub shows area cards, the General group, and the version', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth())..s.settings.notify = false;
    app.s.money.budget = 3000000;
    app.s.tasks.add(Task(id: 't1', title: 'Done', cat: 'A', done: true, doneAt: nowMs()));
    app.setAccentColor(const Color(0xFF38BDF8));

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: PalScope(pal: Pal.dark, child: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Tasks'), findsOneWidget);
    expect(find.text('Money'), findsOneWidget);
    expect(find.text('This device only · 6 lines'), findsOneWidget);
    expect(find.text('Sorted by due date · 1 completed'), findsOneWidget);
    expect(find.textContaining('budget'), findsOneWidget);
    expect(find.text('GENERAL'), findsOneWidget);
    // 2.11: appearance, accent and vibration live under Look & feel.
    expect(find.text('Look & feel'), findsOneWidget);
    expect(find.text('Match phone'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Backup & export'), findsOneWidget);
    expect(find.text('Tips & gestures'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Settings hub card transitions to sub-page, reverses, and respects disableAnimations', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth());
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: PalScope(pal: Pal.dark, child: SettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Calendar hub card -> opens CalendarSettingsPage via container-transform Hero route.
    await tester.tap(find.text('Calendar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarSettingsPage), findsOneWidget);

    // Pop back -> reverses cleanly to SettingsPage.
    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(CalendarSettingsPage), findsNothing);

    // Hub summary updates cleanly when tasks sort or money budget changes.
    app.taskSort = 'prio';
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('Sorted by priority'), findsOneWidget);
    await tester.pumpAndSettle();

    app.setMonthBudget(250000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.textContaining('budget ₹2,500'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('no budget'), findsNothing);

    // With disableAnimations: plain short fade without Hero flight.
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          key: const ValueKey('reduce'),
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: PalScope(pal: Pal.dark, child: w!),
          ),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasks'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(TasksSettingsPage), findsOneWidget);
    expect(find.byType(SettingsPage), findsNothing);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets(
    'Sticky sync bar slides up when dirty, slides down when clean, shows spinner -> checkmark, and fades under reduce motion',
    (tester) async {
      // Tall enough that the sync group sits on screen under the Alerts rows.
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final app = _FakeSyncApp();
      Widget wrap(Widget child, {bool reduce = false}) => ChangeNotifierProvider<AppState>.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: PalScope(pal: Pal.dark, child: w!),
          ),
          home: child,
        ),
      );

      await tester.pumpWidget(wrap(const CalendarSettingsPage()));
      await tester.pumpAndSettle();

      // Clean 'none' mode: sticky sync bar is absent.
      expect(find.text('APPLY SYNC SETTINGS'), findsNothing);
      expect(find.text('SYNC NOW'), findsNothing);

      // Dirty -> bar slides up.
      await tester.tap(find.text('Method'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('iCal links (read-only)').last);
      await tester.pumpAndSettle();
      expect(find.text('APPLY & SYNC NOW'), findsOneWidget);

      // Revert back to 'This device only' -> bar slides down and settles out of tree.
      await tester.tap(find.text('Method'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This device only').last);
      await tester.pumpAndSettle();
      expect(find.text('APPLY SYNC SETTINGS'), findsNothing);
      expect(find.text('SYNC NOW'), findsNothing);

      // Switch to iCal, enter a feed URL, tap APPLY & SYNC NOW -> spinner -> checkmark -> settles.
      await tester.tap(find.text('Method'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('iCal links (read-only)').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'https://example.com/cal.ics');
      await tester.pumpAndSettle();

      await tester.tap(find.text('APPLY & SYNC NOW'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('SYNCING…'), findsOneWidget);

      app.completeSync();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('SYNCED'), findsOneWidget);

      // After 950ms settle timer, checkmark settles back to SYNC NOW.
      await tester.pump(const Duration(milliseconds: 950));
      await tester.pumpAndSettle();
      expect(find.text('SYNC NOW'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);

      // Reduce-motion path: switching back to clean 'none' fades out cleanly in ~140ms.
      await tester.pumpWidget(wrap(const CalendarSettingsPage(), reduce: true));
      await tester.pumpAndSettle();
      expect(find.text('SYNC NOW'), findsOneWidget);
      await tester.tap(find.text('Method'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This device only').last);
      await tester.pumpAndSettle();
      expect(find.text('APPLY SYNC SETTINGS'), findsOneWidget);
      await tester.tap(find.text('APPLY SYNC SETTINGS'));
      await tester.pump();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('SAVED'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump(const Duration(milliseconds: 140));
      await tester.pumpAndSettle();
      expect(find.text('SYNC NOW'), findsNothing);
      expect(find.text('SAVED'), findsNothing);

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    },
  );

  testWidgets('SettingsValueRow and SettingsSwitchRow crossfade on value/subtitle change', (tester) async {
    var val = 'Due date';
    var on = true;
    late StateSetter setStateFn;

    await tester.pumpWidget(
      MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setStateFn = setState;
                return SettingsGroup(
                  children: [
                    SettingsValueRow(label: 'Default sort', value: val, onTap: () {}),
                    SettingsSwitchRow(
                      label: 'Notifications',
                      subtitle: on ? 'All alerts active' : 'All alerts paused',
                      value: on,
                      onChanged: (v) => setState(() => on = v),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    expect(find.text('Due date'), findsOneWidget);
    expect(find.text('All alerts active'), findsOneWidget);

    setStateFn(() {
      val = 'Priority';
      on = false;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Priority'), findsOneWidget);
    expect(find.text('All alerts paused'), findsOneWidget);
    await tester.pumpAndSettle();

    // Reduce-motion crossfade finishes within 120ms.
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: PalScope(pal: Pal.dark, child: w!),
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              setStateFn = setState;
              return SettingsGroup(
                children: [
                  SettingsValueRow(label: 'Default sort', value: val, onTap: () {}),
                  SettingsSwitchRow(
                    label: 'Notifications',
                    subtitle: on ? 'All alerts active' : 'All alerts paused',
                    value: on,
                    onChanged: (v) => setState(() => on = v),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    setStateFn(() {
      val = 'Due date';
      on = true;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(find.text('Due date'), findsOneWidget);
    expect(find.text('Priority'), findsNothing);
    expect(find.text('All alerts active'), findsOneWidget);
    expect(find.text('All alerts paused'), findsNothing);
  });

  testWidgets('Calendar, Tasks, Money and Backup sub-pages show moved settings, banner, and sticky sync bar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState(Alerts(), GoogleAuth())..s.settings.notify = false;
    app.s.tasks.add(Task(id: 't1', title: 'Old', cat: 'A', done: true, doneAt: nowMs()));

    Widget wrap(Widget child) => ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: PalScope(pal: Pal.dark, child: child),
      ),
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
    // No reminder set -> no banner; Tasks has no alerts of its own until a default reminder exists.
    expect(find.byType(NotificationsOffBanner), findsNothing);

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
    expect(find.text('Restore from backup file'), findsOneWidget);

    // 1.5x font scale renders cleanly on hub and sub-pages.
    await tester.binding.setSurfaceSize(const Size(360, 800));
    for (final page in const [
      SettingsPage(),
      CalendarSettingsPage(),
      TasksSettingsPage(),
      MoneySettingsPage(),
      BackupSettingsPage(),
    ]) {
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, w) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: PalScope(pal: Pal.lightPal, child: w!),
            ),
            home: page,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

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
    m.txns.add(
      Txn(id: 't1', title: 'Cafe', cat: m.fallbackCat, at: now - kHour, amount: 5000, acct: 'bank', review: true),
    );
    final ev = Event(id: 'e1', title: 'Deep work', cat: 'A', start: now + 150 * kMin, end: now + 210 * kMin);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(
              body: Builder(
                builder: (ctx) => ListView(
                  children: [
                    BoardRow(ev: ev, isToday: true, day0: sod(now), primaryLive: false, next: false, onTap: () {}),
                    ...kSectionBuilders['review']!(ctx, MoneyCtx(app), true),
                    ...kSectionBuilders['accounts']!(ctx, MoneyCtx(app), false),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('HRS'), findsOneWidget);
    expect(find.text('MARK ALL REVIEWED'), findsOneWidget);
    expect(find.textContaining('THIS MONTH'), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}

class _FakeSyncApp extends AppState {
  _FakeSyncApp() : super(Alerts(), GoogleAuth());

  @override
  CalendarSync createSync() => _FakeSync(this);

  void completeSync() => (sync as _FakeSync).complete();
}

/// A sync that runs until the test says it's done.
class _FakeSync extends CalendarSync {
  _FakeSync(AppState app)
    : _app = app,
      super(
        google: app.google,
        data: () => app.s,
        localTz: () => app.localTz,
        save: app.save,
        changed: app.notifyListeners,
      );
  final AppState _app;
  Completer<void>? _pending;

  @override
  Future<void> run({bool manual = false}) async {
    syncing = true;
    notifyListeners();
    _pending = Completer<void>();
    await _pending!.future;
    _app.s.settings
      ..lastSync = nowMs()
      ..lastSyncMsg = '0 new, 0 updated, 0 removed'
      ..lastSyncError = '';
    syncing = false;
    _app.notifyListeners();
    notifyListeners();
  }

  void complete() {
    _pending?.complete();
    _pending = null;
  }
}
