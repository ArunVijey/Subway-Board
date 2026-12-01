// Data model. JSON layout matches the web app's `subway3` state so backups
// move between the web and native versions in both directions. Unknown keys
// are kept in `extra` and written back out untouched.
import 'package:characters/characters.dart';

import 'json.dart';
import 'money.dart';
import 'tasks.dart';
import 'util.dart';

const kPalette = ['#1d6cf2', '#ff8a00', '#ff5a1f', '#ffd400', '#22c55e', '#e85ad8', '#14b8a6', '#8b5cf6'];
const kLetters = 'ABCDEFGH';

const kRepeat = {
  'daily': 'FREQ=DAILY',
  'weekdays': 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
  'weekly': 'FREQ=WEEKLY',
  'monthly': 'FREQ=MONTHLY',
  'yearly': 'FREQ=YEARLY',
};
const kRepeatLabels = {
  '': 'Never',
  'daily': 'Every day',
  'weekdays': 'Every weekday',
  'weekly': 'Every week',
  'monthly': 'Every month',
  'yearly': 'Every year',
};

/// Reminder minutes → label. -1 = no alerts.
const kRemind = <int, String>{
  -1: 'No alerts',
  0: 'At departure',
  5: '5 min before',
  10: '10 min before',
  15: '15 min before',
  30: '30 min before',
  60: '1 hr before',
};

/// A line: a category of events and tasks, with its letter badge and colour.
class Line {
  /// Fixed internal id (A–H) that events point to.
  String id;
  String name, color, kw;

  /// What the badge shows (1–2 characters); defaults to the id. Native-only.
  String label;

  Line({required this.id, required this.name, required this.color, required this.kw, String? label})
    : label = (label == null || label.trim().isEmpty) ? id : cleanLabel(label);

  Line copy() => Line(id: id, name: name, color: color, kw: kw, label: label);
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'color': color, 'kw': kw, if (label != id) 'label': label};
}

/// Badge text: trimmed, uppercase, at most 2 characters (emoji count as one).
String cleanLabel(String s) => s.trim().toUpperCase().characters.take(2).toString();

/// The lines a new install starts with (Work, Focus, Deadlines, Personal, Health, Social).
List<Line> defaultLines() => [
  Line(id: 'A', name: 'Work', color: kPalette[0], kw: 'meeting, sync, standup, review, call, 1:1, interview, client'),
  Line(id: 'B', name: 'Focus', color: kPalette[1], kw: 'focus, deep work, writing, coding, study, research'),
  Line(id: 'C', name: 'Deadlines', color: kPalette[2], kw: 'deadline, due, urgent, submit, launch, asap'),
  Line(id: 'D', name: 'Personal', color: kPalette[3], kw: 'errand, family, personal, home, bank'),
  Line(id: 'E', name: 'Health', color: kPalette[4], kw: 'gym, workout, run, doctor, dentist, yoga'),
  Line(id: 'F', name: 'Social', color: kPalette[5], kw: 'coffee, lunch, dinner, drinks, party, birthday'),
];

/// How an event repeats: daily, weekly, monthly or yearly, until a day (or for ever).
class Repeat {
  String freq, until; // until: '' or YYYY-MM-DD
  Repeat(this.freq, [this.until = '']);
  Map<String, Object?> toJson() => {'freq': freq, 'until': until};
}

/// An event (a departure on the board): local, from an iCal feed, a file, or Google.
/// A repeating one is stored once; `occurrences()` (core/logic.dart) expands it.
class Event {
  String id, title, loc, notes, link, cat, source;
  int start, end;
  bool allDay;
  String? key, feed;

  /// Google Calendar event id and calendar id (two-way sync).
  String? gid, calId;
  Repeat? repeat;
  List<int>? exdates;
  int? remind; // null = use the default

  /// Task this event was made with (quick add's "Also: calendar"). The two
  /// stay in step: same name, line, day and time; the task's tick shows here.
  String? task;
  bool catManual, dirty, dirtyNotes, sample;
  Map<String, Object?> extra;

  // Set only on expanded repeat occurrences (never saved).
  String? seriesId;
  int? occKey;

  Event({
    required this.id,
    this.title = 'Untitled',
    this.loc = '',
    this.notes = '',
    this.link = '',
    required this.cat,
    this.source = 'local',
    required this.start,
    required this.end,
    this.allDay = false,
    this.key,
    this.feed,
    this.gid,
    this.calId,
    this.repeat,
    this.exdates,
    this.remind,
    this.task,
    this.catManual = false,
    this.dirty = false,
    this.dirtyNotes = false,
    this.sample = false,
    Map<String, Object?>? extra,
    this.seriesId,
    this.occKey,
  }) : extra = extra ?? {};

  Event copy() => Event(
    id: id,
    title: title,
    loc: loc,
    notes: notes,
    link: link,
    cat: cat,
    source: source,
    start: start,
    end: end,
    allDay: allDay,
    key: key,
    feed: feed,
    gid: gid,
    calId: calId,
    repeat: repeat == null ? null : Repeat(repeat!.freq, repeat!.until),
    exdates: exdates == null ? null : List.of(exdates!),
    remind: remind,
    task: task,
    catManual: catManual,
    dirty: dirty,
    dirtyNotes: dirtyNotes,
    sample: sample,
    extra: Map.of(extra),
    seriesId: seriesId,
    occKey: occKey,
  );

  static const _known = {
    'id',
    'title',
    'loc',
    'notes',
    'link',
    'cat',
    'source',
    'start',
    'end',
    'allDay',
    'key',
    'feed',
    'gid',
    'calId',
    'repeat',
    'exdates',
    'remind',
    'task',
    'catManual',
    'dirty',
    'dirtyNotes',
    'sample',
    'seriesId',
    'occKey',
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'id': id,
    'title': title,
    'loc': loc,
    'notes': notes,
    if (link.isNotEmpty) 'link': link,
    'cat': cat,
    'source': source,
    'start': start,
    'end': end,
    'allDay': allDay,
    'key': ?key,
    'feed': ?feed,
    'gid': ?gid,
    'calId': ?calId,
    if (repeat != null) 'repeat': repeat!.toJson(),
    if (exdates != null) 'exdates': exdates,
    'remind': remind ?? '',
    'task': ?task,
    if (catManual) 'catManual': true,
    if (dirty) 'dirty': true,
    if (dirtyNotes) 'dirtyNotes': true,
    if (sample) 'sample': true,
  };
}

/// An iCal link to sync.
class Feed {
  String id, url;
  Feed(this.id, this.url);
  Map<String, Object?> toJson() => {'id': id, 'url': url};
}

/// One of the user's Google calendars, and whether it's synced.
class GCal {
  String id, name;
  bool primary, writable, enabled;
  GCal({required this.id, required this.name, this.primary = false, this.writable = false, this.enabled = false});
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'primary': primary,
    'writable': writable,
    'enabled': enabled,
  };
}

/// Everything set in Settings. Newer preferences live in [extra] (read through
/// the prefs objects in app/prefs.dart).
class Settings {
  /// 'none' | 'ical' (read-only links) | 'api' (Google Calendar two-way).
  String mode = 'none';
  List<Feed> feeds = [];

  /// Web OAuth client id, used as the server client id for Google sign-in.
  String clientId = '';
  List<GCal> calendars = [];
  String defaultCalId = 'primary';
  bool sound = true;
  bool notify = false;
  int remindDefault = 10;
  int lastSync = 0;
  String lastSyncMsg = '';
  String lastSyncError = '';

  /// 'system' | 'dark' | 'light'. Native-only.
  String theme = 'system';

  /// Light vibration on taps. Native-only.
  bool haptics = true;

  /// Board layout: 'day' (departure board) | 'week' (7-day agenda). Native-only.
  String view = 'day';

  /// The first-launch welcome has been answered. Native-only.
  bool welcomed = false;

  /// Automatic daily backup to a file the user picked (Android content URI).
  bool autoBackup = false;
  String backupUri = '', backupName = '';
  int lastBackup = 0, lastBackupTxns = 0;

  /// Money notifications: bills due (morning), the evening log nudge, budget alerts.
  bool billReminders = true, logReminder = true, budgetAlerts = true;

  /// Minutes after midnight for the bill heads-up and the evening nudge.
  int billTime = 9 * 60, logTime = 21 * 60;

  /// Money tab: net worth shown as dots (the eye by NET WORTH).
  bool hideNet = false;

  /// Today tab: the net-worth numbers and graph folded away (the arrow by NET
  /// WORTH there). Its own switch, separate from the Money tab's eye.
  bool foldTodayNet = false;
  Map<String, Object?> extra = {};

  Map<String, Object?> toJson() => {
    ...extra,
    'mode': mode,
    'feeds': feeds.map((f) => f.toJson()).toList(),
    'clientId': clientId,
    'calendars': calendars.map((c) => c.toJson()).toList(),
    'defaultCalId': defaultCalId,
    'sound': sound,
    'notify': notify,
    'remindDefault': remindDefault,
    'lastSync': lastSync,
    'lastSyncMsg': lastSyncMsg,
    'lastSyncError': lastSyncError,
    'theme': theme,
    'haptics': haptics,
    'view': view,
    'welcomed': welcomed,
    'autoBackup': autoBackup,
    'backupUri': backupUri,
    'backupName': backupName,
    'lastBackup': lastBackup,
    'lastBackupTxns': lastBackupTxns,
    'billReminders': billReminders,
    'logReminder': logReminder,
    'budgetAlerts': budgetAlerts,
    'billTime': billTime,
    'logTime': logTime,
    if (hideNet) 'hideNet': true,
    if (foldTodayNet) 'foldTodayNet': true,
  };
}

/// All the app's data: what's saved in subway3.json (see [toJson] and [normalize]).
class AppData {
  int v = 3;
  List<Line> lines = defaultLines();
  List<Event> events = [];
  Map<String, int> hidden = {};
  List<Object?> pendingDeletes = [];
  Map<String, Object?> seriesProps = {};
  Settings settings = Settings();

  /// To-dos (native-only; web backups without them load as an empty list).
  List<Task> tasks = [];

  /// Budget, categories and transactions (native-only).
  Money money = Money();

  Map<String, Object?> toJson() => {
    'v': v,
    'lines': lines.map((l) => l.toJson()).toList(),
    'events': events.map((e) => e.toJson()).toList(),
    'hidden': hidden,
    'pendingDeletes': pendingDeletes,
    'seriesProps': seriesProps,
    'settings': settings.toJson(),
    'tasks': tasks.map((t) => t.toJson()).toList(),
    'money': money.toJson(),
  };

  /// Line [id], or the first line when there's no such line any more.
  Line lineOf(String id) => lines.firstWhere((l) => l.id == id, orElse: () => lines.first);
}

// ---------- parsing / repair (port of normalize, normEvent, fromV2) ----------

/// A number, a string holding one, or a bool (1 / 0), as the web app read
/// them. Anything else is null, and noted as [field] when one is given.
num? _num(Object? v, [String? field]) {
  final n = switch (v) {
    final num v => v,
    final String v => num.tryParse(v.trim()),
    final bool v => v ? 1 : 0,
    _ => null,
  };
  if (n == null && v != null && v != '' && field != null) noteBad(field, 'not a number');
  return n;
}

bool _truthy(Object? v) => v != null && v != false && v != 0 && v != '';

/// [v] as text (other values are turned into text, and noted as [field]
/// when one is given), or [fallback] when there's none.
String _str(Object? v, String fallback, [String? field]) {
  if (v == null) return fallback;
  if (v is String) return v;
  if (field != null) noteBad(field, 'not text');
  return v.toString();
}

/// One saved event, repaired: its line must be one of [ids] (else [fallbackCat]),
/// an all-day event covers whole days. Null when it has no start time.
Event? normEvent(Object? raw, Set<String> ids, String fallbackCat) {
  if (raw is! Map) return null;
  final e = Map<String, Object?>.from(raw);
  final s = _num(e['start']);
  if (s == null || !s.isFinite) return null;
  var start = s.round();
  final en = _num(e['end']);
  var end = (en == null || !en.isFinite || en < s) ? start + kHour : en.round();
  final allDay = _truthy(e['allDay']);
  if (allDay) {
    final s0 = sod(start);
    final days = (((sod(end - 1) - s0) / kDay).round() + 1).clamp(1, 1 << 30);
    end = addDays(s0, days);
    start = s0;
  }
  Repeat? repeat;
  final r = e['repeat'];
  if (r is Map && kRepeat.containsKey(r['freq'])) repeat = Repeat(r['freq'] as String, _str(r['until'], ''));
  final rem = _num(e['remind']);
  final cat = e['cat'];
  final extra = Map<String, Object?>.from(e)..removeWhere((k, _) => Event._known.contains(k));
  return Event(
    id: e['id'] == null ? uid() : e['id'].toString(),
    title: _str(e['title'], 'Untitled'),
    loc: _str(e['loc'], ''),
    notes: _str(e['notes'], ''),
    link: _str(e['link'], ''),
    cat: cat is String && ids.contains(cat) ? cat : fallbackCat,
    source: _truthy(e['source']) ? e['source'].toString() : 'local',
    start: start,
    end: end,
    allDay: allDay,
    key: e['key']?.toString(),
    feed: e['feed']?.toString(),
    gid: e['gid']?.toString(),
    calId: e['calId']?.toString(),
    repeat: repeat,
    exdates: switch (e['exdates']) {
      final List<Object?> x => x.map(_num).whereType<num>().map((n) => n.round()).toList(),
      _ => null,
    },
    remind: e['remind'] == '' ? null : rem?.round(),
    task: switch (e['task']) {
      final String t when t.isNotEmpty => t,
      _ => null,
    },
    catManual: _truthy(e['catManual']),
    dirty: _truthy(e['dirty']),
    dirtyNotes: _truthy(e['dirtyNotes']),
    sample: _truthy(e['sample']),
    extra: extra,
  );
}

final _hex = RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false);

/// Saved data (any version, the web app's, a hand-edited backup) read back
/// into [AppData], repairing what it can. Run under [readReported] to learn
/// what was wrong; the result is the same either way.
AppData normalize(Map<String, Object?>? s) {
  final d = AppData();
  if (s == null) return d;
  final lines = within('lines', () => _readLines(s.list('lines')));
  if (lines.isNotEmpty) d.lines = lines;
  final ids = d.lines.map((l) => l.id).toSet();
  final first = d.lines.first.id;
  if (s['events'] is List) {
    d.events = within(
      'events',
      () => readAll(s.list('events'), (e) => normEvent(e, ids, first), dropped: 'events with no start time'),
    );
  }
  final h = s['hidden'];
  if (h is Map) d.hidden = h.map((k, v) => MapEntry(k.toString(), 1));
  if (s['pendingDeletes'] is List) d.pendingDeletes = List.of(s.list('pendingDeletes'));
  if (s.obj('seriesProps') case final sp?) d.seriesProps = Map<String, Object?>.from(sp);
  if (s['tasks'] is List) {
    d.tasks = within(
      'tasks',
      () => readAll(s.list('tasks'), (t) => taskFromJson(t, ids, first), dropped: 'tasks with no title'),
    );
  }
  if (s.containsKey('money')) d.money = within('money', () => moneyFromJson(s['money']));

  final os = s['settings'];
  if (os is Map) within('settings', () => _readSettings(os, d.settings));
  // Saved data (older installs, web backups) predates the welcome: don't show it again.
  d.settings.welcomed = os is Map ? os.flag('welcomed') ?? true : true;
  return d;
}

/// The lines with a valid letter id; the rest are dropped (and noted).
List<Line> _readLines(List<Object?> raw) {
  final out = <Line>[];
  var lost = 0;
  for (final (i, l) in raw.indexed) {
    if (l case {'id': final String id} when id.length == 1 && kLetters.contains(id)) {
      final name = _truthy(l['name']) ? l['name'].toString() : 'Line $id';
      out.add(
        Line(
          id: id,
          name: clip(name, 24),
          color: switch (l['color']) {
            final String c when _hex.hasMatch(c) => c,
            _ => kPalette[i % 8],
          },
          kw: _truthy(l['kw']) ? l['kw'].toString() : '',
          label: l.str('label'),
        ),
      );
    } else {
      lost++;
    }
  }
  if (lost > 0) noteBad('', 'dropped $lost lines without a letter A-Z as id');
  return out;
}

/// Settings keys read into their own fields; everything else is kept in
/// [Settings.extra] as it was.
const _settingsFields = {
  'mode',
  'feeds',
  'clientId',
  'calendars',
  'defaultCalId',
  'sound',
  'notify',
  'remindDefault',
  'lastSync',
  'lastSyncMsg',
  'lastSyncError',
  'theme',
  'haptics',
  'view',
  'welcomed',
  'autoBackup',
  'backupUri',
  'backupName',
  'lastBackup',
  'lastBackupTxns',
  'billReminders',
  'logReminder',
  'budgetAlerts',
  'billTime',
  'logTime',
  'hideNet',
  'foldTodayNet',
};

void _readSettings(Map<Object?, Object?> os, Settings st) {
  st.extra = Map<String, Object?>.from(os)..removeWhere((k, _) => _settingsFields.contains(k));
  st.mode = os.oneOf('mode', const ['ical', 'api'], 'none');
  st.clientId = _str(os['clientId'], '', 'clientId').trim();
  if (os['calendars'] is List) {
    st.calendars = [
      for (final c in os.maps('calendars'))
        if (c['id'] case final String id)
          GCal(
            id: id,
            name: _str(c['name'], id, 'calendars · name'),
            primary: c.flag('primary') == true,
            writable: c.flag('writable') == true,
            enabled: c.flag('enabled') == true,
          ),
    ];
  }
  if (os.str('defaultCalId') case final id? when id.isNotEmpty) st.defaultCalId = id;
  if (os['feeds'] is List) {
    st.feeds = [
      for (final f in os.maps('feeds'))
        if (f['url'] case final String url) Feed(_str(f['id'], 'f${uid()}', 'feeds · id'), url),
    ];
  }
  st.sound = os.flag('sound') ?? st.sound;
  st.notify = os.flag('notify') ?? st.notify;
  final rd = _num(os['remindDefault'], 'remindDefault');
  if (rd != null && kRemind.containsKey(rd.round())) st.remindDefault = rd.round();
  st.lastSync = _num(os['lastSync'], 'lastSync')?.round() ?? 0;
  st.lastSyncMsg = _str(os['lastSyncMsg'], '', 'lastSyncMsg');
  st.lastSyncError = _str(os['lastSyncError'], '', 'lastSyncError');
  st.theme = os.oneOf('theme', const ['system', 'dark', 'light'], st.theme);
  st.haptics = os.flag('haptics') ?? st.haptics;
  st.view = os.oneOf('view', const ['day', 'week', 'month'], st.view);
  st.autoBackup = os.flag('autoBackup') ?? st.autoBackup;
  st.backupUri = _str(os['backupUri'], '', 'backupUri');
  st.backupName = _str(os['backupName'], '', 'backupName');
  st.lastBackup = _num(os['lastBackup'], 'lastBackup')?.round() ?? 0;
  st.lastBackupTxns = _num(os['lastBackupTxns'], 'lastBackupTxns')?.round() ?? 0;
  st.billReminders = os.flag('billReminders') ?? st.billReminders;
  st.logReminder = os.flag('logReminder') ?? st.logReminder;
  st.budgetAlerts = os.flag('budgetAlerts') ?? st.budgetAlerts;
  final bt = _num(os['billTime'], 'billTime')?.round(), lt = _num(os['logTime'], 'logTime')?.round();
  if (bt != null && bt >= 0 && bt < 1440) st.billTime = bt;
  if (lt != null && lt >= 0 && lt < 1440) st.logTime = lt;
  st.hideNet = os.flag('hideNet') == true;
  st.foldTodayNet = os.flag('foldTodayNet') == true;
}

/// Older web backups (v2) stored lines as {A: 'name'} and keywords in settings.
Map<String, Object?> fromV2(Map<String, Object?> o) {
  final defs = defaultLines();
  final names = o.obj('lines') ?? const <Object?, Object?>{};
  final kw = o.obj('settings')?.obj('keywords') ?? const <Object?, Object?>{};
  return {
    ...o,
    'lines': [
      for (var i = 0; i < 5; i++)
        {
          'id': defs[i].id,
          'name': names[defs[i].id] ?? defs[i].name,
          'color': kPalette[i],
          'kw': kw[defs[i].id] ?? defs[i].kw,
        },
    ],
  };
}
