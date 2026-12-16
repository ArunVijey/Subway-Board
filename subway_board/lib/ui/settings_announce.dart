// Calendar settings → Alerts: platform announcements (a notice before each
// event), their lead time, and lines to keep quiet.
import 'package:material_ui/material_ui.dart';

import '../app/store.dart';
import '../core/announce.dart';
import 'settings_rows.dart';
import 'widgets.dart';

/// The rows, for the Alerts group (which shows the notifications-off banner).
/// Only the switch shows until it's on.
List<Widget> announceRows(BuildContext context, AppState app) {
  final p = app.calendarPrefs;
  final notifyOn = app.notifyOn;
  final on = p.announce;
  final muted = p.announceMuted;
  return [
    SettingsSwitchRow(
      label: 'Platform announcements',
      subtitle: !on
          ? 'A notice before each event departs'
          : (app.lock.enabled ? 'Line and time only while App lock is on' : 'Departure-board notice for each event'),
      value: on,
      onChanged: notifyOn ? p.setAnnounce : null,
    ),
    if (on) ...[
      SettingsValueRow(
        label: 'Announce',
        value: announceLeadLabel(p.announceLead),
        onTap: notifyOn
            ? () async {
                final x = await pickOption<int>(context, 'Announce', [
                  for (final m in kAnnounceLeads) (m, announceLeadLabel(m)),
                ], p.announceLead);
                if (x != null) p.setAnnounceLead(x);
              }
            : null,
      ),
      for (final l in app.s.lines)
        SettingsSwitchRow(
          label: '${l.label} · ${l.name}',
          subtitle: muted.contains(l.id) ? 'Muted' : null,
          value: !muted.contains(l.id),
          onChanged: notifyOn ? (v) => p.setAnnounceMuted(l.id, !v) : null,
        ),
    ],
  ];
}
