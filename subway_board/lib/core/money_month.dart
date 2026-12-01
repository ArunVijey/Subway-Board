// Months, budget cycles and the month's numbers (spent, left, per day, rollover).
part of 'money.dart';

/// Local midnight on the 1st of the month containing [ms].
int monthStart(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month).millisecondsSinceEpoch;
}

/// The first moment of the month after [ms]'s.
int monthEnd(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month + 1).millisecondsSinceEpoch;
}

/// The start of the month [n] months from [ms]'s.
int addMonths(int ms, int n) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month + n).millisecondsSinceEpoch;
}

/// 'YYYY-MM' of the month containing [ms].
String monthKey(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.year}-${pad(d.month)}';
}

/// How many days [ms]'s month has.
int daysInMonth(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateTime(d.year, d.month + 1, 0).day;
}

// ---------------------------------------------------------------------------
// Budget cycles
//
// Budgets and saved monthly limits are stored by calendar month
// (`monthIndex = year * 12 + month0`, keyed as `'YYYY-MM'`). When the budget
// month starts on day `d` (1..28), each cycle maps onto the calendar month M
// in which it ends:
//   - d = 1:  [1st of M, 1st of M+1)
//   - d > 1:  [d of M-1, d of M)   (e.g. d = 25 -> "Nov" cycle = 25 Oct – 24 Nov)

/// Canonical `month0` (local midnight on the 1st of month M) for the budget
/// cycle containing [ms] when each budget month starts on [startDay] (1..28).
int cycleMonth(int ms, {int startDay = 1}) {
  final day = startDay.clamp(1, 28);
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  if (day == 1 || d.day < day) return DateTime(d.year, d.month).millisecondsSinceEpoch;
  return DateTime(d.year, d.month + 1).millisecondsSinceEpoch;
}

/// Exclusive `[from, to)` epoch-ms bounds for the budget cycle stored under [month0].
(int, int) cycleRange(int month0, {int startDay = 1}) {
  final day = startDay.clamp(1, 28);
  final d = DateTime.fromMillisecondsSinceEpoch(month0);
  if (day == 1) {
    return (DateTime(d.year, d.month).millisecondsSinceEpoch, DateTime(d.year, d.month + 1).millisecondsSinceEpoch);
  }
  return (
    DateTime(d.year, d.month - 1, day).millisecondsSinceEpoch,
    DateTime(d.year, d.month, day).millisecondsSinceEpoch,
  );
}

/// Number of calendar days in the budget cycle stored under [month0].
int cycleDays(int month0, {int startDay = 1}) {
  final (from, to) = cycleRange(month0, startDay: startDay);
  return ((to - from) / kDay).round();
}

/// Date span label for the budget cycle stored under [month0], e.g. `"25 Oct – 24 Nov"`.
String cycleLabel(int month0, {int startDay = 1}) {
  final (from, to) = cycleRange(month0, startDay: startDay);
  final a = DateTime.fromMillisecondsSinceEpoch(from);
  final bMs = addDays(to, -1);
  final b = DateTime.fromMillisecondsSinceEpoch(bMs);
  return '${a.day} ${monthShort(from)} – ${b.day} ${monthShort(bMs)}';
}

// ---------------------------------------------------------------------------
// The month

/// How much a transaction adds to its category's spending (refunds take away).
/// Zero for income, moves, and anything excluded.
int spendOf(Txn t, Money m) {
  if (!t.isSpend || t.excluded) return 0;
  final c = m.catOf(t.cat);
  if (c.excluded) return 0;
  return t.type == 'refund' ? -t.amount : t.amount;
}

/// What [t] did to the day's money: income is plus, spending is minus, and a
/// refund gives back. Transfers and other moves between your own pots are
/// zero, and so is anything left out of budgets.
int netOf(Txn t, Money m) {
  if (t.excluded) return 0;
  if (t.income) return m.catOf(t.cat).excluded ? 0 : t.amount;
  return -spendOf(t, m);
}

/// A day's net and whether anything on it counts (so a day that comes out
/// even still says ₹0, while a day of only transfers says nothing).
({int net, bool any}) dayNet(Iterable<Txn> day, Money m) {
  var net = 0;
  var any = false;
  for (final t in day) {
    if (t.excluded || !(t.isSpend || t.income) || m.catOf(t.cat).excluded) continue;
    any = true;
    net += netOf(t, m);
  }
  return (net: net, any: any);
}

/// A budget month in numbers: spent, income, the budget, what's left and the pace.
class MonthStats {
  final int spent, income, budget, today, upcoming;

  /// Spent before today (current month), so today's allowance doesn't shrink as you spend.
  final int before;

  /// Per-category spending this month (refunds already taken off).
  final Map<String, int> byCat;

  /// Per-category limit this month, rollover included.
  final Map<String, int> limit;

  /// Days left including today (current month only; 0 otherwise).
  final int daysLeft;
  const MonthStats({
    required this.spent,
    required this.income,
    required this.budget,
    required this.today,
    required this.upcoming,
    required this.byCat,
    required this.limit,
    required this.daysLeft,
    this.before = 0,
  });

  int get left => budget - spent;

  /// What can go out each remaining day, after bills still to pay this month.
  int get perDay => daysLeft <= 0 ? 0 : math.max(0, (budget - spent - upcoming) ~/ daysLeft);

  /// Today's share, worked out from the morning's position.
  int get todayAllowance => daysLeft <= 0 ? 0 : math.max(0, (budget - before - upcoming) ~/ daysLeft);

  /// What's left of today's share.
  int get leftToday => todayAllowance - today;

  double get used => budget <= 0 ? 0 : spent / budget;
}

/// Spending per category in [from, to).
Map<String, int> spendByCat(Money m, int from, int to) {
  final out = <String, int>{};
  for (final t in m.txns) {
    if (t.at < from || t.at >= to) continue;
    final v = spendOf(t, m);
    if (v != 0) out[t.cat] = (out[t.cat] ?? 0) + v;
  }
  return out;
}

/// A category's limit in [month0] plus what rolled over from earlier cycles
/// (only for rollover categories; looks back at most a year). Carrying starts
/// at the later of the month rollover was turned on and the first month with
/// any money history, so months that never happened don't count as unspent.
int limitWithRollover(Money m, MCat c, int month0, {Map<int, Map<String, int>>? cache, int startDay = 1}) {
  final base = m.limitIn(c, month0);
  if (!c.rollover) return base;
  final first = _firstTxn(m);
  if (first == null) return base;
  var start = monthKey(cycleMonth(first, startDay: startDay));
  if (c.rollFrom.compareTo(start) > 0) start = c.rollFrom;
  var carry = 0;
  for (var i = 12; i >= 1; i--) {
    final mm = addMonths(month0, -i);
    if (monthKey(mm).compareTo(start) < 0) continue;
    final lim = m.limitIn(c, mm);
    if (lim <= 0 && carry == 0) continue;
    final (from, to) = cycleRange(mm, startDay: startDay);
    final byCat = cache == null ? spendByCat(m, from, to) : (cache[mm] ??= spendByCat(m, from, to));
    final spent = byCat[c.id] ?? 0;
    carry += lim - spent;
  }
  return math.max(0, base + carry);
}

int? _firstTxn(Money m) {
  int? first;
  for (final t in m.txns) {
    if (first == null || t.at < first) first = t.at;
  }
  return first;
}

/// The numbers for the budget month starting [month0] (a cycle that starts on
/// [startDay]); unpaid bills in [tasks] count as upcoming.
MonthStats monthStats(Money m, List<Task> tasks, int month0, int now, {int startDay = 1}) {
  final m0 = monthStart(month0);
  final (from, to) = cycleRange(m0, startDay: startDay);
  final t0 = sod(now), t1 = addDays(t0, 1);
  var spent = 0, income = 0, today = 0, before = 0;
  final byCat = <String, int>{};
  for (final t in m.txns) {
    if (t.at < from || t.at >= to) continue;
    if (t.income) {
      if (!t.excluded) income += t.amount;
      continue;
    }
    final v = spendOf(t, m);
    if (v == 0) continue;
    spent += v;
    byCat[t.cat] = (byCat[t.cat] ?? 0) + v;
    if (t.at >= t0 && t.at < t1) {
      today += v;
    } else if (t.at < t0) {
      before += v;
    }
  }
  final current = now >= from && now < to;
  // Unpaid bills due from today to the end of the cycle (overdue ones included).
  var upcoming = 0;
  if (current) {
    final end = dstr(to - 1);
    for (final k in tasks) {
      if (!k.done && k.isBill && k.due.isNotEmpty && k.due.compareTo(end) <= 0) upcoming += k.amount;
    }
  }
  final cache = <int, Map<String, int>>{};
  final limit = <String, int>{
    for (final c in m.spendCats)
      if (!c.excluded) c.id: limitWithRollover(m, c, m0, cache: cache, startDay: startDay),
  };
  final catSum = limit.values.fold(0, (a, b) => a + b);
  final daysLeft = current ? ((to - t0) / kDay).round() : 0;
  return MonthStats(
    spent: spent,
    income: income,
    budget: m.budget > 0 ? m.budget : catSum,
    today: today,
    before: before,
    upcoming: upcoming,
    byCat: byCat,
    limit: limit,
    daysLeft: daysLeft,
  );
}

final _reEsc = RegExp(r'[.*+?^${}()|[\]\\]');

/// Category whose keyword (or name) appears in [title] as a whole word; longest wins.
/// [income] picks from income categories instead of spending ones.
String? matchMCat(Money m, String title, {bool income = false}) {
  final text = ' ${title.toLowerCase()} ';
  String? best;
  var score = 0;
  for (final c in m.cats) {
    if (c.income != income || c.archived) continue;
    final words = [c.name, ...c.kw.split(',')].map((w) => w.trim().toLowerCase()).where((w) => w.isNotEmpty);
    for (final w in words) {
      if (w.length > score &&
          RegExp('(^|[^a-z0-9])${w.replaceAllMapped(_reEsc, (x) => '\\${x[0]}')}(\$|[^a-z0-9])').hasMatch(text)) {
        best = c.id;
        score = w.length;
      }
    }
  }
  return best;
}
