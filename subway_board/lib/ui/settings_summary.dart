// The daily summary's rows, each beside the alerts it sums up: the morning
// timetable (the day's departures first) in Calendar → Alerts, before platform
// announcements (whose line list can run long); the evening wrap-up (the day's money first) in Money →
// Alerts, after the evening log reminder, whose place it takes at the same
// time. Each is a switch, then its time once on. Not a hub row: the hub must
// fit one screen.
import 'package:material_ui/material_ui.dart';

import '../app/store.dart';
import '../core/tasks.dart';
import 'settings_rows.dart';
import 'widgets.dart';

/// Today's timetable, for Calendar → Alerts (which shows the notifications-off banner).
List<Widget> morningSummaryRows(BuildContext context, AppState app) {
  final p = app.summaryPrefs;
  return _rows(
    context,
    app,
    label: 'Today’s timetable',
    what: 'Morning summary: departures, to-dos, bills',
    when: 'Each morning',
    timeLabel: 'Timetable time',
    on: p.morning,
    at: p.morningAt,
    setOn: p.setMorning,
    setAt: p.setMorningAt,
  );
}

/// End of line, for Money → Alerts (which shows the notifications-off banner).
List<Widget> eveningSummaryRows(BuildContext context, AppState app) {
  final p = app.summaryPrefs;
  return _rows(
    context,
    app,
    label: 'End of line',
    what: 'Evening summary: spent, left a day, to-dos open',
    when: 'Each evening',
    timeLabel: 'End of line time',
    on: p.evening,
    at: p.eveningAt,
    setOn: p.setEvening,
    setAt: p.setEveningAt,
  );
}

List<Widget> _rows(
  BuildContext context,
  AppState app, {
  required String label,
  required String what,
  required String when,
  required String timeLabel,
  required bool on,
  required int at,
  required void Function(bool) setOn,
  required void Function(int) setAt,
}) {
  final notifyOn = app.notifyOn;
  final time = minLabel(at, use24h: app.use24h);
  return [
    SettingsSwitchRow(
      label: label,
      subtitle: !on ? what : '$when at $time${app.lock.enabled ? ' · counts only while App lock is on' : ''}',
      value: on,
      onChanged: notifyOn ? setOn : null,
    ),
    if (on)
      SettingsValueRow(
        label: timeLabel,
        value: time,
        onTap: notifyOn
            ? () async {
                final x = await pickTime(context, TimeOfDay(hour: at ~/ 60, minute: at % 60));
                if (x != null) setAt(x.hour * 60 + x.minute);
              }
            : null,
      ),
  ];
}
