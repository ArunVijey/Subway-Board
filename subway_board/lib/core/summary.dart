// Daily summary: a morning "Today's timetable" (the day's departures, to-dos
// and bills) and an evening "End of line" (the day's spending, what's left of
// the budget and the to-dos still open). Worked out here from the data for one
// day, so the app only hands the text to the notification scheduler.
//
// Local notifications can't run code when they fire, so the text is worked
// out ahead, for each of the next [kSummaryDays] days, from the data as it is
// then, and worked out again on every save, on each new day and when the app
// opens. Nothing is sent for a day with nothing to say (see [morningSummary]
// and [eveningSummary]).
import 'logic.dart';
import 'model.dart';
import 'money.dart';
import 'tasks.dart';
import 'util.dart';

/// Saved keys (Settings.extra). Off and the default times save nothing.
const kSummaryMorningKey = 'summaryMorning',
    kSummaryMorningAtKey = 'summaryMorningAt',
    kSummaryEveningKey = 'summaryEvening',
    kSummaryEveningAtKey = 'summaryEveningAt';

/// Default times (minutes after midnight): 7:00 AM and 9:00 PM.
const kSummaryMorningDefault = 7 * 60, kSummaryEveningDefault = 21 * 60;

/// How many days ahead summaries are scheduled.
const kSummaryDays = 7;

/// Departures (and open to-dos) named in a body before "+N more".
const kSummaryListMax = 4;

/// One summary's text. The body is several lines (the expanded notification).
class SummaryText {
  final String title, body;
  const SummaryText(this.title, this.body);
}

/// How a summary may show things: [private] (App lock on) shows counts only,
/// no titles or amounts; [hideAmounts] ("Hide amounts" in Money) masks the
/// money; [startDay] is the budget cycle's first day of the month.
class SummaryStyle {
  final bool private, hideAmounts, use24h;
  final int startDay;
  const SummaryStyle({this.private = false, this.hideAmounts = false, this.use24h = false, this.startDay = 1});
}

/// What stands in for an amount while amounts are hidden (as in the app).
String maskedAmount(String currency) => '$currency ••••••';

String _n(int n, String one, [String? many]) => '$n ${n == 1 ? one : (many ?? '${one}s')}';

String _title(String t) => t.trim().isEmpty ? 'Untitled' : t.trim();

/// Open tasks due on [day] or before it (overdue), oldest first.
List<Task> _openBy(List<Task> tasks, String day) =>
    tasks.where((t) => !t.done && t.due.isNotEmpty && t.due.compareTo(day) <= 0).toList()..sort(compareTasks);

/// The morning summary for the day starting [day0] (a local midnight): the
/// day's departures (all-day first, then by time), to-dos due or overdue and
/// bills due. A task already on the board as a timed departure that day
/// counts as the departure only. Null when there are no departures, no
/// to-dos and no bills.
SummaryText? morningSummary(AppData s, int day0, SummaryStyle st) {
  final day = dstr(day0);
  final evs = occurrences(s, day0, addDays(day0, 1))
    ..sort((a, b) => a.allDay != b.allDay ? (a.allDay ? -1 : 1) : a.start.compareTo(b.start));
  final riding = {
    for (final e in evs)
      if (!e.allDay && e.task != null) e.task,
  };
  final open = _openBy(s.tasks, day).where((t) => !(t.due == day && riding.contains(t.id))).toList();
  final bills = open.where((t) => t.isBill && t.due == day).toList();
  final todos = open.where((t) => !bills.contains(t)).toList();
  final overdue = todos.where((t) => t.due.compareTo(day) < 0).length;
  if (evs.isEmpty && todos.isEmpty && bills.isEmpty) return null;

  final timed = evs.where((e) => !e.allDay && e.start >= day0).toList();
  final deps = evs.isEmpty ? null : _n(evs.length, 'departure');
  final todo = todos.isEmpty ? null : '${_n(todos.length, 'to-do')}${overdue > 0 ? ' ($overdue overdue)' : ''}';
  final bill = bills.isEmpty ? null : '${_n(bills.length, 'bill')} due';
  if (st.private) {
    final counts = [?deps, ?todo, ?bill].join(', ');
    return SummaryText('TODAY · $counts', counts);
  }
  String cash(int minor) => st.hideAmounts ? maskedAmount(s.money.currency) : fmtMoney(minor, s.money.currency);
  final first = timed.isEmpty
      ? null
      : 'first ${_title(timed.first.title).toUpperCase()} ${fmtT(timed.first.start, use24h: st.use24h)}';
  final head = deps != null ? [deps, ?first].join(' · ') : (todo ?? bill!);
  final lines = [
    for (final e in evs.take(kSummaryListMax))
      '${e.allDay ? 'All day' : (e.start < day0 ? 'Ongoing' : fmtT(e.start, use24h: st.use24h))} · ${_title(e.title)}',
    if (evs.length > kSummaryListMax) '+${_n(evs.length - kSummaryListMax, 'more departure')}',
    if (todo != null) 'To do: $todo',
    if (bills.isNotEmpty) 'Bills due: ${bills.map((b) => '${_title(b.title)} ${cash(b.amount)}').join(' · ')}',
  ];
  return SummaryText('TODAY · $head', lines.join('\n'));
}

/// The evening summary for the day starting [day0], as at [at] (the moment
/// it's shown, which the budget's days left count from): what was spent that
/// day, what's left of the budget this cycle and per day (the Money tab's own
/// figures, [MonthStats.left] and [MonthStats.perDay]), and the to-dos still
/// open. Null when nothing was logged that day and no to-dos are left: the
/// budget alone isn't news (and the evening log reminder, if on, still asks).
SummaryText? eveningSummary(AppData s, int day0, int at, SummaryStyle st) {
  final m = s.money;
  final day1 = addDays(day0, 1);
  final txns = m.txns.where((t) => t.at >= day0 && t.at < day1 && spendOf(t, m) != 0).toList();
  final spent = txns.fold(0, (a, t) => a + spendOf(t, m));
  final undone = _openBy(s.tasks, dstr(day0));
  if (txns.isEmpty && undone.isEmpty) return null;

  final logged = txns.isEmpty ? 'nothing logged' : '${_n(txns.length, 'spend')} logged';
  final left = undone.isEmpty ? null : '${_n(undone.length, 'to-do')} left';
  if (st.private) return SummaryText('END OF LINE · ${[logged, ?left].join(', ')}', [logged, ?left].join(', '));

  String cash(int minor) => fmtMoney(minor, m.currency);
  final stats = monthStats(m, s.tasks, cycleMonth(at, startDay: st.startDay), at, startDay: st.startDay);
  final period = st.startDay == 1 ? 'this month' : 'this cycle';
  final hide = st.hideAmounts;
  final head = txns.isEmpty ? 'nothing spent' : (hide ? logged : 'spent ${cash(spent)}');
  final lines = [
    if (txns.isEmpty)
      'Nothing logged today'
    else if (hide)
      'Spent ${maskedAmount(m.currency)} today · ${_n(txns.length, 'entry', 'entries')}'
    else
      'Spent ${cash(spent)} today · ${_n(txns.length, 'entry', 'entries')}',
    if (stats.budget > 0 && !hide)
      stats.left < 0
          ? '${cash(-stats.left)} over budget $period'
          : '${cash(stats.left)} left $period · ${cash(stats.perDay)} a day',
    if (undone.isNotEmpty)
      'Still open: ${[for (final t in undone.take(kSummaryListMax)) _title(t.title), if (undone.length > kSummaryListMax) '+${undone.length - kSummaryListMax} more'].join(', ')}',
  ];
  return SummaryText('END OF LINE · ${[head, ?left].join(' · ')}', lines.join('\n'));
}

/// One summary to schedule ([evening] false = the morning one).
class DailySummary {
  final int at;
  final bool evening;
  final SummaryText text;
  const DailySummary(this.at, this.evening, this.text);
}

/// The summaries for today and the next [kSummaryDays] - 1 days that are
/// still ahead of [now]: the morning one at [morningAt] and the evening one
/// at [eveningAt] (minutes after midnight; null = that one is off). Days with
/// nothing to say get none.
List<DailySummary> dailySummaries(
  AppData s, {
  required int now,
  required int? morningAt,
  required int? eveningAt,
  required SummaryStyle style,
}) {
  final out = <DailySummary>[];
  for (var i = 0; i < kSummaryDays; i++) {
    final day0 = addDays(sod(now), i);
    if (morningAt != null) {
      final at = _at(day0, morningAt);
      if (at > now) {
        if (morningSummary(s, day0, style) case final t?) out.add(DailySummary(at, false, t));
      }
    }
    if (eveningAt != null) {
      final at = _at(day0, eveningAt);
      if (at > now) {
        if (eveningSummary(s, day0, at, style) case final t?) out.add(DailySummary(at, true, t));
      }
    }
  }
  return out;
}

/// [minutes] after [day0]'s midnight, by the clock (right across a DST change).
int _at(int day0, int minutes) {
  final d = DateTime.fromMillisecondsSinceEpoch(day0);
  return DateTime(d.year, d.month, d.day, minutes ~/ 60, minutes % 60).millisecondsSinceEpoch;
}
