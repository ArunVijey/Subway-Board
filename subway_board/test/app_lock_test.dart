// App lock unit and widget tests:
// - Default off
// - Cold start, <60 s, ==60 s, and >60 s background lock decision logic
// - Backup restore preserves current device lock setting (does not turn lock on)
// - Channel mocking: cannot enable when canLock is false; turning on requires auth
// - LockGate + LockScreen dark look, Unlock re-prompt, light/dark, 1.5x text scale
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/lock_screen.dart';
import 'package:subwayboard/ui/settings_money.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const appChannel = MethodChannel('subwayboard/app');

  ({List<MethodCall> calls, void Function(bool) setCanLock, void Function(bool) setAuthResult}) mockAppChannel({
    bool canLock = true,
    bool authResult = true,
  }) {
    final calls = <MethodCall>[];
    var can = canLock;
    var auth = authResult;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, (
      call,
    ) async {
      calls.add(call);
      switch (call.method) {
        case 'canLock':
          return can;
        case 'authenticate':
          return auth;
        case 'setSecure':
          return null;
      }
      return null;
    });
    addTearDown(
      () =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, null),
    );
    return (calls: calls, setCanLock: (v) => can = v, setAuthResult: (v) => auth = v);
  }

  test('App lock defaults to off', () {
    final app = AppState(Alerts(), GoogleAuth());
    expect(app.lock.enabled, isFalse);
    expect(app.lock.locked, isFalse);
    expect(AppData().settings.extra.containsKey('appLock'), isFalse);
    app.dispose();
  });

  test('Lock decision logic handles cold start, <60s, ==60s, and >60s background', () {
    expect(shouldLockOnLaunch(enabled: false), isFalse);
    expect(shouldLockOnLaunch(enabled: true), isTrue);

    expect(shouldLockOnResume(enabled: false, alreadyLocked: false, pausedAtMs: 0, nowMs: 120000), isFalse);
    expect(shouldLockOnResume(enabled: true, alreadyLocked: false, pausedAtMs: 1000, nowMs: 30000), isFalse);
    expect(shouldLockOnResume(enabled: true, alreadyLocked: false, pausedAtMs: 1000, nowMs: 61000), isFalse);
    expect(shouldLockOnResume(enabled: true, alreadyLocked: false, pausedAtMs: 1000, nowMs: 61001), isTrue);
    expect(
      shouldLockOnResume(enabled: true, alreadyLocked: false, pausedAtMs: 1000, nowMs: 120000, authenticating: true),
      isFalse,
    );
    expect(shouldLockOnResume(enabled: true, alreadyLocked: true, pausedAtMs: null, nowMs: 120000), isTrue);
  });

  test('locking and unlocking tell the lock gate, not every screen', () async {
    mockAppChannel();
    final app = AppState(Alerts(), GoogleAuth());
    app.s.settings.extra['appLock'] = true;
    var appNotes = 0, lockNotes = 0;
    app.addListener(() => appNotes++);
    app.lock.addListener(() => lockNotes++);

    app.lock.applyColdStart();
    expect(await app.lock.unlock(), isTrue);
    expect(app.lock.locked, isFalse);
    expect(lockNotes, greaterThan(0));
    expect(appNotes, 0);

    // Turning App lock off is a setting: the settings screen hears it too.
    expect(await app.lock.setEnabled(false), isTrue);
    expect(app.lock.enabled, isFalse);
    expect(appNotes, 1);
    app.dispose();
  });

  test('AppState lifecycle locks on cold start and >60s background, not <60s', () async {
    final mock = mockAppChannel();
    var now = 1_000_000;
    final app = AppState(Alerts(), GoogleAuth())..lock.clock = () => now;
    app.s.settings.extra['appLock'] = true;

    // Cold start locks and enables FLAG_SECURE.
    app.lock.applyColdStart();
    expect(app.lock.locked, isTrue);
    expect(mock.calls.where((c) => c.method == 'setSecure').last.arguments, isTrue);

    // Unlock clears locked; FLAG_SECURE stays while App lock is on (2.9.5),
    // so the recents thumbnail never shows the app.
    expect(await app.lock.unlock(), isTrue);
    expect(app.lock.locked, isFalse);
    expect(mock.calls.where((c) => c.method == 'setSecure').map((c) => c.arguments), [true]);

    // Background for 45 seconds -> remains unlocked.
    app.paused();
    now += 45 * 1000;
    app.resumed();
    expect(app.lock.locked, isFalse);

    // Background for 61 seconds -> locks again.
    app.paused();
    now += 61 * 1000;
    app.resumed();
    expect(app.lock.locked, isTrue);
    expect(mock.calls.where((c) => c.method == 'setSecure').last.arguments, isTrue);

    // Failed unlock stays locked.
    mock.setAuthResult(false);
    expect(await app.lock.unlock(), isFalse);
    expect(app.lock.locked, isTrue);

    app.dispose();
  });

  test('A failed screen-lock check keeps the app locked and App lock on', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'canLock') throw PlatformException(code: 'boom');
      if (call.method == 'authenticate') return false;
      return null;
    });
    addTearDown(
      () =>
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, null),
    );
    final app = AppState(Alerts(), GoogleAuth());
    app.s.settings.extra['appLock'] = true;
    app.lock.applyColdStart();

    expect(await app.lock.unlock(), isFalse);
    expect(app.lock.locked, isTrue);
    expect(app.lock.enabled, isTrue);
    expect(calls, contains('authenticate'), reason: 'falls back to asking for the screen lock');

    app.dispose();
  });

  test('Backup restore does not turn app lock on and keeps device lock setting', () {
    final app = AppState(Alerts(), GoogleAuth());
    expect(app.lock.enabled, isFalse);

    final backupWithLockOn = {
      'events': <dynamic>[],
      'settings': {'appLock': true},
    };
    app.restoreBackup(backupWithLockOn);
    expect(app.lock.enabled, isFalse);

    // Device already has lock on -> restoring a backup without lock keeps it on.
    app.s.settings.extra['appLock'] = true;
    final backupWithoutLock = {'events': <dynamic>[], 'settings': <String, dynamic>{}};
    app.restoreBackup(backupWithoutLock);
    expect(app.lock.enabled, isTrue);

    app.dispose();
  });

  test('Setting cannot be enabled when canLock is false, and requires auth when true', () async {
    final mock = mockAppChannel(canLock: false);
    final app = AppState(Alerts(), GoogleAuth());

    expect(await app.lock.setEnabled(true), isFalse);
    expect(app.lock.enabled, isFalse);
    expect(mock.calls.where((c) => c.method == 'authenticate'), isEmpty);

    // Device has lock, but user cancels authentication -> stays off.
    mock.setCanLock(true);
    mock.setAuthResult(false);
    expect(await app.lock.setEnabled(true), isFalse);
    expect(app.lock.enabled, isFalse);
    expect(mock.calls.where((c) => c.method == 'authenticate'), hasLength(1));

    // User authenticates -> turns on.
    mock.setAuthResult(true);
    expect(await app.lock.setEnabled(true), isTrue);
    expect(app.lock.enabled, isTrue);

    app.dispose();
  });

  testWidgets('MoneySettingsPage Privacy group disables App lock when canLock is false and authenticates when true', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final mock = mockAppChannel(canLock: false);
    final app = AppState(Alerts(), GoogleAuth());

    Widget wrap(Pal pal, double textScale) => ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        builder: (context, w) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: PalScope(pal: pal, child: w!),
        ),
        home: const MoneySettingsPage(),
      ),
    );

    await tester.pumpWidget(wrap(Pal.dark, 1.0));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Set a screen lock in phone settings first'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('PRIVACY'), findsOneWidget);
    expect(find.text('App lock'), findsOneWidget);
    expect(find.text('Set a screen lock in phone settings first'), findsOneWidget);

    final switchFinder = find.descendant(
      of: find.ancestor(of: find.text('App lock'), matching: find.byType(Row)).first,
      matching: find.byType(PillSwitch),
    );
    expect(tester.widget<PillSwitch>(switchFinder).onChanged, isNull);

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(app.lock.enabled, isFalse);
    expect(mock.calls.where((c) => c.method == 'authenticate'), isEmpty);

    // Now simulate device having screen lock enabled, in light theme at 1.5x text scale.
    mock.setCanLock(true);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(wrap(Pal.lightPal, 1.5));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Locks the whole app with your screen lock'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Locks the whole app with your screen lock'), findsOneWidget);
    expect(tester.widget<PillSwitch>(switchFinder).onChanged, isNotNull);

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(mock.calls.where((c) => c.method == 'authenticate'), hasLength(1));
    expect(app.lock.enabled, isTrue);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('LockGate hides content behind dark LockScreen and Unlock button re-prompts', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final mock = mockAppChannel(authResult: false);
    final app = AppState(Alerts(), GoogleAuth());
    app.s.settings.extra['appLock'] = true;
    app.lock.applyColdStart();

    var contentTapped = false;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: PalScope(
              pal: Pal.lightPal,
              child: LockGate(child: child!),
            ),
          ),
          home: Scaffold(
            body: Center(
              child: ElevatedButton(onPressed: () => contentTapped = true, child: const Text('Secret Balance')),
            ),
          ),
        ),
      ),
    );
    // Post-frame auto-prompt runs once and fails (authResult: false).
    await tester.pumpAndSettle();

    expect(find.text('SUBWAY BOARD'), findsOneWidget);
    expect(find.text('Subway Board'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.text('Unlock'), findsOneWidget);
    expect(find.text('Secret Balance'), findsNothing);
    expect(find.text('Secret Balance', skipOffstage: false), findsOneWidget);
    expect(contentTapped, isFalse);
    expect(mock.calls.where((c) => c.method == 'authenticate'), hasLength(1));

    // Lock screen keeps dark board background even when app theme is light.
    final lockScaffold = tester.widget<Scaffold>(
      find.ancestor(of: find.text('Unlock'), matching: find.byType(Scaffold)),
    );
    expect(lockScaffold.backgroundColor, Pal.dark.bg);

    // Tapping Unlock re-prompts and unlocks when auth succeeds.
    mock.setAuthResult(true);
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();

    expect(mock.calls.where((c) => c.method == 'authenticate'), hasLength(2));
    expect(app.lock.locked, isFalse);
    expect(find.text('Unlock'), findsNothing);
    expect(find.text('Secret Balance'), findsOneWidget);

    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
