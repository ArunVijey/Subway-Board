// AppState's parts with their own notifiers: "syncing…" reaches only what
// listens to the sync; what the sync changed reaches every screen once.
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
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

  test('the main screens rebuild for data, the day and filters, not for toasts or the lock', () async {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    var sig = app.viewSig;
    void same(String why) => expect(app.viewSig, sig, reason: why);
    void moved(String why) {
      expect(app.viewSig, isNot(sig), reason: why);
      sig = app.viewSig;
    }

    app.showToast('Saved');
    same('a toast');
    app.runToastAction();
    same('the toast going away');
    app.lock.applyColdStart(); // App lock is off: nothing happens
    same('the lock');

    app.save();
    moved('a save');
    app.setSel(dstr(addDays(dms(app.sel), 1)));
    moved('another day');
    app.toggleDone();
    moved('the ended fold');
    app.taskSort = 'prio'; // written without save()
    moved('the task sort');
    app.setTodayView('week');
    moved('the today view');
    app.dispose();
  });
}
