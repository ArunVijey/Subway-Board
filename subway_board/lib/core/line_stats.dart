// Line stats: how much time each line had on the board over a period, read
// like transit ridership ("Work 62 h, 41%, ▲ 8 h on last week, 23 trips").
// Worked out from the events as they are; nothing is stored.
//
// Counting rules:
// - Only timed events count towards hours, each repeat occurrence on its own,
//   cut to the period: an event across the period's edge (or across midnight)
//   counts only its part inside.
// - Overlapping events each count in full, so lines can add up to more hours
//   than the clock had (two meetings at once are two trips' worth of time).
// - All-day events have no hours: they're counted on their own, per line.
// - Hidden and deleted events aren't in the data, and skipped repeat days
//   aren't occurrences, so neither counts.
// - The current period counts only up to now ("This week" is the week so far),
//   and its comparison is the previous period up to the same point.
// - Weeks start on the Calendar setting's week start day. Months are calendar
//   months (the 1st to the end), whatever day the money budget starts on.
import 'logic.dart';
import 'model.dart';
import 'util.dart';

/// The periods the stats can show.
enum StatsPeriod {
  week('This week', 'last week'),
  month('This month', 'last month'),
  lastMonth('Last month', 'the month before'),
  threeMonths('3 months', 'the 3 months before');

  final String label;

  /// What the change is measured against: "▲ 8 h on [before]".
  final String before;
  const StatsPeriod(this.label, this.before);
}

/// A stretch of time [from, to). [end] is where the period itself ends; [to]
/// is earlier when the period is still going (it stops at now).
class StatsRange {
  final int from, to, end;
  const StatsRange(this.from, this.to, this.end);

  /// Whether the period is still going (so it's counted so far).
  bool get partial => to < end;
}

/// The local midnight of the 1st of the month [n] months after [ms]'s month.
int _monthStart(int ms, [int n = 0]) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month + n).millisecondsSinceEpoch;
}

/// The period [p] around [now] (weeks start on ISO weekday [weekStart]),
/// stopped at [now] while it's still going.
StatsRange periodRange(StatsPeriod p, int now, int weekStart) {
  final (from, end) = switch (p) {
    StatsPeriod.week => (weekStartOf(now, weekStart), addDays(weekStartOf(now, weekStart), 7)),
    StatsPeriod.month => (_monthStart(now), _monthStart(now, 1)),
    StatsPeriod.lastMonth => (_monthStart(now, -1), _monthStart(now)),
    StatsPeriod.threeMonths => (_monthStart(now, -2), _monthStart(now, 1)),
  };
  return StatsRange(from, now < end ? now : end, end);
}

/// The period before [r] (the week, month or three months before), up to
/// the same point in it as [r] has reached, so a week so far is compared with
/// the same days of last week.
StatsRange previousRange(StatsPeriod p, StatsRange r) {
  final (from, end) = switch (p) {
    StatsPeriod.week => (addDays(r.from, -7), r.from),
    StatsPeriod.month || StatsPeriod.lastMonth => (_monthStart(r.from, -1), r.from),
    StatsPeriod.threeMonths => (_monthStart(r.from, -3), r.from),
  };
  if (!r.partial) return StatsRange(from, end, end);
  final cut = switch (p) {
    StatsPeriod.week => addDays(r.to, -7),
    _ => _sameMoment(r.to, p == StatsPeriod.threeMonths ? -3 : -1),
  };
  return StatsRange(from, cut.clamp(from, end), end);
}

/// [ms]'s date and time [n] months earlier or later; a day past the end of
/// that month (the 31st in a 30-day month) is the month's end instead.
int _sameMoment(int ms, int n) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final last = DateTime(d.year, d.month + n + 1, 0).day;
  if (d.day > last) return _monthStart(ms, n + 1);
  return DateTime(d.year, d.month + n, d.day, d.hour, d.minute, d.second, d.millisecond).millisecondsSinceEpoch;
}

/// One line's figures for a period.
class LineFigure {
  /// Time on the board (milliseconds), timed events only.
  int ms = 0;

  /// Timed events (trips) with any time in the period.
  int trips = 0;

  /// All-day events in the period (counted apart: they have no hours).
  int allDay = 0;

  bool get isEmpty => ms == 0 && trips == 0 && allDay == 0;
}

/// Every line's figures for one stretch of time, by line id.
class LineTotals {
  final StatsRange range;
  final Map<String, LineFigure> byLine;
  const LineTotals(this.range, this.byLine);

  LineFigure of(String line) => byLine[line] ?? LineFigure();

  /// All lines' time together (overlaps counted once per event).
  int get totalMs => byLine.values.fold(0, (a, f) => a + f.ms);

  bool get isEmpty => byLine.values.every((f) => f.isEmpty);
}

/// Whether [e] counts as a trip in [r]: it has time inside it, or it takes no
/// time and starts inside it.
bool _inRange(Event e, StatsRange r) =>
    e.end > e.start ? e.start < r.to && e.end > r.from : e.start >= r.from && e.start < r.to;

/// The events of [s] in [r] (timed and all-day, repeats expanded), oldest first.
List<Event> eventsIn(AppData s, StatsRange r, {String? line}) {
  if (r.to <= r.from) return [];
  final out = [
    for (final e in occurrences(s, r.from, r.to))
      if ((line == null || s.lineOf(e.cat).id == line) && _inRange(e, r)) e,
  ];
  return out..sort((a, b) => a.start.compareTo(b.start));
}

/// Each line's time, trips and all-day events in [r].
LineTotals lineTotals(AppData s, StatsRange r) {
  final by = <String, LineFigure>{};
  for (final e in eventsIn(s, r)) {
    final f = by.putIfAbsent(s.lineOf(e.cat).id, LineFigure.new);
    if (e.allDay) {
      f.allDay++;
      continue;
    }
    final a = e.start < r.from ? r.from : e.start, b = e.end > r.to ? r.to : e.end;
    if (b > a) f.ms += b - a;
    f.trips++;
  }
  return LineTotals(r, by);
}

/// One line's row in the stats: this period and the one before.
class LineStat {
  final Line line;
  final LineFigure now, before;
  final int totalMs;
  const LineStat(this.line, this.now, this.before, this.totalMs);

  /// Share of all lines' time, 0–100.
  int get share => totalMs <= 0 ? 0 : (now.ms * 100 / totalMs).round();

  /// Time this period minus the period before (milliseconds).
  int get change => now.ms - before.ms;
}

/// The stats page's figures for one period: this one and the one before.
class LineStatsReport {
  final StatsPeriod period;
  final LineTotals now, before;

  /// Lines with anything this period or last, most time first; ties keep the
  /// lines' own order.
  final List<LineStat> rows;
  const LineStatsReport(this.period, this.now, this.before, this.rows);

  bool get isEmpty => now.isEmpty;
}

/// The figures for period [p] at [now], weeks starting on [weekStart].
LineStatsReport lineStatsReport(AppData s, StatsPeriod p, int now, int weekStart) {
  final r = periodRange(p, now, weekStart);
  final cur = lineTotals(s, r), prev = lineTotals(s, previousRange(p, r));
  final total = cur.totalMs;
  final rows = [
    for (final l in s.lines)
      if (!cur.of(l.id).isEmpty || prev.of(l.id).ms > 0) LineStat(l, cur.of(l.id), prev.of(l.id), total),
  ];
  final order = {for (final (i, l) in s.lines.indexed) l.id: i};
  rows.sort((a, b) {
    final c = b.now.ms.compareTo(a.now.ms);
    return c != 0 ? c : order[a.line.id]!.compareTo(order[b.line.id]!);
  });
  return LineStatsReport(p, cur, prev, rows);
}

/// Time as ridership figures: "45 min", "6.5 h", "62 h".
String hoursLabel(int ms) {
  final min = (ms / kMin).round();
  if (min < 60) return '$min min';
  final h = min / 60;
  if (h < 10) {
    final t = (h * 10).round() / 10;
    return t == t.roundToDouble() ? '${t.round()} h' : '${t.toStringAsFixed(1)} h';
  }
  return '${h.round()} h';
}

/// Time as TalkBack says it: "45 minutes", "6.5 hours", "1 hour".
String hoursSpoken(int ms) {
  final t = hoursLabel(ms);
  if (t.endsWith(' min')) return t == '1 min' ? '1 minute' : t.replaceFirst(' min', ' minutes');
  return t == '1 h' ? '1 hour' : t.replaceFirst(' h', ' hours');
}

/// The change on the period before: "▲ 8 h", "▼ 30 min", or "same".
String changeLabel(int ms) {
  if ((ms / kMin).round() == 0) return 'same';
  return '${ms > 0 ? '▲' : '▼'} ${hoursLabel(ms.abs())}';
}

/// [changeLabel] in words: "up 8 hours on last week".
String changeSpoken(int ms, StatsPeriod p) {
  if ((ms / kMin).round() == 0) return 'same as ${p.before}';
  return '${ms > 0 ? 'up' : 'down'} ${hoursSpoken(ms.abs())} on ${p.before}';
}
