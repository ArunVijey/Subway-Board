// Save → load → save gives back exactly the same file: for the sample data
// (calendar, tasks, money), for a Budget app import, and through a backup.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/demo.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/budget_import.dart';
import 'package:subwayboard/core/json.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

import 'fixtures/budget_sample.dart';

/// What a save writes, then what loading that and saving again writes. Good
/// data reads without anything to repair.
(String, String) saveLoadSave(AppData d) {
  final first = jsonEncode(d.toJson());
  final report = ReadReport();
  final again = jsonEncode(readReported(report, () => normalize(jsonDecode(first) as Map<String, dynamic>)).toJson());
  expect(report.issues, isEmpty, reason: 'nothing to repair in good data');
  return (first, again);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppData sample() {
    final d = AppData();
    seedDemo(d);
    seedDemoMoney(d);
    return d;
  }

  test('the sample data saves, loads and saves the same', () {
    final d = sample();
    expect(d.events, isNotEmpty);
    expect(d.tasks, isNotEmpty);
    expect(d.money.txns, isNotEmpty);
    final (first, again) = saveLoadSave(d);
    expect(again, first);
  });

  test('loading is settled: a second round changes nothing either', () {
    final (_, once) = saveLoadSave(sample());
    final twice = jsonEncode(normalize(jsonDecode(once) as Map<String, dynamic>).toJson());
    expect(twice, once);
  });

  test('a Budget app import saves, loads and saves the same', () {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    final r = readBudgetBackup(budgetSampleBackup(), app.s.money);
    expect(r, isNotNull);
    app.importBudget(r!);
    expect(app.s.money.txns, isNotEmpty);
    expect(app.s.money.accounts, isNotEmpty);
    final (first, again) = saveLoadSave(app.s);
    expect(again, first);
    app.dispose();
  });

  test('a backup restores to the same data', () {
    final app = AppState(Alerts(), GoogleAuth())..s = sample();
    final before = jsonEncode(app.s.toJson());
    final parsed = app.readBackup(app.backupJson());
    expect(parsed, isNotNull);
    app.restoreBackup(parsed!.$1);
    expect(jsonEncode(app.s.toJson()), before);
    app.dispose();
  });

  test('bad values are repaired as before, and the report names each field', () {
    Map<String, dynamic> bad() => {
      'lines': [
        {'id': 'A', 'name': 'Work'},
        {'id': 'AA', 'name': 'Not a line'},
      ],
      'events': [
        {'id': 'e1', 'title': 'Fine', 'start': 1790000000000, 'end': 1790003600000, 'cat': 'A'},
        {'id': 'e2', 'title': 'No start'},
      ],
      'tasks': [
        {'id': 't1', 'title': 'Fine', 'created': 1},
        {'id': 't2', 'title': 'Odd star', 'star': 'yes', 'created': 1},
      ],
      'settings': {'theme': 'purple', 'lastSync': 'yesterday', 'sound': 'loud'},
      'money': {
        'cats': [
          {'id': 'food', 'name': 'Food'},
          'not a record',
        ],
        'txns': [
          {'id': 'x1', 'at': 1790000000000, 'amount': 'abc'},
          {'id': 'x2', 'at': 1790000000000, 'amount': 'n/a'},
          {'id': 'x3', 'at': 1790000000000, 'amount': 500, 'cat': 'food'},
        ],
      },
    };
    final report = ReadReport();
    final reported = readReported(report, () => normalize(bad()));
    // The same data as reading without a report.
    expect(jsonEncode(reported.toJson()), jsonEncode(normalize(bad()).toJson()));
    expect(reported.lines.map((l) => l.id), ['A']);
    expect(reported.events, hasLength(1));
    expect(reported.money.txns, hasLength(1));
    expect(reported.settings.theme, 'system');

    expect(
      report.issues,
      containsAll(<String>[
        'lines: dropped 1 lines without a letter A-Z as id',
        'events: dropped 1 events with no start time',
        'tasks · star: not true/false',
        'settings · theme: unknown value "purple"',
        'settings · lastSync: not a number',
        'settings · sound: not true/false',
        'money.cats: dropped 1 categories with no id or name',
        'money.txns · amount: not a number (×2)',
        'money.txns: dropped 2 transactions with no date or amount',
      ]),
    );
    expect(report.summary(), startsWith('Repaired while reading: '));
  });
}
