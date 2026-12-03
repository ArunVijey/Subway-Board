// 2.12 #15: with App lock on, the home-screen widget shows times and lines,
// but no titles, places or amounts. A setting turns that off.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/widget_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final t0 = DateTime(2026, 12, 3, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  int at(int d, int h) => DateTime(2026, 12, d, h).millisecondsSinceEpoch;

  const secrets = ['Therapy', 'Dr. Mehta clinic', 'Pay loan EMI', 'Pharmacy', 'Medical', '₹', '2,400', '18,000', '650'];

  AppData data({bool lock = true}) {
    final s = AppData()
      ..events = [Event(id: 'e', title: 'Therapy', loc: 'Dr. Mehta clinic', cat: 'A', start: at(3, 18), end: at(3, 19))]
      ..tasks = [Task(id: 't', title: 'Pay loan EMI', cat: 'B', due: '2026-12-03', amount: 1800000, prio: 1)];
    final med = MCat(id: 'med', name: 'Medical', emoji: '💊', color: '#f87171');
    s.money
      ..cats.add(med)
      ..txns = [
        Txn(id: 'x', title: 'Pharmacy', cat: 'med', at: at(3, 9), amount: 240000),
        Txn(id: 'y', title: 'Refund', cat: 'med', at: at(2, 9), amount: 65000, income: true),
      ];
    if (lock) s.settings.extra['appLock'] = true;
    return s;
  }

  test('locked: no title, place, category or amount anywhere in what the widget gets', () {
    final snap = WidgetBridge.snapshot(data());
    for (final w in secrets) {
      expect(snap.contains(w), isFalse, reason: '"$w" reached the widget');
    }
    final j = jsonDecode(snap) as Map<String, dynamic>;
    expect(j['private'], true);
    final ev = (j['events'] as List).single as Map<String, dynamic>;
    final s = AppData();
    expect(ev['title'], s.lineOf('A').name, reason: 'the line stands in for the title');
    expect((ev['start'], ev['cat']), (at(3, 18), 'A'), reason: 'time and line stay');
    final task = (j['tasks'] as List).single as Map<String, dynamic>;
    expect(task['title'], 'Task', reason: 'its line shows under it already');
    expect(task['amt'], WidgetBridge.kHidden);
    final txns = (j['txns'] as List).cast<Map<String, dynamic>>();
    expect(txns.map((t) => t['title']), containsAll(['Spent', 'Money in']));
    expect(txns.every((t) => t['amt'].toString().contains(WidgetBridge.kHidden)), isTrue);
    final days = (j['days'] as Map).values.cast<Map<String, dynamic>>();
    expect(days.expand((d) => d.values), everyElement(WidgetBridge.kHidden));
  });

  test('unlocked: everything shows, as before', () {
    final snap = WidgetBridge.snapshot(data(lock: false));
    for (final w in ['Therapy', 'Dr. Mehta clinic', 'Pay loan EMI', 'Pharmacy', 'Medical', '18,000']) {
      expect(snap.contains(w), isTrue, reason: w);
    }
    expect((jsonDecode(snap) as Map).containsKey('private'), isFalse);
  });

  test('locked, with "Hide details on the widget" off: everything shows', () {
    final s = data()..settings.extra['widgetPrivate'] = false;
    expect(WidgetBridge.snapshot(s).contains('Therapy'), isTrue);
  });

  test('the setting: on by default, saved only when off', () {
    final app = AppState(Alerts(), GoogleAuth());
    expect(app.widgetPrivate, isTrue);
    expect(app.s.settings.extra.containsKey('widgetPrivate'), isFalse);
    app.setWidgetPrivate(false);
    expect(app.s.settings.extra['widgetPrivate'], false);
    app.setWidgetPrivate(true);
    expect(app.s.settings.extra.containsKey('widgetPrivate'), isFalse);
    app.dispose();
  });
}
