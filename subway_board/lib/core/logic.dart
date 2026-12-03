// Board logic that doesn't touch the UI: line matching, repeat occurrences,
// and merging imported/synced events into the store.
import 'ics.dart';
import 'model.dart';
import 'util.dart';

final _reEsc = RegExp(r'[.*+?^${}()|[\]\\]');

/// Picks the line whose keyword matches [title]/[loc] as a whole word; the
/// longest matching keyword wins. Null when nothing matches.
String? matchLine(AppData s, String? title, String? loc) {
  final text = ' ${title ?? ''} ${loc ?? ''} '.toLowerCase();
  String? best;
  var score = 0;
  for (final l in s.lines) {
    for (final w in l.kw.split(',').map((w) => w.trim().toLowerCase()).where((w) => w.isNotEmpty)) {
      if (w.length > score &&
          RegExp('(^|[^a-z0-9])${w.replaceAllMapped(_reEsc, (m) => '\\${m[0]}')}(\$|[^a-z0-9])').hasMatch(text)) {
        best = l.id;
        score = w.length;
      }
    }
  }
  return best;
}

/// The line an imported event goes on: the one whose keywords match, else the first.
String autoCat(AppData s, String? title, String? loc) => matchLine(s, title, loc) ?? s.lines.first.id;

final _meet = RegExp(
  r'''https?://[^\s<>"')]*(zoom\.us|meet\.google\.com|teams\.microsoft\.com|teams\.live\.com|webex\.com|whereby\.com|meet\.jit\.si)[^\s<>"')]*''',
  caseSensitive: false,
);

/// First video-call link found in the event's link, location or notes.
String? meetLink(Event ev) => _meet.firstMatch([ev.link, ev.loc, ev.notes].where((x) => x.isNotEmpty).join(' '))?[0];

/// The longest a timed event's length can be set to from its end time: a day.
const kMaxEventMin = 24 * 60;

/// Minutes from a start at [startMin] to an end at [endMin] (both minutes
/// after midnight). An end at or before the start is the next day, so
/// 10 PM to 2 AM is 4 hr and the same time is a full 24 hr, never more.
int lengthToEnd(int startMin, int endMin) {
  final d = (endMin - startMin) % kMaxEventMin;
  return d == 0 ? kMaxEventMin : d;
}

/// "Still going? · +30 min": an event offers it this long after it ends,
/// adds this many minutes a tap, and stops offering after this many taps.
const kStillGoingWindow = 30 * kMin;
const kStillGoingStep = 30;
const kStillGoingMax = 2;

/// How many times [ev] has been kept going (kept in its extras; 0 in older files).
int stillGoingTimes(Event ev) => switch (ev.extra['stillGoing']) {
  final num n => n.toInt(),
  _ => 0,
};

/// Whether [ev] offers "Still going?" at [now]: timed, ended in the last
/// 30 minutes, editable, and not kept going twice already.
bool offersStillGoing(Event ev, int now, {required bool readOnly}) =>
    !readOnly &&
    !ev.allDay &&
    ev.end < now &&
    now - ev.end <= kStillGoingWindow &&
    stillGoingTimes(ev) < kStillGoingMax;

/// Events from a read-only iCal link can only have their line and reminder changed.
bool isRO(AppData s, Event ev) => ev.source == 'ical' && s.settings.mode == 'ical';

/// All events and expanded repeat occurrences overlapping [from, to).
List<Event> occurrences(AppData s, int from, int to) {
  final out = <Event>[];
  for (final ev in s.events) {
    final rep = ev.repeat;
    if (rep != null && kRepeat.containsKey(rep.freq)) {
      if (ev.start > to) continue;
      final dur = ev.end - ev.start;
      final ex = (ev.exdates ?? const <int>[]).toSet();
      final starts = expand(ruleFor(ev), IcsDate(ev.allDay, wallL(ev.start), null), dur, Window(from, to));
      for (final st in starts) {
        final k = mkey(st);
        if (ex.contains(k)) continue;
        final e = ev.allDay ? addDays(st, (dur / kDay).round().clamp(1, 1 << 30)) : st + dur;
        if (st < to && e > from) {
          out.add(
            ev.copy()
              ..id = '${ev.id}::$k'
              ..seriesId = ev.id
              ..occKey = k
              ..start = st
              ..end = e,
          );
        }
      }
    } else if (ev.start < to && (ev.end > from || ev.start >= from)) {
      out.add(ev);
    }
  }
  return out;
}

/// How many events a sync or import added, updated and removed.
class MergeResult {
  final int added, updated, removed;
  const MergeResult(this.added, this.updated, this.removed);

  static const none = MergeResult(0, 0, 0);

  MergeResult operator +(MergeResult o) => MergeResult(added + o.added, updated + o.updated, removed + o.removed);

  /// "3 new, 1 updated, 0 removed"
  String get summary => '$added new, $updated updated, $removed removed';
}

/// Merges imported items into the store. Items are matched by key; a local
/// event with the same title and start is adopted instead of duplicated.
/// Hidden keys are skipped. With [reconcile], events from this source/feed
/// that are no longer present are removed.
MergeResult merge(AppData s, List<IcsItem> items, String source, String feed, {required bool reconcile}) {
  final seen = <String>{};
  final byKey = <String, int>{};
  for (var i = 0; i < s.events.length; i++) {
    final k = s.events[i].key;
    if (k != null) byKey[k] = i;
  }
  var a = 0, u = 0, r = 0;
  for (final it in items) {
    seen.add(it.key);
    if (s.hidden.containsKey(it.key)) continue;
    final i = byKey[it.key] ?? _localTwin(s, it);
    if (i >= 0) {
      final p = s.events[i];
      if (p.dirty) continue;
      if (_differs(p, it, source)) u++;
      s.events[i] = _updated(p, it, source, feed);
      byKey[it.key] = i;
    } else {
      s.events.add(_imported(s, it, source, feed));
      byKey[it.key] = s.events.length - 1;
      a++;
    }
  }
  if (reconcile) {
    final b = s.events.length;
    s.events.removeWhere((e) => e.source == source && e.feed == feed && !e.dirty && !seen.contains(e.key));
    r = b - s.events.length;
  }
  return MergeResult(a, u, r);
}

/// A one-off local event with [it]'s title and start (within a minute), to
/// adopt instead of adding a duplicate; -1 when there's none.
int _localTwin(AppData s, IcsItem it) => s.events.indexWhere(
  (e) =>
      e.key == null &&
      (e.source == 'local' || e.source == 'legacy') &&
      e.repeat == null &&
      e.title == it.title &&
      (e.start - it.start).abs() < kMin,
);

/// Whether taking [it] changes what [p] shows (counted as "updated").
bool _differs(Event p, IcsItem it, String source) =>
    p.source != source ||
    p.title != it.title ||
    p.loc != it.loc ||
    p.notes != it.notes ||
    p.start != it.start ||
    p.end != it.end ||
    p.allDay != it.allDay;

/// [p] with [it]'s details; its line, reminder and task stay.
Event _updated(Event p, IcsItem it, String source, String feed) => p.copy()
  ..key = it.key
  ..title = it.title
  ..loc = it.loc
  ..notes = it.notes
  ..link = it.link
  ..start = it.start
  ..end = it.end
  ..allDay = it.allDay
  ..source = source
  ..feed = feed
  ..gid = it.gid ?? p.gid
  ..calId = it.calId ?? p.calId
  ..sample = false;

/// A new event for [it]. A repeating event created on this device keeps its
/// line (and reminder, task) once Google expands it, from [AppData.seriesProps].
Event _imported(AppData s, IcsItem it, String source, String feed) {
  final hint = it.gid != null ? s.seriesProps[it.gid!.split('_').first] : null;
  final h = hint is Map ? hint : const <Object?, Object?>{};
  final hintCat = switch (h['cat']) {
    final String c when s.lines.any((l) => l.id == c) => c,
    _ => null,
  };
  return Event(
    id: uid(),
    cat: hintCat ?? autoCat(s, it.title, it.loc),
    catManual: h['catManual'] == true,
    remind: switch (h['remind']) {
      final num r => r.round(),
      _ => null,
    },
    task: switch (h['task']) {
      final String t => t,
      _ => null,
    },
    gid: it.gid,
    calId: it.calId,
    key: it.key,
    title: it.title,
    loc: it.loc,
    notes: it.notes,
    link: it.link,
    start: it.start,
    end: it.end,
    allDay: it.allDay,
    source: source,
    feed: feed,
  );
}

/// Display name for an iCal feed URL (the calendar id for Google links).
String feedName(String url) {
  try {
    final u = Uri.parse(url.replaceFirst(RegExp(r'^webcal:', caseSensitive: false), 'https:'));
    final m = RegExp(r'/ical/([^/]+)').firstMatch(u.path);
    return m != null ? Uri.decodeComponent(m[1]!) : u.host;
  } on FormatException catch (_) {
    return 'Calendar link'; // only a label: a link we can't parse still gets one
  }
}

// ---------- calendar preferences (stored in Settings.extra) ----------

const kWeekStarts = <(int, String)>[
  (DateTime.monday, 'Monday'),
  (DateTime.sunday, 'Sunday'),
  (DateTime.saturday, 'Saturday'),
];

/// How a week start day (ISO weekday) is saved: 'mon', 'sat' or 'sun'.
String weekStartKey(int day) => switch (normalizeWeekStart(day)) {
  DateTime.sunday => 'sun',
  DateTime.saturday => 'sat',
  _ => 'mon',
};

/// The week start day saved in [st], as an ISO weekday (Monday when unset).
int weekStartFromSettings(Settings st) => normalizeWeekStart(st.extra['weekStart']);

/// How the week views lay out a week: the calendar week (from the week start
/// day) or the seven days from the chosen day on.
const kWeekViews = <(String, String)>[('calendar', 'Calendar week'), ('next7', 'Next 7 days')];

/// Whether week views show the next 7 days (else the calendar week).
bool rollingWeekFromSettings(Settings st) => st.extra['weekView'] == 'next7';

/// The first day the week views show for a week containing [day].
int weekViewStart(int day, Settings st) =>
    rollingWeekFromSettings(st) ? sod(day) : weekStartOf(day, weekStartFromSettings(st));

const kTimeFormats = <(String, String)>[('system', 'System'), ('12h', '12-hour'), ('24h', '24-hour')];

/// The clock setting: '12h', '24h' or 'system' (follow the phone).
String timeFormatFromSettings(Settings st) {
  return switch (st.extra['timeFormat']) {
    final String v when v == '12h' || v == '24h' => v,
    _ => 'system',
  };
}

const kDefaultEventLengths = [15, 30, 45, 60, 90, 120];

/// How long a new event is, in minutes (one of [kDefaultEventLengths]; 30 when unset).
int defaultEventLengthFromSettings(Settings st) {
  final v = st.extra['defaultEventLength'];
  final n = v is num ? v.round() : (v is String ? int.tryParse(v.trim()) : null);
  return n != null && kDefaultEventLengths.contains(n) ? n : 30;
}

/// "45 min", "1 hr", "1 hr 30 min".
String eventLengthLabel(int minutes) => minutes < 60
    ? '$minutes min'
    : (minutes % 60 != 0 ? '${minutes ~/ 60} hr ${minutes % 60} min' : '${minutes ~/ 60} hr');

/// The line new events start on: the one picked in settings, else the first.
String defaultEventLineFromData(AppData s) {
  final v = s.settings.extra['defaultEventLine'];
  if (v is String && s.lines.any((l) => l.id == v)) return v;
  return s.lines.first.id;
}
