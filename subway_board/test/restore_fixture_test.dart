// 2.12 #17: a real-shaped backup file, frozen on 2026-12-03 (backup format
// 3, the sample data), still restores with the same totals. If a change to
// the data format breaks reading older backups, this fails in check.sh.
// Don't regenerate the file: add a new one next to it for a new format.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/ledger.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final text = File('test/fixtures/backup_v3_2026-12.json').readAsStringSync();

  test('reads as a Subway Board backup, with when it was made', () {
    final app = AppState(Alerts(), GoogleAuth());
    final b = app.readBackup(text);
    expect(b, isNotNull);
    expect(b!.$2, '2026-12-03T04:30:00.000Z');
    app.dispose();
  });

  test('restores with the same totals', () {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    app.restoreBackup(app.readBackup(text)!.$1);
    final s = app.s, m = s.money;
    expect(s.lines.length, 6);
    expect(s.events.length, 6);
    expect(s.tasks.length, 8);
    expect(s.tasks.where((t) => !t.done).length, 7);
    expect(m.txns.length, 70);
    expect(m.accounts.length, 6);
    expect(m.cats.length, 10);
    final bal = balances(m);
    expect(bal['demo-a1'], 33040000);
    expect(bal['demo-a2'], -13085000);
    expect(bal['demo-a3'], 274000);
    expect(netWorth(m, bal), 26658000, reason: '₹2,66,580 net worth');
    app.dispose();
  });

  test('a restore and a fresh backup read back the same', () {
    final app = AppState(Alerts(), GoogleAuth());
    app.restoreBackup(app.readBackup(text)!.$1);
    final again = AppState(Alerts(), GoogleAuth());
    again.restoreBackup(again.readBackup(app.backupJson())!.$1);
    expect(again.s.toJson(), app.s.toJson());
    app.dispose();
    again.dispose();
  });
}
