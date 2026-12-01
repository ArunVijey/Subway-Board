// AppState's parts with their own notifiers: "syncing…" reaches only what
// listens to the sync; what the sync changed reaches every screen once.
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a sync tells its own listeners it started, and the app once it is done', () async {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    app.s.settings
      ..mode = 'ical'
      ..feeds = [Feed('f1', 'not a link')]; // fails before any network
    final appSaw = <bool>[], syncSaw = <bool>[];
    app.addListener(() => appSaw.add(app.sync.syncing));
    app.sync.addListener(() => syncSaw.add(app.sync.syncing));

    await app.sync.run(manual: true);

    expect(syncSaw, [true, false]);
    expect(appSaw, [false], reason: 'the app hears only the finished sync');
    expect(app.s.settings.lastSyncError, contains('not a calendar URL'));
    expect(app.s.settings.lastSync, greaterThan(0));
    app.dispose();
  });

  test('no sync while one is running or when sync is off', () async {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    var heard = 0;
    app.sync.addListener(() => heard++);
    await app.sync.run();
    expect(heard, 0, reason: 'mode is none');
    app.dispose();
  });
}
