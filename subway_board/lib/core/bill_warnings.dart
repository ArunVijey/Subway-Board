// Low-balance bill warnings: a bill due soon whose pay-from account can't
// cover it, after the other bills that account pays before it. Shown on the
// bill's row (Tasks, Today, Money) and, when turned on, sent once as a
// notification per bill occurrence.
import 'ledger.dart';
import 'money.dart';
import 'summary.dart' show SummaryText, maskedAmount;
import 'tasks.dart';
import 'util.dart';

/// Saved keys (Settings.extra). The defaults save nothing.
const kLowBalWarnKey = 'lowBalWarn', kLowBalDaysKey = 'lowBalDays', kLowBalNotifyKey = 'lowBalNotify';

/// Bill occurrences already notified: 'taskId|YYYY-MM-DD' → the moment the
/// notification was (or is) set to show.
const kLowBalSentKey = 'lowBalSent';

/// How many days ahead a bill is checked (the setting's choices) and the default.
const kLowBalDays = [1, 3, 5, 7];
const kLowBalDaysDefault = 3;

/// A bill its account may not cover.
class LowBalance {
  final Task bill;
  final Account acct;

  /// The account's balance now, and what earlier unpaid bills from the same
  /// account (overdue, or due before this one) will take out of it first.
  final int balance, ahead;
  const LowBalance(this.bill, this.acct, this.balance, this.ahead);

  /// How much more the account needs for this bill.
  int get short => bill.amount + ahead - balance;

  /// One per occurrence: a repeating bill's next due date is a new one.
  String get key => lowBalKey(bill);
}

String lowBalKey(Task t) => '${t.id}|${t.due}';

/// The account bill [t] is paid from: its own, or [fallback] (the account a
/// payment with none set is logged to). Null when neither exists.
Account? billAccount(Money m, Task t, String fallback) => m.acctOf(t.acct) ?? m.acctOf(fallback);

/// Open bills due within [days] days of [now] (overdue ones included) that
/// their account can't cover, by task id.
///
/// Rule: unpaid bills are taken soonest first (as Tasks sorts them); each
/// account's current balance (as of today) has to pay, in that order, every
/// bill drawn on it; a bill in the window whose turn comes when less than its
/// amount is left is low. Skipped: bills with no account (none set and no
/// default), credit cards and loans (a bill on credit doesn't need money in
/// the account), and archived accounts (no longer kept up to date).
Map<String, LowBalance> lowBalanceBills(
  Money m,
  List<Task> tasks, {
  required int now,
  required int days,
  required String fallbackAcct,
}) {
  final out = <String, LowBalance>{};
  final end = dstr(addDays(sod(now), days));
  final bills = tasks.where((t) => !t.done && t.isBill && t.due.isNotEmpty).toList()..sort(compareTasks);
  if (bills.isEmpty) return out;
  final bal = balances(m, until: asOfDayEnd(now));
  final taken = <String, int>{};
  for (final t in bills) {
    final a = billAccount(m, t, fallbackAcct);
    if (a == null || a.debt || a.archived) continue;
    final before = taken[a.id] ?? 0;
    taken[a.id] = before + t.amount;
    if (t.due.compareTo(end) > 0) continue;
    final b = bal[a.id] ?? 0;
    if (b - before < t.amount) out[t.id] = LowBalance(t, a, b, before);
  }
  return out;
}

/// The in-app line: "Low balance · HDFC ₹8,000 · ₹4,000 short", or without
/// figures while balances are [hidden].
String lowBalanceLine(LowBalance w, String cur, {required bool hidden}) {
  if (hidden) return 'Low balance · ${w.acct.name} may not cover it';
  return 'Low balance · ${w.acct.name} ${fmtMoney(w.balance, cur)} · ${fmtMoney(w.short, cur)} short';
}

/// The notification for [w], worded as of [at], the moment it shows (which
/// can be a day after it's scheduled). [private] (App lock on): no bill, account or
/// amount at all. [hideAmounts]: the bill and account, amounts masked.
SummaryText lowBalanceText(LowBalance w, int at, String cur, {bool private = false, bool hideAmounts = false}) {
  if (private) return const SummaryText('Low balance before a bill', 'A bill due soon may not be covered.');
  final day = dueLabel(w.bill.due, at);
  final when = w.bill.overdue(at) ? 'Overdue' : 'Due ${day == 'Today' || day == 'Tomorrow' ? day.toLowerCase() : day}';
  final title = 'Low balance for ${w.bill.title.trim().isEmpty ? 'a bill' : w.bill.title.trim()}';
  if (hideAmounts) return SummaryText(title, '$when · ${w.acct.name} may not cover it (${maskedAmount(cur)})');
  final other = w.ahead > 0 ? ', ${fmtMoney(w.ahead, cur)} of it for earlier bills' : '';
  return SummaryText(
    title,
    '$when · ${fmtMoney(w.bill.amount, cur)} from ${w.acct.name}, which has ${fmtMoney(w.balance, cur)}$other '
    '(${fmtMoney(w.short, cur)} short)',
  );
}

/// When a warning's one notification shows: the next bill reminder time
/// ([billTime], minutes after midnight) on or before the due day, or in a
/// minute when that has passed (due today after the reminder time, overdue).
int lowBalanceAt(LowBalance w, int now, int billTime) {
  DateTime day(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
  int at(int d0) {
    final d = day(d0);
    return DateTime(d.year, d.month, d.day, billTime ~/ 60, billTime % 60).millisecondsSinceEpoch;
  }

  var t = at(sod(now));
  if (t <= now) t = at(addDays(sod(now), 1));
  return dstr(t).compareTo(w.bill.due) <= 0 ? t : now + kMin;
}

/// One low-balance notification to schedule.
class LowBalanceAlert {
  final String key;
  final int at;
  final SummaryText text;
  const LowBalanceAlert(this.key, this.at, this.text);
}

/// The notifications to schedule for [warnings], given [sent] (see
/// [kLowBalSentKey]): none for an occurrence already shown (its moment has
/// passed); the same moment again for one still waiting.
List<LowBalanceAlert> lowBalanceAlerts(
  Iterable<LowBalance> warnings,
  Map<String, int> sent, {
  required int now,
  required int billTime,
  required SummaryText Function(LowBalance w, int at) text,
}) => [
  for (final w in warnings)
    if (sent[w.key] == null || sent[w.key]! > now)
      if (sent[w.key] ?? lowBalanceAt(w, now, billTime) case final at) LowBalanceAlert(w.key, at, text(w, at)),
];

/// The record to keep after scheduling [scheduled]: occurrences already shown
/// stay while still [live] (warned about now) or until a week after their due
/// day, so the record doesn't grow; ones still waiting are replaced by what's
/// scheduled now (one whose bill was paid or topped up meanwhile is dropped,
/// never having been shown).
Map<String, int> lowBalanceLedger(
  Map<String, int> sent,
  Iterable<LowBalanceAlert> scheduled,
  int now, {
  Set<String> live = const {},
}) {
  final keep = dstr(addDays(sod(now), -7));
  return {
    for (final e in sent.entries)
      if (e.value <= now && (live.contains(e.key) || e.key.split('|').last.compareTo(keep) >= 0)) e.key: e.value,
    for (final a in scheduled) a.key: a.at,
  };
}
