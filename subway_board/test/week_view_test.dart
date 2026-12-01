// The Week view setting: calendar week (from the week start day) or the next
// 7 days from the chosen day, in the app and in what the widget is sent.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/json.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/widget_bridge.dart';
import 'package:subwayboard/ui/board.dart' show weekTitle;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wednesday 2 Dec 2026, 10:00.
  final wed = DateTime(2026, 12, 2, 10).millisecondsSinceEpoch;
  final real = nowMs;
  setUp(() => nowMs = () => wed);
  tearDown(() => nowMs = real);

  AppState fresh() => AppState(Alerts(), GoogleAuth())..s.events = [];
  int day(int y, int m, int d) => DateTime(y, m, d).millisecondsSinceEpoch;

  test('calendar week is the default and follows the week start day', () {
    final app = fresh();
    expect(app.calendarPrefs.rollingWeek, isFalse);
    expect(app.calendarPrefs.weekViewFirst(wed), day(2026, 11, 30)); // Monday
    app.calendarPrefs.setWeekStart(DateTime.sunday);
    expect(app.calendarPrefs.weekViewFirst(wed), day(2026, 11, 29));
    expect(weekTitle(app, app.calendarPrefs.weekViewFirst(wed)), 'THIS WEEK');
  });

  test('next 7 days starts on the chosen day', () {
    final app = fresh()..calendarPrefs.setRollingWeek(true);
    expect(app.calendarPrefs.weekViewFirst(wed), day(2026, 12, 2));
    expect(app.calendarPrefs.weekViewFirst(day(2026, 12, 9) + 5 * kHour), day(2026, 12, 9));
    expect(weekTitle(app, day(2026, 12, 2)), 'NEXT 7 DAYS');
    expect(weekTitle(app, day(2026, 12, 9)), 'WEEK');
  });

  test('the setting survives a save and can be turned back off', () {
    final app = fresh()..calendarPrefs.setRollingWeek(true);
    final back = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>);
    expect(rollingWeekFromSettings(back.settings), isTrue);
    app.calendarPrefs.setRollingWeek(false);
    expect(app.s.settings.extra.containsKey('weekView'), isFalse);
    expect(app.calendarPrefs.rollingWeek, isFalse);
  });

  test('the widget is told which week view to draw', () {
    final app = fresh();
    Map<dynamic, dynamic> snap() => jsonDecode(WidgetBridge.snapshot(app.s)) as Map<dynamic, dynamic>;
    expect(snap().flag('rollingWeek'), isFalse);
    app.calendarPrefs.setRollingWeek(true);
    expect(snap().flag('rollingWeek'), isTrue);
  });
}
