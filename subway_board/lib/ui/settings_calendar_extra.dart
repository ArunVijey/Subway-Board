// Extra Calendar preferences: week start, clock format, default event length, and default line.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart';
import 'settings_rows.dart';
import 'widgets.dart';

class CalendarExtraSettings extends StatelessWidget {
  const CalendarExtraSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final weekStart = app.weekStart;
    final timeFormat = app.timeFormat;
    final defaultLen = app.defaultEventLength;
    final defaultLine = app.lineOf(app.defaultEventLine);

    return SettingsGroup(
      title: 'Preferences',
      children: [
        SettingsValueRow(
          label: 'Week starts on',
          value: kWeekStarts.firstWhere((o) => o.$1 == weekStart).$2,
          onTap: () async {
            final x = await pickOption<int>(context, 'Week starts on', kWeekStarts, weekStart);
            if (x != null) app.setWeekStart(x);
          },
        ),
        SettingsValueRow(
          label: 'Time format',
          value: kTimeFormats.firstWhere((o) => o.$1 == timeFormat).$2,
          onTap: () async {
            final x = await pickOption<String>(context, 'Time format', kTimeFormats, timeFormat);
            if (x != null) app.setTimeFormat(x);
          },
        ),
        SettingsValueRow(
          label: 'Default event length',
          value: eventLengthLabel(defaultLen),
          onTap: () async {
            final x = await pickOption<int>(
              context,
              'Default event length',
              [for (final m in kDefaultEventLengths) (m, eventLengthLabel(m))],
              defaultLen,
            );
            if (x != null) app.setDefaultEventLength(x);
          },
        ),
        SettingsValueRow(
          label: 'Default line',
          subtitle: 'For new events',
          value: defaultLine.name,
          valueLeading: LineBadge(defaultLine, size: 20, fontSize: 10),
          onTap: () async {
            final x = await pickOption<String>(
              context,
              'Default line',
              [for (final l in app.s.lines) (l.id, '${l.label} · ${l.name}')],
              defaultLine.id,
            );
            if (x != null) app.setDefaultEventLine(x);
          },
        ),
      ],
    );
  }
}
