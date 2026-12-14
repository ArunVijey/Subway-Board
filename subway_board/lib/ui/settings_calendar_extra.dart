// Extra Calendar preferences: week start, week view, clock format, default event length, and default line.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart';
import 'settings_rows.dart';
import 'widgets.dart';

class CalendarExtraSettings extends StatelessWidget {
  const CalendarExtraSettings({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, int>((a) => a.dataRev);
    final app = context.read<AppState>();
    final weekStart = app.calendarPrefs.weekStart;
    final timeFormat = app.calendarPrefs.timeFormat;
    final defaultLen = app.calendarPrefs.defaultEventLength;
    final defaultLine = app.lineOf(app.calendarPrefs.defaultEventLine);

    return SettingsGroup(
      title: 'Preferences',
      children: [
        SettingsValueRow(
          label: 'Week starts on',
          value: kWeekStarts.firstWhere((o) => o.$1 == weekStart).$2,
          onTap: () async {
            final x = await pickOption<int>(context, 'Week starts on', kWeekStarts, weekStart);
            if (x != null) app.calendarPrefs.setWeekStart(x);
          },
        ),
        SettingsValueRow(
          label: 'Week view',
          subtitle: 'Today, the board and the widget',
          value: app.calendarPrefs.rollingWeek ? 'Next 7 days' : 'Calendar week',
          onTap: () async {
            final x = await pickOption<String>(
              context,
              'Week view',
              kWeekViews,
              app.calendarPrefs.rollingWeek ? 'next7' : 'calendar',
            );
            if (x != null) app.calendarPrefs.setRollingWeek(x == 'next7');
          },
        ),
        SettingsValueRow(
          label: 'Time format',
          value: kTimeFormats.firstWhere((o) => o.$1 == timeFormat).$2,
          onTap: () async {
            final x = await pickOption<String>(context, 'Time format', kTimeFormats, timeFormat);
            if (x != null) app.calendarPrefs.setTimeFormat(x);
          },
        ),
        SettingsValueRow(
          label: 'Default event length',
          value: eventLengthLabel(defaultLen),
          onTap: () async {
            final x = await pickOption<int>(context, 'Default event length', [
              for (final m in kDefaultEventLengths) (m, eventLengthLabel(m)),
            ], defaultLen);
            if (x != null) app.calendarPrefs.setDefaultEventLength(x);
          },
        ),
        SettingsValueRow(
          label: 'Default line',
          subtitle: 'For new events',
          value: defaultLine.name,
          valueLeading: LineBadge(defaultLine, size: 20, fontSize: 10),
          onTap: () async {
            final x = await pickOption<String>(context, 'Default line', [
              for (final l in app.s.lines) (l.id, '${l.label} · ${l.name}'),
            ], defaultLine.id);
            if (x != null) app.calendarPrefs.setDefaultEventLine(x);
          },
        ),
      ],
    );
  }
}
