// Spending forecast: where the budget cycle is heading at the pace so far.
// Built on the Money tab's own numbers ([MonthStats]): spent, the budget,
// days left and the bills still to pay. Nothing here re-adds the cycle's
// transactions except to split out the bills already paid, which aren't
// part of the day-to-day pace.
import 'dart:math' as math;

import 'ledger.dart';
import 'money.dart';

/// Full days of the cycle that must have gone by before a forecast is shown.
/// With fewer, one big shop is multiplied ten times over: a ₹3,000 grocery
/// run on day 1 of a 30-day cycle would "forecast" ₹90,000. Three days is
/// about a tenth of a cycle, enough for a typical week's mix to start to show.
const kForecastMinDays = 3;

/// The month-end forecast for a budget cycle.
///
/// Formula (amounts in minor units, days counted in whole local days):
///
///     discretionary = spent − billsPaid − future
///     perDay        = discretionary ÷ daysGone         (daysGone includes today)
///     projected     = spent + perDay × daysAfter + billsAhead
///     diff          = projected − budget               (> 0: over, < 0: under)
///
/// - `spent` and `budget` are [MonthStats.spent] / [MonthStats.budget]:
///   spending and refunds only, so transfers, balance updates, goal saves and
///   loan repayments never count, nor anything excluded from budgets.
/// - `billsPaid` is what bill tasks logged this cycle (their payments are in
///   `spent` but aren't day-to-day spending, so they don't set the pace).
/// - `billsAhead` is [MonthStats.upcoming]: unpaid bills due by the cycle's
///   end, overdue ones included (only each repeating bill's next due date).
/// - `future` is day-to-day spending dated after today: it's in `spent` (so
///   counted once in `projected`) but hasn't happened yet, so it doesn't set the pace.
/// - `daysAfter` is the days left after today ([MonthStats.daysLeft] − 1).
class SpendForecast {
  final int spent, billsPaid, future, billsAhead, budget, daysGone, daysAfter;
  const SpendForecast({
    required this.spent,
    required this.billsPaid,
    this.future = 0,
    required this.billsAhead,
    required this.budget,
    required this.daysGone,
    required this.daysAfter,
  });

  /// Day-to-day spending so far (bills paid taken out; never below zero).
  int get discretionary => math.max(0, spent - billsPaid - future);

  /// The day-to-day pace so far, per day.
  int get perDay => daysGone <= 0 ? 0 : (discretionary / daysGone).round();

  /// Where the cycle ends at this pace, bills to come included.
  int get projected => spent + perDay * daysAfter + billsAhead;

  /// Over (positive) or under (negative) the budget at the end.
  int get diff => projected - budget;

  /// Within 2% of the budget either way: "on budget" (the same band the
  /// pace section calls ON PACE).
  bool get even => diff.abs() < budget * .02;
}

/// The forecast for the cycle stored under [month0], from its [MonthStats]
/// [st]; null when there's no budget, the cycle isn't the current one, or
/// fewer than [kForecastMinDays] full days of it have gone by.
SpendForecast? spendForecast(Money m, MonthStats st, int month0, int now, {int startDay = 1}) {
  if (st.budget <= 0 || st.daysLeft <= 0) return null;
  final days = cycleDays(month0, startDay: startDay);
  final daysGone = days - st.daysLeft + 1;
  if (daysGone <= kForecastMinDays) return null;
  final (from, to) = cycleRange(month0, startDay: startDay);
  final tomorrow = asOfDayEnd(now);
  var billsPaid = 0, future = 0;
  for (final t in m.txns) {
    if (t.at < from || t.at >= to) continue;
    if (t.task != null) {
      billsPaid += spendOf(t, m); // whenever it's dated: taken out of the pace once
    } else if (t.at >= tomorrow) {
      future += spendOf(t, m);
    }
  }
  return SpendForecast(
    spent: st.spent,
    billsPaid: billsPaid,
    future: future,
    billsAhead: st.upcoming,
    budget: st.budget,
    daysGone: daysGone,
    daysAfter: st.daysLeft - 1,
  );
}

/// [v] rounded for a forecast: to the nearest 10 below 1,000 and the nearest
/// 100 from there (a projection isn't exact to the rupee).
int roundForecast(int v) {
  final a = v.abs();
  final step = a >= 100000 ? 10000 : 1000;
  final r = ((a + step ~/ 2) ~/ step) * step;
  return v < 0 ? -r : r;
}

/// "At this pace you'll finish ₹2,300 over" / "… ₹1,100 under" / "… about on budget".
String forecastHeadline(SpendForecast f, String cur) {
  if (f.even) return 'At this pace you’ll finish about on budget';
  final d = roundForecast(f.diff);
  return 'At this pace you’ll finish ${fmtMoney(d.abs(), cur)} ${f.diff > 0 ? 'over' : 'under'}';
}

/// The working, for the info line: each figure that goes into [SpendForecast.projected].
String forecastWorking(SpendForecast f, String cur) {
  String c(int v) => fmtMoney(v, cur);
  final days = f.daysAfter == 1 ? '1 more day' : '${f.daysAfter} more days';
  return [
    'Spent ${c(f.spent)} so far${f.billsPaid > 0 ? ' (${c(f.billsPaid)} of it bills)' : ''}',
    '+ ${c(f.perDay)} a day day-to-day × $days',
    if (f.billsAhead > 0) '+ ${c(f.billsAhead)} of bills still due',
    '= ${c(f.projected)} against a ${c(f.budget)} budget.',
    'Transfers, goal savings and repayments aren’t counted.',
  ].join('\n');
}
