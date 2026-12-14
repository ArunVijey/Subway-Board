// 2.11 #13: the Settings hub fits on one phone screen without scrolling,
// and 2.11 #11: Tips is two taps away (Settings → Tips).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/error_log.dart';
import 'package:subwayboard/core/health.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/health_store.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/settings_health.dart';
import 'package:subwayboard/ui/settings_look.dart';
import 'package:subwayboard/ui/settings_tips.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState fresh() => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = []
    ..s.settings.notify = false;

  Future<void> pump(WidgetTester tester, AppState app, {Size size = const Size(412, 915)}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => MediaQuery(
            // A phone's status and gesture bars.
            data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 24, bottom: 24)),
            child: PalScope(pal: Pal.dark, child: w!),
          ),
          home: const SettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('the hub fits a 412 x 915 phone without scrolling', (tester) async {
    final app = fresh();
    await pump(tester, app);
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(list.position.maxScrollExtent, 0);
    await done(tester, app);
  });

  testWidgets('still fits with a daily backup set', (tester) async {
    final app = fresh()
      ..s.settings.autoBackup = true
      ..s.settings.backupUri = 'content://x'
      ..s.settings.backupName = 'subway-board-backup.json';
    await pump(tester, app);
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(list.position.maxScrollExtent, 0);
    expect(find.text('Daily · subway-board-backup.json'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('the hub: Look & feel, Notifications, Backup, Tips, and the version on Check for updates', (
    tester,
  ) async {
    final app = fresh();
    await pump(tester, app);
    for (final t in ['Look & feel', 'Notifications', 'Backup & export', 'Tips & gestures', 'Check for updates']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Match phone'), findsOneWidget);
    expect(find.text('v$kAppVersion'), findsOneWidget);
    for (final t in ['Appearance', 'Accent colour', 'Vibration', 'Colour in dark mode', 'Add widget to home screen']) {
      expect(find.text(t), findsNothing, reason: '$t moved a tap further in');
    }
    await done(tester, app);
  });

  testWidgets('Look & feel holds appearance, accent, colour in dark mode and vibration', (tester) async {
    final app = fresh();
    await pump(tester, app);
    await tester.tap(find.text('Look & feel'));
    await tester.pumpAndSettle();
    expect(find.byType(LookSettingsPage), findsOneWidget);
    for (final t in ['Appearance', 'Accent colour', 'Colour in dark mode', 'Vibration']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.tap(find.text('Colour in dark mode'));
    await tester.pumpAndSettle();
    expect(app.darkWash, isFalse);
    expect(find.text('Plain black'), findsOneWidget);
    await done(tester, app);
  });

  testWidgets('Tips is two taps from the app: Settings, then Tips & gestures', (tester) async {
    final app = fresh()..s.settings.extra['hints'] = ['swipeTask'];
    await pump(tester, app, size: const Size(412, 4000));
    await tester.tap(find.text('Tips & gestures'));
    await tester.pumpAndSettle();
    expect(find.byType(TipsPage), findsOneWidget);
    for (final g in kGestureTips) {
      expect(find.text(g.gesture), findsOneWidget, reason: g.gesture);
    }
    for (final q in kQuickTips) {
      expect(find.text('“${q.text}”'), findsOneWidget, reason: q.text);
    }
    expect(find.text('Add widget to home screen'), findsOneWidget);
    await tester.tap(find.text('Show the hints again'));
    await tester.pumpAndSettle();
    expect(app.hintSeen('swipeTask'), isFalse);
    expect(app.toast!.text, 'Hints are back');
    await done(tester, app);
  });

  testWidgets('the hub has one Stability row; the error log is a tap further', (tester) async {
    errorLog.record('widget update', StateError('channel closed'));
    addTearDown(errorLog.clear);
    final app = fresh();
    await pump(tester, app);
    expect(find.text('Stability'), findsOneWidget);
    expect(find.text('No crashes'), findsOneWidget);
    expect(find.text('Error log'), findsNothing);
    await done(tester, app);
  });

  group('every quick-add tip does what it says', () {
    // Wed 25 Nov 2026, 10:00 local.
    final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
    final data = AppData();
    Quick p(QuickTip tip) => parseQuick(tip.text, tip.mode, data, data.money, now: t0);
    QuickTip tip(String text) => kQuickTips.firstWhere((t) => t.text == text);

    test('gym tomorrow 6-7pm', () {
      final q = p(tip('gym tomorrow 6-7pm'));
      expect((q.title, q.due, q.time, q.dur), ('gym', '2026-11-26', 18 * 60, 60));
    });
    test('dentist fri 5pm for 30 min', () {
      final q = p(tip('dentist fri 5pm for 30 min'));
      expect((q.title, q.due, q.time, q.dur), ('dentist', '2026-11-27', 17 * 60, 30));
    });
    test('standup weekdays 9:30', () {
      final q = p(tip('standup weekdays 9:30'));
      expect((q.title, q.time), ('standup', 9 * 60 + 30));
      expect(q.repeat, isNotNull);
      expect(q.repeat, contains('weekday'));
    });
    test('rent 15000 1st monthly', () {
      final q = p(tip('rent 15000 1st monthly'));
      expect((q.title, q.amount, q.due), ('rent', 1500000, '2026-12-01'));
      expect(q.repeat, isNotNull);
    });
    test('submit report fri !1', () {
      final q = p(tip('submit report fri !1'));
      expect((q.title, q.due, q.prio), ('submit report', '2026-11-27', 1));
    });
    test('call mom tomorrow *', () {
      final q = p(tip('call mom tomorrow *'));
      expect((q.title, q.due, q.star), ('call mom', '2026-11-26', true));
    });
    test('water plants every 3 days', () {
      final q = p(tip('water plants every 3 days'));
      expect(q.title, 'water plants');
      expect(q.repeat, isNotNull);
    });
    test('lunch 250', () {
      final q = p(tip('lunch 250'));
      expect((q.title, q.amount, q.income), ('lunch', 25000, false));
    });
    test('+5000 salary', () {
      final q = p(tip('+5000 salary'));
      expect((q.amount, q.income), (500000, true));
    });
    test('the list and the tests match', () => expect(kQuickTips.length, 9));
  });

  testWidgets('Stability & usage: crashes, the error log and the usage switch', (tester) async {
    addTearDown(health.reset);
    // Not loaded, so nothing is written; the page still reads and switches.
    health.data.add(TroubleEntry(DateTime.now().millisecondsSinceEpoch, Trouble.crash, 'StateError: boom'), 0);
    final app = fresh();
    await pump(tester, app, size: const Size(412, 2400));
    expect(find.text('1 crash'), findsOneWidget, reason: 'the hub row says it');
    await tester.tap(find.text('Stability'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthPage), findsOneWidget);
    expect(find.text('StateError: boom'), findsOneWidget);
    expect(find.text('Error log'), findsOneWidget);
    expect(find.text('Make it a bill'), findsNothing, reason: 'counts show only once on');
    await tester.tap(find.text('Count usage'));
    await tester.pumpAndSettle();
    expect(health.data.counting, isTrue);
    expect(find.text('Not shown yet'), findsNWidgets(kChipNames.length));
    await done(tester, app);
  });
}
