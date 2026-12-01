// Things the app has relied on without a test until now:
// - saving while App lock is being turned on (the screen-lock prompt is up)
//   loses neither the edit nor the setting, and a cancelled prompt keeps the edit;
// - a sync while offline keeps every event (and unsent edits), says why on
//   the sync line, and doesn't fill the error log.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/error_log.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';

/// No network: every connection fails the way it does in flight mode.
class _OfflineClient implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      Future.error(SocketException('Failed host lookup: ${url.host}'));

  @override
  void close({bool force = false}) {}

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const appChannel = MethodChannel('subwayboard/app');
  setUp(errorLog.clear);

  group('saving while App lock changes', () {
    late Directory dir;
    late Completer<bool> auth;

    setUp(() {
      dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-lock-$pid');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      AppPlatform.useStartArgs(['docs=${dir.path}']);
      auth = Completer<bool>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, (
        call,
      ) async {
        return switch (call.method) {
          'canLock' => true,
          'authenticate' => auth.future, // the prompt stays up until the test answers
          _ => null,
        };
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(appChannel, null);
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    String saved() => File('${dir.path}${Platform.pathSeparator}subway3.json').readAsStringSync();

    test('an edit saved while the prompt is up, then the prompt confirmed: both are kept', () async {
      final app = AppState(Alerts(), GoogleAuth());
      await app.load(headless: true); // each save writes at once
      final turningOn = app.lock.setEnabled(true);
      await Future<void>.delayed(Duration.zero);
      expect(app.lock.authenticating, isTrue);

      app.s.lines.first.name = 'Edited meanwhile';
      app.save();
      auth.complete(true);
      expect(await turningOn, isTrue);
      await app.flush();

      expect(app.lock.enabled, isTrue);
      expect(app.lock.authenticating, isFalse);
      expect(app.lock.locked, isFalse);
      expect(saved(), contains('Edited meanwhile'));
      expect(saved(), contains('"appLock":true'));
      app.dispose();
    });

    test('the prompt cancelled: App lock stays off, the edit is still saved', () async {
      final app = AppState(Alerts(), GoogleAuth());
      await app.load(headless: true);
      final turningOn = app.lock.setEnabled(true);
      await Future<void>.delayed(Duration.zero);
      app.s.lines.first.name = 'Edited meanwhile';
      app.save();
      auth.complete(false);
      expect(await turningOn, isFalse);
      await app.flush();

      expect(app.lock.enabled, isFalse);
      expect(saved(), contains('Edited meanwhile'));
      expect(saved(), isNot(contains('"appLock":true')));
      app.dispose();
    });
  });

  group('syncing while offline', () {
    test('iCal: the feed\'s events stay, the sync line says why, nothing is logged', () async {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.settings
        ..mode = 'ical'
        ..feeds = [Feed('f1', 'https://calendar.example.com/basic.ics')];
      app.s.events.add(
        Event(id: 'e1', title: 'From the feed', cat: 'A', start: 1, end: 2, source: 'ical', feed: 'f1', key: 'f1:x'),
      );
      final syncSaw = <bool>[];
      app.sync.addListener(() => syncSaw.add(app.sync.syncing));

      await HttpOverrides.runZoned(() => app.sync.run(manual: true), createHttpClient: (_) => _OfflineClient());

      expect(app.s.events.map((e) => e.id), ['e1']);
      expect(app.s.settings.lastSyncError, contains('could not connect'));
      expect(app.s.settings.lastSyncMsg, '0 new, 0 updated, 0 removed');
      expect(app.sync.syncing, isFalse);
      expect(syncSaw, [true, false]);
      expect(errorLog.entries, isEmpty, reason: 'offline is said on the sync line, not logged');
      app.dispose();
    });

    test('Google: a background sync while signed out keeps unsent edits for later', () async {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.settings.mode = 'api';
      app.s.events.add(
        Event(id: 'g1', title: 'Edited offline', cat: 'A', start: 1, end: 2, source: 'gapi', feed: 'primary')
          ..dirty = true,
      );

      await app.sync.run(); // not from a tap: no sign-in prompt

      expect(app.s.events.single.id, 'g1');
      expect(app.s.events.single.dirty, isTrue, reason: 'still waiting to go to Google');
      expect(app.s.settings.lastSyncError, contains('Not connected'));
      expect(app.sync.syncing, isFalse);
      expect(errorLog.entries, isEmpty);
      app.dispose();
    });
  });
}
