// Platform announcements: a departure-board notice shortly before each event
// starts ("GYM · departs in 10 min"). Worked out here from the board's events,
// so the app only hands the list to the notification scheduler.
import 'model.dart';
import 'util.dart';

/// Lead times offered (minutes before the start).
const kAnnounceLeads = [5, 10, 15, 30];

/// Default lead time.
const kAnnounceLeadDefault = 10;

/// Saved keys (Settings.extra).
const kAnnounceKey = 'announce', kAnnounceLeadKey = 'announceLead', kAnnounceMuteKey = 'announceMute';

/// "10 min before".
String announceLeadLabel(int m) => '$m min before';

/// One announcement to schedule. [occ] is the occurrence's id (a repeat's
/// occurrences each have their own), [color] the line's colour as 0xAARRGGBB.
class Announcement {
  final int at;
  final String occ, title, body;
  final int color;
  const Announcement(this.at, this.occ, this.title, this.body, this.color);
}

/// The announcements for [events] (occurrences already expanded, as on the
/// board): [lead] minutes before each timed event that starts after [now].
/// All-day events, events on [muted] lines and events set to "No alerts" are
/// skipped; so is one whose announcement time has already passed. With
/// [private] (App lock on) the text shows the line and time, never the title
/// or place.
List<Announcement> announcements(
  Iterable<Event> events, {
  required int now,
  required int lead,
  required Set<String> muted,
  required bool private,
  required bool use24h,
  required Line Function(String id) lineOf,
}) {
  final out = <Announcement>[];
  for (final ev in events) {
    if (ev.allDay || ev.remind == -1 || muted.contains(ev.cat)) continue;
    final at = ev.start - lead * kMin;
    if (at <= now) continue;
    final line = lineOf(ev.cat);
    final time = fmtT(ev.start, use24h: use24h);
    final departs = 'departs in $lead min';
    final (title, body) = private
        ? ('Line ${line.name} · $departs', time)
        : (
            '${ev.title.trim().isEmpty ? 'UNTITLED' : ev.title.trim().toUpperCase()} · $departs',
            ['Line ${line.name}', time, if (ev.loc.trim().isNotEmpty) ev.loc.trim()].join(' · '),
          );
    out.add(Announcement(at, ev.id, title, body, _argb(line.color)));
  }
  return out;
}

int _argb(String hex) {
  final v = hex.startsWith('#') && hex.length == 7 ? int.tryParse(hex.substring(1), radix: 16) : null;
  return (v ?? 0x1d6cf2) | 0xFF000000;
}
