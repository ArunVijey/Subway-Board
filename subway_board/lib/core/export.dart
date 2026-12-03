// Export: tasks, calendar events and transactions in a date range, as JSON
// meant for reading (a spreadsheet, a script), not for restoring. Dates are
// local ISO 8601, amounts are in the currency (1240.5, not paise), and lines,
// categories and accounts are named, not just ids. Backups stay the way to
// move everything to another phone.
import 'dart:convert';

import 'model.dart';
import 'money.dart';
import 'tasks.dart';
import 'util.dart';

enum ExportKind { tasks, events, transactions }

/// A range of whole days, both ends included (YYYY-MM-DD); null ends are open
/// (all time).
typedef ExportRange = ({String? from, String? to});

const kAllTime = (from: null, to: null);

/// The start of [r] (ms), or null.
int? _fromMs(ExportRange r) => r.from == null ? null : dms(r.from!);

/// The end of [r] (ms, exclusive: midnight after the last day), or null.
int? _toMs(ExportRange r) => r.to == null ? null : addDays(dms(r.to!), 1);

bool _inMs(int ms, ExportRange r) {
  final a = _fromMs(r), b = _toMs(r);
  return (a == null || ms >= a) && (b == null || ms < b);
}

bool _inDay(String day, ExportRange r) =>
    (r.from == null || day.compareTo(r.from!) >= 0) && (r.to == null || day.compareTo(r.to!) <= 0);

/// Tasks by due day; one with no date by the day it was added.
List<Task> exportTasks(AppData s, ExportRange r) => [
  for (final t in s.tasks)
    if (t.due.isNotEmpty ? _inDay(t.due, r) : _inMs(t.created, r)) t,
]..sort((a, b) => (a.due.isEmpty ? dstr(a.created) : a.due).compareTo(b.due.isEmpty ? dstr(b.created) : b.due));

/// Events that touch the range. A repeating one is stored once: it's in when
/// it started before the range ends and its repeat runs into the range. The
/// sample day's made-up events are left out.
List<Event> exportEvents(AppData s, ExportRange r) {
  final a = _fromMs(r), b = _toMs(r);
  bool touches(Event e) {
    if (b != null && e.start >= b) return false;
    if (a == null) return true;
    final rep = e.repeat;
    if (rep != null && rep.freq.isNotEmpty) return rep.until.isEmpty || rep.until.compareTo(r.from!) >= 0;
    return e.end > a || (e.end == e.start && e.start >= a);
  }

  return [
    for (final e in s.events)
      if (!e.sample && touches(e)) e,
  ]..sort((x, y) => x.start.compareTo(y.start));
}

List<Txn> exportTxns(Money m, ExportRange r) => [
  for (final t in m.txns)
    if (_inMs(t.at, r)) t,
]..sort((a, b) => a.at.compareTo(b.at));

/// How many of each kind [r] holds (for the export page).
Map<ExportKind, int> exportCounts(AppData s, ExportRange r) => {
  ExportKind.tasks: exportTasks(s, r).length,
  ExportKind.events: exportEvents(s, r).length,
  ExportKind.transactions: exportTxns(s.money, r).length,
};

String _iso(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}';
}

String _hm(int min) => '${(min ~/ 60).toString().padLeft(2, '0')}:${(min % 60).toString().padLeft(2, '0')}';

/// Minor units to the currency: 124050 → 1240.5.
num _money(int minor) => minor % 100 == 0 ? minor ~/ 100 : minor / 100;

Map<String, Object?> _task(AppData s, Task t) => {
  'id': t.id,
  'title': t.title,
  'due': t.due.isEmpty ? null : t.due,
  'time': t.time == null ? null : _hm(t.time!),
  'done': t.done,
  if (t.done && t.doneAt > 0) 'doneAt': _iso(t.doneAt),
  'line': s.lineOf(t.cat).name,
  if (t.prio > 0) 'priority': t.prio,
  if (t.star) 'starred': true,
  if (t.repeat.isNotEmpty) 'repeat': t.repeat,
  if (t.amount != 0) 'billAmount': _money(t.amount),
  if (t.notes.isNotEmpty) 'notes': t.notes,
  if (t.subs.isNotEmpty)
    'steps': [
      for (final x in t.subs) {'title': x.title, 'done': x.done},
    ],
  'added': _iso(t.created),
};

Map<String, Object?> _event(AppData s, Event e) => {
  'id': e.id,
  'title': e.title,
  'start': e.allDay ? dstr(e.start) : _iso(e.start),
  // An all-day event's end is the midnight after its last day.
  'end': e.allDay ? dstr(addDays(e.end, -1)) : _iso(e.end),
  'allDay': e.allDay,
  'line': s.lineOf(e.cat).name,
  if (e.loc.isNotEmpty) 'location': e.loc,
  if (e.notes.isNotEmpty) 'notes': e.notes,
  if (e.repeat case final r? when r.freq.isNotEmpty)
    'repeat': {'every': r.freq, if (r.until.isNotEmpty) 'until': r.until},
  'source': switch (e.source) {
    'ical' => 'iCal',
    'gapi' => 'Google Calendar',
    '' || 'local' => 'this phone',
    final x => x,
  },
};

Map<String, Object?> _txn(Money m, Txn t) {
  String acct(String id) => m.accounts.where((a) => a.id == id).firstOrNull?.name ?? id;
  return {
    'id': t.id,
    'date': _iso(t.at),
    'title': t.title,
    'type': t.type,
    'amount': _money(t.amount),
    if (t.type != 'transfer') 'category': m.catOf(t.cat).name,
    if (t.acct.isNotEmpty) 'account': acct(t.acct),
    if (t.to.isNotEmpty) 'toAccount': acct(t.to),
    if (t.note.isNotEmpty) 'note': t.note,
    if (t.tags.isNotEmpty) 'tags': t.tags,
    if (t.excluded) 'excludedFromBudget': true,
  };
}

/// The export file: what's in it, the range, then each kind picked.
String exportJson(
  AppData s, {
  required Set<ExportKind> kinds,
  required ExportRange range,
  required String version,
  required int now,
}) {
  final m = s.money;
  final out = <String, Object?>{
    'app': 'Subway Board',
    'version': version,
    'exported': _iso(now),
    'range': {'from': range.from, 'to': range.to},
    'currency': m.currency.trim(),
    if (kinds.contains(ExportKind.tasks)) 'tasks': [for (final t in exportTasks(s, range)) _task(s, t)],
    if (kinds.contains(ExportKind.events)) 'events': [for (final e in exportEvents(s, range)) _event(s, e)],
    if (kinds.contains(ExportKind.transactions)) 'transactions': [for (final t in exportTxns(m, range)) _txn(m, t)],
  };
  return const JsonEncoder.withIndent('  ').convert(out);
}

/// "subway-board-2026-11-01-to-2026-11-30.json", "subway-board-all-2026-12-03.json".
String exportFileName(ExportRange r, int now) => r.from == null && r.to == null
    ? 'subway-board-all-${dstr(now)}.json'
    : 'subway-board-${r.from ?? 'start'}-to-${r.to ?? dstr(now)}.json';
