// iCalendar parsing, RRULE expansion and export — a direct port of the web
// app's parseIcs / expand / toReal so imports produce identical events.
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'model.dart';
import 'util.dart';

/// Wall-clock components (month is 1-based).
class Wall {
  final int y, mo, d, h, mi, s;
  const Wall(this.y, this.mo, this.d, [this.h = 0, this.mi = 0, this.s = 0]);
}

/// The wall time read as if it were UTC ("naive" ms).
int naive(Wall w) => DateTime.utc(w.y, w.mo, w.d, w.h, w.mi, w.s).millisecondsSinceEpoch;

/// The wall clock of a "naive" time (see [naive]): read as UTC, no zone applied.
Wall wallN(int t) {
  final d = DateTime.fromMillisecondsSinceEpoch(t, isUtc: true);
  return Wall(d.year, d.month, d.day, d.hour, d.minute, d.second);
}

/// The wall clock of [ms] in the device's time zone.
Wall wallL(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return Wall(d.year, d.month, d.day, d.hour, d.minute, d.second);
}

bool _tzLoaded = false;

int _localMs(Wall w) => DateTime(w.y, w.mo, w.d, w.h, w.mi, w.s).millisecondsSinceEpoch;

/// Converts a wall time in [zone] (IANA name, 'UTC', or null = device local) to epoch ms.
int toReal(Wall w, String? zone, bool allDay) {
  if (allDay) return DateTime(w.y, w.mo, w.d).millisecondsSinceEpoch;
  if (zone == null) return _localMs(w);
  if (zone == 'UTC') return naive(w);
  try {
    // The zone database is only read when an imported event names a zone,
    // not at every launch.
    if (!_tzLoaded) {
      tzdata.initializeTimeZones();
      _tzLoaded = true;
    }
    final loc = tz.getLocation(zone);
    return tz.TZDateTime(loc, w.y, w.mo, w.d, w.h, w.mi, w.s).millisecondsSinceEpoch;
  } on tz.LocationNotFoundException catch (_) {
    // Unknown zone (e.g. Windows names from Outlook): fall back to device time, like the web app.
    return _localMs(w);
  }
}

/// One iCalendar property line: `NAME;PARAM=x:value`.
class Prop {
  final String name, value;
  final Map<String, String> params;
  const Prop(this.name, this.params, this.value);
}

/// A DTSTART / DTEND / UNTIL value: a date (all-day) or a wall time, with its
/// zone (TZID, or null for floating or UTC times written with a Z).
class IcsDate {
  final bool allDay;
  final Wall w;
  final String? tz;
  const IcsDate(this.allDay, this.w, this.tz);
}

final _dateRe = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$', caseSensitive: false);

/// Reads a date property; [dtz] is the zone to use when it has none of its own
/// (UNTIL and EXDATE follow DTSTART's). Null when it isn't a date.
IcsDate? pDate(Prop? prop, [String? dtz]) {
  if (prop == null) return null;
  final m = _dateRe.firstMatch(prop.value.trim());
  if (m == null) return null;
  final allDay = m[4] == null || prop.params['VALUE'] == 'DATE';
  int g(int i) => int.parse(m[i] ?? '0');
  return IcsDate(
    allDay,
    Wall(g(1), g(2), g(3), g(4), g(5), g(6)),
    allDay ? null : (m[7] != null ? 'UTC' : (prop.params['TZID'] ?? dtz)),
  );
}

final _durRe = RegExp(r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$', caseSensitive: false);

/// An iCalendar DURATION ("PT1H30M", "P1D") in ms, or null.
int? pDur(String? v) {
  final m = _durRe.firstMatch((v ?? '').trim());
  if (m == null) return null;
  int g(int i) => int.parse(m[i] ?? '0');
  final ms = g(2) * 7 * kDay + g(3) * kDay + g(4) * kHour + g(5) * kMin + g(6) * 1000;
  return m[1] == '-' ? -ms : ms;
}

/// A span of time, [start] to [end] (epoch ms).
class Window {
  final int start, end;
  const Window(this.start, this.end);
}

/// Synced/imported events are kept from 30 days ago to a year ahead.
Window syncWin() {
  final now = nowMs();
  return Window(sod(now) - 30 * kDay, now + 365 * kDay);
}

const _wdn = {'SU': 0, 'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6};

/// JS getUTCDay(): 0 = Sunday.
int _utcDay(int t) => DateTime.fromMillisecondsSinceEpoch(t, isUtc: true).weekday % 7;

/// Date.UTC(y, m, d) with 0-based month; overflow rolls over like JS.
int _utc(int y, int m, int d) => DateTime.utc(y, m + 1, d).millisecondsSinceEpoch;

/// Days in month (0-based month).
int _dim(int y, int m) => DateTime.utc(y, m + 2, 0).day;

class _ByDay {
  final int n, wd;
  const _ByDay(this.n, this.wd);
}

final _byDayRe = RegExp(r'^([+-]?\d+)?(MO|TU|WE|TH|FR|SA|SU)$', caseSensitive: false);

/// An RRULE's parts that [expand] uses.
class _Rule {
  final String freq;
  final int iv, count;

  /// The last moment an occurrence may start (infinite when there's no UNTIL).
  final double until;
  final List<_ByDay> byDay;
  final List<int> byMD, byM;
  const _Rule(this.freq, this.iv, this.count, this.until, this.byDay, this.byMD, this.byM);

  /// [rs] read for an event starting at [ds]; null unless FREQ is one we repeat.
  static _Rule? parse(String rs, IcsDate ds) {
    final r = <String, String>{};
    for (final x in rs.split(';')) {
      final kv = x.split('=');
      if (kv.length >= 2 && kv[0].trim().isNotEmpty && kv[1].trim().isNotEmpty) {
        r[kv[0].trim().toUpperCase()] = kv[1].trim();
      }
    }
    final freq = r['FREQ'];
    if (freq == null || !const ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'].contains(freq)) return null;
    var until = double.infinity;
    if (r['UNTIL'] != null) {
      final u = pDate(Prop('UNTIL', const {}, r['UNTIL']!), ds.tz);
      if (u != null) until = (u.allDay ? addDays(toReal(u.w, null, true), 1) - 1 : toReal(u.w, u.tz, false)).toDouble();
    }
    List<int> ints(String key, bool Function(int n) keep) =>
        (r[key] ?? '').split(',').map((s) => int.tryParse(s.trim()) ?? 0).where(keep).toList();
    return _Rule(
      freq,
      (int.tryParse(r['INTERVAL'] ?? '') ?? 1).clamp(1, 1 << 30),
      int.tryParse(r['COUNT'] ?? '') ?? 0,
      until,
      (r['BYDAY'] ?? '')
          .split(',')
          .map((s) => _byDayRe.firstMatch(s.trim()))
          .whereType<RegExpMatch>()
          .map((m) => _ByDay(int.parse(m[1] ?? '0'), _wdn[m[2]!.toUpperCase()]!))
          .toList(),
      ints('BYMONTHDAY', (n) => n != 0 && n.abs() <= 31),
      ints('BYMONTH', (n) => n >= 1 && n <= 12),
    );
  }
}

/// Expands an RRULE into occurrence start times (epoch ms) overlapping [win].
List<int> expand(String rs, IcsDate ds, int durMs, Window win) {
  final rule = _Rule.parse(rs, ds);
  if (rule == null) return [toReal(ds.w, ds.tz, ds.allDay)];
  final x = _Expander(rule, ds, durMs, win);
  switch (rule.freq) {
    case 'DAILY':
      x.daily();
    case 'WEEKLY':
      x.weekly();
    case 'MONTHLY':
      x.monthly();
    default:
      x.yearly();
  }
  return x.out;
}

/// One run of [expand]: walks the rule's candidate times in order and keeps
/// the ones that overlap the window, until COUNT, UNTIL or the window ends.
class _Expander {
  _Expander(this.r, this.ds, this.durMs, Window win)
    : s0 = naive(ds.w),
      lo = win.start - 2 * kDay,
      hi = win.end + 2 * kDay {
    sd = DateTime.fromMillisecondsSinceEpoch(s0, isUtc: true);
    day0 = DateTime.utc(sd.year, sd.month, sd.day).millisecondsSinceEpoch;
    tod = s0 - day0;
    // Without COUNT, occurrences that end before the window change nothing, so
    // start near the window instead of at DTSTART (a daily event from a year
    // ago used to walk 365 days on every redraw). The margin keeps it exact:
    // anything skipped ends well before [lo].
    early = lo - durMs - 7 * kDay;
    ff = r.count == 0 && early > s0;
  }

  final _Rule r;
  final IcsDate ds;
  final int durMs, s0, lo, hi;
  late final DateTime sd;
  late final int day0, tod, early;
  late final bool ff;
  final out = <int>[];
  var _n = 0;

  /// Keeps [t] if it overlaps the window; false once the rule is used up.
  bool emit(int t) {
    if (t < s0) return true;
    _n++;
    if ((r.count > 0 && _n > r.count) || t > hi || t > r.until + 2 * kDay) return false;
    if (t + durMs < lo) return true;
    final real = toReal(wallN(t), ds.tz, ds.allDay);
    if (real > r.until) return false;
    out.add(real);
    return true;
  }

  /// The days of month [m] (0-based) of year [y] the rule picks.
  List<int> mDays(int y, int m) {
    final len = _dim(y, m);
    final set = <int>{};
    if (r.byMD.isNotEmpty) {
      for (final d in r.byMD) {
        final x = d > 0 ? d : len + d + 1;
        if (x >= 1 && x <= len) set.add(x);
      }
    } else if (r.byDay.isNotEmpty) {
      final f = _utcDay(_utc(y, m, 1)), l = _utcDay(_utc(y, m, len));
      for (final b in r.byDay) {
        final h = 1 + ((b.wd - f + 7) % 7);
        if (b.n == 0) {
          for (var d = h; d <= len; d += 7) {
            set.add(d);
          }
        } else if (b.n > 0) {
          final d = h + (b.n - 1) * 7;
          if (d <= len) set.add(d);
        } else {
          final d = len - ((l - b.wd + 7) % 7) + (b.n + 1) * 7;
          if (d >= 1) set.add(d);
        }
      }
    } else if (sd.day <= len) {
      set.add(sd.day);
    }
    return set.toList()..sort();
  }

  void daily() {
    final iv = r.iv;
    final k0 = ff ? ((early - day0 - tod) ~/ (iv * kDay)).clamp(0, 100000) : 0;
    for (var k = k0; k < 100000; k++) {
      final t = day0 + k * iv * kDay + tod;
      final d = DateTime.fromMillisecondsSinceEpoch(t, isUtc: true);
      if (r.byM.isNotEmpty && !r.byM.contains(d.month)) continue;
      if (r.byDay.isNotEmpty && !r.byDay.any((b) => b.wd == d.weekday % 7)) continue;
      if (!emit(t)) break;
    }
  }

  void weekly() {
    final iv = r.iv, sdWd = sd.weekday % 7;
    final offs = (r.byDay.isNotEmpty ? r.byDay.map((b) => b.wd) : [sdWd]).map((w) => (w + 6) % 7).toList()..sort();
    final ws = day0 - ((sdWd + 6) % 7) * kDay;
    final w0 = ff ? ((early - ws - tod) ~/ (iv * 7 * kDay) - 1).clamp(0, 20000) : 0;
    for (var w = w0; w < 20000; w++) {
      for (final o in offs) {
        if (!emit(ws + w * iv * 7 * kDay + o * kDay + tod)) return;
      }
    }
  }

  void monthly() {
    final iv = r.iv, y0 = sd.year, m0 = sd.month - 1;
    final ed = DateTime.fromMillisecondsSinceEpoch(early, isUtc: true);
    final k0 = ff ? (((ed.year - y0) * 12 + ed.month - 1 - m0 - 1) ~/ iv).clamp(0, 6000) : 0;
    for (var k = k0; k < 6000; k++) {
      final a = m0 + k * iv, y = y0 + a ~/ 12, m = a % 12;
      if (r.byM.isNotEmpty && !r.byM.contains(m + 1)) continue;
      for (final d in mDays(y, m)) {
        if (!emit(_utc(y, m, d) + tod)) return;
      }
    }
  }

  void yearly() {
    final ms = (r.byM.isNotEmpty ? r.byM.map((x) => x - 1).toList() : [sd.month - 1])..sort();
    for (var k = 0; k < 400; k++) {
      final y = sd.year + k * r.iv;
      for (final m in ms) {
        final days = (r.byMD.isNotEmpty || r.byDay.isNotEmpty)
            ? mDays(y, m)
            : (sd.day <= _dim(y, m) ? [sd.day] : <int>[]);
        for (final d in days) {
          if (!emit(_utc(y, m, d) + tod)) return;
        }
      }
    }
  }
}

/// One event (or occurrence) read from an .ics file or Google Calendar.
class IcsItem {
  final String key, title, loc, notes, link;
  final int start, end;
  final bool allDay;

  /// Set for Google Calendar items.
  final String? gid, calId;
  const IcsItem({
    required this.key,
    required this.title,
    required this.loc,
    required this.notes,
    required this.link,
    required this.start,
    required this.end,
    required this.allDay,
    this.gid,
    this.calId,
  });

  /// The same item under another key (a feed or file prefix keeps keys apart).
  IcsItem withKey(String k) => IcsItem(
    key: k,
    title: title,
    loc: loc,
    notes: notes,
    link: link,
    start: start,
    end: end,
    allDay: allDay,
    gid: gid,
    calId: calId,
  );

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'loc': loc,
    'notes': notes,
    'link': link,
    'start': start,
    'end': end,
    'allDay': allDay,
  };
}

class _VEvent {
  final List<Prop> props;
  final String uid;
  _VEvent(this.props) : uid = (props.where((p) => p.name == 'UID').firstOrNull?.value ?? '').trim();
  Prop? get(String n) => props.where((p) => p.name == n).firstOrNull;
  Iterable<Prop> all(String n) => props.where((p) => p.name == n);
  String? val(String n) => get(n)?.value;
}

final _veventRe = RegExp(r'BEGIN:VEVENT\n([\s\S]*?)\nEND:VEVENT');
final _valarmRe = RegExp(r'BEGIN:VALARM[\s\S]*?END:VALARM\n?');

String _unesc(String? v) => (v ?? '')
    .replaceAll(RegExp(r'\\n', caseSensitive: false), '\n')
    .replaceAllMapped(RegExp(r'\\([,;\\])'), (m) => m[1]!)
    .trim();

/// The events in an .ics file that overlap the sync window, repeats expanded.
List<IcsItem> parseIcs(String text) {
  final src = text.replaceAll(RegExp(r'\r\n?'), '\n').replaceAll(RegExp(r'\n[ \t]'), '');
  final win = syncWin();
  final out = <IcsItem>[];
  final evs = _veventRe.allMatches(src).map((m) => _VEvent(_props(m[1]!))).toList();

  // Moved/edited single occurrences (RECURRENCE-ID) replace the generated ones.
  final over = <String, Set<int>>{};
  for (final p in evs) {
    final r = pDate(p.get('RECURRENCE-ID'));
    if (r != null && p.uid.isNotEmpty) over.putIfAbsent(p.uid, () => {}).add(mkey(toReal(r.w, r.tz, r.allDay)));
  }

  for (final p in evs) {
    for (final it in _itemsOf(p, over, win)) {
      if (it.end >= win.start && it.start <= win.end) out.add(it);
    }
  }
  return out;
}

/// The properties of one VEVENT's text (its alarms left out).
List<Prop> _props(String body) {
  final props = <Prop>[];
  for (final line in body.replaceAll(_valarmRe, '').split('\n')) {
    var i = 0;
    var q = false;
    for (; i < line.length; i++) {
      if (line[i] == '"') {
        q = !q;
      } else if (line[i] == ':' && !q) {
        break;
      }
    }
    if (i >= line.length) continue;
    final parts = line.substring(0, i).split(';');
    final params = <String, String>{};
    for (final p in parts.skip(1)) {
      final k = p.indexOf('=');
      if (k > 0) params[p.substring(0, k).toUpperCase()] = p.substring(k + 1).replaceAll(RegExp(r'^"|"$'), '');
    }
    props.add(Prop(parts[0].toUpperCase(), params, line.substring(i + 1)));
  }
  return props;
}

/// One VEVENT as items: itself, a moved occurrence, or each occurrence of
/// its repeat (less EXDATEs and the occurrences in [over]).
Iterable<IcsItem> _itemsOf(_VEvent p, Map<String, Set<int>> over, Window win) sync* {
  final dp = p.get('DTSTART');
  final ds = pDate(dp);
  if (ds == null || (p.val('STATUS') ?? '').trim().toUpperCase() == 'CANCELLED') return;
  final t = _unesc(p.val('SUMMARY'));
  final title = t.isEmpty ? '(No title)' : t;
  final loc = _unesc(p.val('LOCATION'));
  final notes = clip(_unesc(p.val('DESCRIPTION')), 2000);
  final link = (p.val('URL') ?? '').trim();
  final id = p.uid.isNotEmpty ? p.uid : '$title|${dp!.value}';
  final st = toReal(ds.w, ds.tz, ds.allDay);
  final (span, dur) = _spanAndDur(p, ds, st);
  IcsItem make(int s, String key) => IcsItem(
    key: key,
    title: title,
    loc: loc,
    notes: notes,
    link: link,
    start: s,
    end: ds.allDay ? addDays(s, span) : s + dur,
    allDay: ds.allDay,
  );

  final ridProp = p.get('RECURRENCE-ID');
  final rule = p.val('RRULE');
  if (ridProp != null) {
    final rid = pDate(ridProp);
    yield make(st, '$id#${mkey(rid != null ? toReal(rid.w, rid.tz, rid.allDay) : st)}');
  } else if (rule != null) {
    final ex = <int>{};
    for (final x in p.all('EXDATE')) {
      for (final v in x.value.split(',')) {
        final d = pDate(Prop('EXDATE', x.params, v), ds.tz);
        if (d != null) ex.add(mkey(toReal(d.w, d.tz, d.allDay)));
      }
    }
    final ov = over[id] ?? const <int>{};
    for (final o in expand(rule, ds, dur, win)) {
      final k = mkey(o);
      if (!ex.contains(k) && !ov.contains(k)) yield make(o, '$id#$k');
    }
  } else {
    yield make(st, id);
  }
}

/// How many days an all-day event spans, and how long a timed one lasts (ms),
/// from DTEND or DURATION (an hour, or one day, when neither is there).
(int, int) _spanAndDur(_VEvent p, IcsDate ds, int st) {
  final de = pDate(p.get('DTEND'), ds.tz);
  final du = pDur(p.val('DURATION'));
  var span = 1, dur = kHour;
  if (ds.allDay) {
    span = de != null
        ? ((naive(de.w) - naive(ds.w)) / kDay).round().clamp(1, 1 << 30)
        : du != null
        ? (du / kDay).round().clamp(1, 1 << 30)
        : 1;
    dur = span * kDay;
  } else if (de != null) {
    dur = (toReal(de.w, de.tz, de.allDay) - st).clamp(0, 1 << 52);
  } else if (du != null) {
    dur = du.clamp(0, 1 << 52);
  }
  return (span, dur);
}

// ---------- local repeats ----------

/// RRULE for a local repeating event. [forExport] writes UNTIL as a UTC
/// timestamp for timed events (RFC 5545 requires it when DTSTART is UTC).
String ruleFor(Event ev, {bool forExport = false}) {
  var r = kRepeat[ev.repeat!.freq]!;
  final u = ev.repeat!.until;
  if (u.isNotEmpty) {
    r += ';UNTIL=${forExport && !ev.allDay ? _utcStamp(addDays(dms(u), 1) - 1000) : u.replaceAll('-', '')}';
  }
  return r;
}

String _utcStamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  return '${d.year.toString().padLeft(4, '0')}${pad(d.month)}${pad(d.day)}T${pad(d.hour)}${pad(d.minute)}${pad(d.second)}Z';
}

String _dateOnly(int ms) => dstr(ms).replaceAll('-', '');

// ---------- export ----------

/// Every event as an .ics file (repeats as RRULEs), for other calendar apps.
String exportIcs(AppData s) {
  String e(String v) => v
      .replaceAll('\\', '\\\\')
      .replaceAll(RegExp(r'\r?\n'), '\\n')
      .replaceAllMapped(RegExp(r'([,;])'), (m) => '\\${m[1]}');
  String fold(String l) {
    final p = <String>[];
    while (l.length > 73) {
      p.add(l.substring(0, 73));
      l = ' ${l.substring(73)}';
    }
    p.add(l);
    return p.join('\r\n');
  }

  final out = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//SubwayBoard//EN'];
  final stamp = _utcStamp(nowMs());
  for (final ev in s.events) {
    out.addAll([
      'BEGIN:VEVENT',
      'UID:${(ev.key ?? ev.id).replaceAll(RegExp(r'[\r\n]'), '')}@subwayboard',
      'DTSTAMP:$stamp',
    ]);
    out.addAll(
      ev.allDay
          ? ['DTSTART;VALUE=DATE:${_dateOnly(ev.start)}', 'DTEND;VALUE=DATE:${_dateOnly(ev.end)}']
          : ['DTSTART:${_utcStamp(ev.start)}', 'DTEND:${_utcStamp(ev.end)}'],
    );
    if (ev.repeat != null) {
      out.add('RRULE:${ruleFor(ev, forExport: true)}');
      final ex = ev.exdates;
      if (ex != null && ex.isNotEmpty) {
        out.add(
          ev.allDay
              ? 'EXDATE;VALUE=DATE:${ex.map((k) => _dateOnly(k * kMin)).join(',')}'
              : 'EXDATE:${ex.map((k) => _utcStamp(k * kMin)).join(',')}',
        );
      }
    }
    out.add('SUMMARY:${e(ev.title)}');
    if (ev.loc.isNotEmpty) out.add('LOCATION:${e(ev.loc)}');
    if (ev.notes.isNotEmpty) out.add('DESCRIPTION:${e(ev.notes)}');
    out.addAll(['CATEGORIES:${e(s.lineOf(ev.cat).name)}', 'END:VEVENT']);
  }
  out.add('END:VCALENDAR');
  return '${out.map(fold).join('\r\n')}\r\n';
}
