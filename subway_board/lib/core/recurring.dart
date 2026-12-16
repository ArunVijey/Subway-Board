// Recurring spend detection: spends that come round on a steady beat at the
// same amount (a subscription, rent paid by hand, a weekly class) and aren't a
// bill yet. The Money tab lists them under LOOKS RECURRING and offers to make
// each one a repeating bill, or to forget it ("Not a bill").
//
// Rules:
// - Only plain spends count: no income, refunds, transfers, balance updates,
//   goal saves or loan moves, and nothing a bill task logged (Txn.task set).
// - Spends are grouped by their normalised title ([normTitle]: case, emoji,
//   punctuation and stand-alone numbers ignored). Spends with no words in the
//   title are grouped by category instead.
// - From the latest spend of a group, the walk goes back one period at a time
//   to the date the schedule expects, and takes the spend found there within
//   the interval's slack, at an amount within [recurSameAmount] of the latest.
//   It stops at the first period with none: only an unbroken run counts. Over
//   the run's span the group may hold at most half as many spends again (so
//   daily coffee at one price isn't "weekly").
// - Monthly keeps to a day of the month (the run's median, a month's last day
//   counting as "the 31st", so 31st → 30th → 28th is one schedule), weekly to
//   the latest spend's weekday, yearly to its date.
// - A run that has gone quiet (its next date passed by more than the grace)
//   has stopped, and isn't suggested.
// - A run already covered by a bill task ([coveredByBill]) isn't suggested.
import 'dart:math' as math;

import 'money.dart';
import 'tasks.dart';
import 'util.dart';

/// Saved keys (Settings.extra). The defaults save nothing.
/// [kRecurOffKey]: true when suggestions are off. [kRecurNoKey]: dismissals.
const kRecurOffKey = 'recurOff', kRecurNoKey = 'recurNo';

/// At most this many dismissals are kept (newest first), each for at most
/// [kRecurNoDays] days, so the record stays small.
const kRecurNoMax = 40, kRecurNoDays = 730;

/// The beats looked for.
///
/// - [slack]: how far (days) each spend may be from its expected date.
///   Monthly ±3 (a payday or a weekend moves it a little), weekly ±1 (a week
///   has less room), yearly ±7 (a renewal is often paid a few days early or late).
/// - [min]: spends needed in the run. Monthly 3 (two repeats of the same gap:
///   one gap could be chance). Weekly 4 (the same shop at the same price three
///   weeks running happens by chance; a month of it doesn't). Yearly 3 (two
///   renewals; with two years' history a one-off gift on a birthday would look
///   yearly after a single repeat).
/// - [grace]: days past the next expected date before the run counts as
///   stopped (a late or not-yet-logged payment still counts).
enum RecurEvery {
  weekly(slack: 1, min: 4, grace: 3),
  monthly(slack: 3, min: 3, grace: 10),
  yearly(slack: 7, min: 3, grace: 30);

  const RecurEvery({required this.slack, required this.min, required this.grace});
  final int slack, min, grace;

  /// The task repeat a bill made from it gets.
  String get repeat => name;
}

/// The amount tolerance: [a] is "the same" as [ref] within 5% of [ref], and
/// never less than 1 unit of the currency (₹1), for rounding and small FX moves.
bool recurSameAmount(int a, int ref) => (a - ref).abs() <= math.max(ref.abs() * 5 ~/ 100, 100);

/// A spend that looks recurring.
class Recurring {
  /// The group: the normalised title, or '#category' for spends with no words.
  final String key;

  /// The title as last typed.
  final String title;
  final RecurEvery every;

  /// The latest amount (what the next one is likely to be).
  final int amount;

  /// Spends in the run.
  final int count;

  /// The latest spend's category and account ('' when none or archived).
  final String cat, acct;

  /// The latest spend's day, and the next expected one on or after today (YYYY-MM-DD).
  final String last, next;

  const Recurring({
    required this.key,
    required this.title,
    required this.every,
    required this.amount,
    required this.count,
    required this.cat,
    required this.acct,
    required this.last,
    required this.next,
  });
}

// ---------------------------------------------------------------------------
// Days, counted in whole calendar days (UTC dates, so no clock change moves them)

int _dayNo(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return _utc(d.year, d.month, d.day);
}

int _utc(int y, int m, int d) => DateTime.utc(y, m, d).millisecondsSinceEpoch ~/ kDay;
DateTime _date(int day) => DateTime.fromMillisecondsSinceEpoch(day * kDay, isUtc: true);
String _dstr(int day) {
  final d = _date(day);
  return '${d.year}-${pad(d.month)}-${pad(d.day)}';
}

int _monthLen(int y, int m) => DateTime.utc(y, m + 1, 0).day;

/// Day [anchor] of month index [mi] (year × 12 + month − 1), pulled back to a shorter month's end.
int _onDay(int mi, int anchor) {
  final y = mi ~/ 12, m = mi % 12 + 1;
  return _utc(y, m, math.min(anchor, _monthLen(y, m)));
}

class _Occ {
  final int day, amount;
  final Txn txn;
  _Occ(this.day, this.txn) : amount = txn.amount;
}

/// Where a schedule is pinned: monthly to a month index and day of the month,
/// weekly to a day, yearly to a year, month and day.
class _Pin {
  final RecurEvery every;
  final int base, anchor, month;
  const _Pin(this.every, this.base, {this.anchor = 0, this.month = 0});

  /// The expected day [k] periods before the pinned one (negative: after it).
  int at(int k) => switch (every) {
    RecurEvery.weekly => base - 7 * k,
    RecurEvery.monthly => _onDay(base - k, anchor),
    RecurEvery.yearly => _utc(base - k, month, math.min(anchor, _monthLen(base - k, month))),
  };
}

/// The day a monthly schedule keeps to for [day]: its own, or 31 when it's the month's last.
int _monthAnchor(int day) {
  final d = _date(day);
  return d.day == _monthLen(d.year, d.month) ? 31 : d.day;
}

/// A monthly pin through [day] keeping to [anchor]: the month whose expected
/// date is nearest.
_Pin _monthPin(int day, int anchor) {
  final d = _date(day);
  final mi = d.year * 12 + d.month - 1;
  var best = mi;
  for (final c in [mi - 1, mi + 1]) {
    if ((_onDay(c, anchor) - day).abs() < (_onDay(best, anchor) - day).abs()) best = c;
  }
  return _Pin(RecurEvery.monthly, best, anchor: anchor);
}

_Pin _pinFor(RecurEvery e, int day, {int? anchor}) {
  switch (e) {
    case RecurEvery.weekly:
      return _Pin(e, day);
    case RecurEvery.monthly:
      return _monthPin(day, anchor ?? _monthAnchor(day));
    case RecurEvery.yearly:
      final d = _date(day);
      return _Pin(e, d.year, anchor: d.day, month: d.month);
  }
}

/// The run back from [o][start] on [pin]: for each period, the spend nearest
/// its expected day within the slack, at the same amount. Stops at a gap.
List<_Occ> _walk(List<_Occ> o, int start, _Pin pin) {
  final first = o[start];
  final run = [first];
  var i = start - 1;
  for (var k = 1; i >= 0 && k < 1000; k++) {
    final want = pin.at(k);
    var hit = -1;
    // Skip what's too late for this period (an extra charge in between).
    while (i >= 0 && o[i].day > want + pin.every.slack) {
      i--;
    }
    for (var j = i; j >= 0 && o[j].day >= want - pin.every.slack; j--) {
      if (!recurSameAmount(o[j].amount, first.amount)) continue;
      if (hit < 0 || (o[j].day - want).abs() < (o[hit].day - want).abs()) hit = j;
    }
    if (hit < 0) break;
    run.add(o[hit]);
    i = hit - 1;
  }
  return run;
}

/// The lower median.
int _median(List<int> v) => (List.of(v)..sort())[(v.length - 1) ~/ 2];

/// The run of [every] ending at [o][start], with its pin, or null when too short.
(List<_Occ>, _Pin)? _runOf(List<_Occ> o, int start, RecurEvery every) {
  var pin = _pinFor(every, o[start].day);
  var run = _walk(o, start, pin);
  if (every == RecurEvery.monthly && run.length >= 2) {
    // Again on the day the run keeps to, not just the latest one's.
    final anchor = _median([for (final x in run) _monthAnchor(x.day)]);
    pin = _pinFor(every, o[start].day, anchor: anchor);
    run = _walk(o, start, pin);
  }
  if (run.length < every.min) return null;
  // Not a beat when the group is busier than it: daily coffee at one price
  // finds a "weekly" run too. Over the run's span the group may have at most
  // half as many spends again (an odd extra charge).
  final from = run.last.day, to = run.first.day;
  final busy = o.where((x) => x.day >= from && x.day <= to).length;
  return busy <= run.length * 3 ~/ 2 ? (run, pin) : null;
}

/// The first expected day on or after [today].
int _nextFrom(_Pin pin, int today) {
  var k = -1;
  while (pin.at(k) < today) {
    k--;
  }
  return pin.at(k);
}

/// The recurring pattern in one group's spends ([o], oldest first), or null.
/// The latest spend may be a one-off: the two before it are tried too.
Recurring? _detect(String key, List<_Occ> o, int today, Money m) {
  for (var s = o.length - 1; s >= 0 && s >= o.length - 3; s--) {
    for (final every in RecurEvery.values) {
      final found = _runOf(o, s, every);
      if (found == null) continue;
      final (run, pin) = found;
      if (pin.at(-1) + every.grace < today) continue; // it has stopped
      final t = run.first.txn;
      final acct = m.acctOf(t.acct);
      return Recurring(
        key: key,
        title: t.title.trim(),
        every: every,
        amount: t.amount,
        count: run.length,
        cat: t.cat,
        acct: acct == null || acct.archived ? '' : acct.id,
        last: _dstr(run.first.day),
        next: _dstr(_nextFrom(pin, today)),
      );
    }
  }
  return null;
}

/// The group a spend falls in (see [Recurring.key]).
String recurKey(Txn t) {
  final k = normTitle(t.title);
  return clip(k.isEmpty ? '#${t.cat}' : k, 60);
}

/// Spends that count toward detection.
bool _counts(Txn t) => t.type == 'spend' && t.task == null && t.goal.isEmpty && t.amount > 0;

/// Every recurring pattern in [m]'s spends not already a bill in [tasks], as
/// of [now]; soonest next date first. One pass to group, then each group's
/// own spends only: cheap on thousands of transactions.
List<Recurring> detectRecurring(Money m, List<Task> tasks, {required int now}) {
  final groups = <String, List<_Occ>>{};
  for (final t in m.txns) {
    if (_counts(t)) groups.putIfAbsent(recurKey(t), () => []).add(_Occ(_dayNo(t.at), t));
  }
  final today = _dayNo(now);
  final bills = [
    for (final t in tasks)
      if (t.isBill && (t.repeat.isNotEmpty || !t.done)) t,
  ];
  final out = <Recurring>[];
  for (final MapEntry(:key, value: o) in groups.entries) {
    if (o.length < 3) continue;
    o.sort((a, b) => a.day.compareTo(b.day));
    final r = _detect(key, o, today, m);
    if (r != null && !coveredByBill(r, bills)) out.add(r);
  }
  out.sort((a, b) {
    final c = a.next.compareTo(b.next);
    return c != 0 ? c : a.key.compareTo(b.key);
  });
  return out;
}

// ---------------------------------------------------------------------------
// Already a bill

/// Whether normalised titles [a] and [b] name the same thing: equal, or one
/// holds the other as whole words (3+ letters): "netflix" and "netflix premium".
bool _sameName(String a, String b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  final (short, long) = a.length <= b.length ? (a, b) : (b, a);
  return short.length >= 3 && ' $long '.contains(' $short ');
}

/// Whether task repeat [r] has the beat of [e].
bool _sameBeat(String r, RecurEvery e) {
  final p = repeatParts(r);
  if (p == null) return false;
  return switch (e) {
    RecurEvery.weekly => p.unit == 'w' && p.n == 1,
    RecurEvery.monthly => p.unit == 'm' && p.n == 1,
    RecurEvery.yearly => (p.unit == 'y' && p.n == 1) || (p.unit == 'm' && p.n == 12),
  };
}

/// Whether [r] is already a bill: an open (or repeating) bill task whose
/// title names the same thing, or one in the same money category at the same
/// amount ([recurSameAmount]) on the same beat.
bool coveredByBill(Recurring r, Iterable<Task> bills) {
  for (final t in bills) {
    if (!t.isBill) continue;
    if (!r.key.startsWith('#') && _sameName(normTitle(t.title), r.key)) return true;
    if (t.mcat.isNotEmpty && t.mcat == r.cat && recurSameAmount(t.amount, r.amount) && _sameBeat(t.repeat, r.every)) {
      return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// "Not a bill": dismissals

/// A dismissed pattern: its beat and amount when dismissed, and when (ms).
class RecurNo {
  final String every;
  final int amount, at;
  const RecurNo(this.every, this.amount, this.at);
  Map<String, Object> toJson() => {'e': every, 'a': amount, 'at': at};
}

/// The saved dismissals (bad entries dropped).
Map<String, RecurNo> recurNoFrom(Object? raw) => {
  if (raw is Map)
    for (final MapEntry(:key, :value) in raw.entries)
      if ((key, value) case (final String k, final Map<Object?, Object?> v))
        if ((v['e'], v['a'], v['at']) case (final String e, final num a, final num at))
          k: RecurNo(e, a.round(), at.round()),
};

/// Whether [r] stays dismissed: until its beat changes, or its amount moves
/// by more than 10% from the amount dismissed (a price change, a new plan).
bool recurDismissed(Recurring r, Map<String, RecurNo> no) {
  final n = no[r.key];
  return n != null && n.every == r.every.name && (r.amount - n.amount).abs() <= n.amount.abs() ~/ 10;
}

/// [no] with [r] dismissed at [now], pruned: entries older than
/// [kRecurNoDays] go, then all but the newest [kRecurNoMax].
Map<String, RecurNo> recurDismiss(Map<String, RecurNo> no, Recurring r, int now) {
  final all = {...no, r.key: RecurNo(r.every.name, r.amount, now)};
  final keep = all.entries.where((e) => now - e.value.at <= kRecurNoDays * kDay).toList()
    ..sort((a, b) => b.value.at.compareTo(a.value.at));
  return {for (final e in keep.take(kRecurNoMax)) e.key: e.value};
}

// ---------------------------------------------------------------------------
// Words

/// "Monthly", "Weekly", "Yearly".
String recurLabel(RecurEvery e) => repeatLabel(e.repeat);

/// The quick-add line that makes the bill: its title and amount. The amount
/// carries a currency mark TASK always reads as money ("/-" for currencies
/// quick add has no mark for), so a small one isn't taken for a count.
String recurBillText(Recurring r, String cur) {
  final n = plainAmount(r.amount);
  final mark = const ['₹', r'$', '€', '£'].contains(cur) ? '$cur$n' : '$n/-';
  return '${r.title.isEmpty ? 'Bill' : r.title} $mark';
}
