// The Money tab's sections. Each builder returns its rows (header first) for
// the month on screen, or nothing when it has nothing to say. Order and
// visibility come from Settings → Money tab.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/forecast.dart';
import '../core/ledger.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'money.dart';
import 'money_charts.dart';
import 'money_forecast.dart';
import 'money_pages.dart';
import 'money_recurring.dart';
import 'motion.dart';
import 'tasks.dart';
import 'theme.dart';

part 'money_sections_charts.dart';
part 'money_sections_lists.dart';

/// Everything the sections need, worked out once per build.
class MoneyCtx {
  final AppState app;
  final Money m;
  final int month, now, startDay, from, to;
  final bool current;
  final MonthStats st;
  final NetWorthSummary nw;
  Map<String, int> get bal => nw.bal;

  /// [month] defaults to the cycle the Money tab is showing.
  factory MoneyCtx(AppState app, {int? month}) =>
      MoneyCtx._(app, month ?? app.moneyMonth, nowMs(), app.moneyPrefs.budgetStartDay);

  MoneyCtx._(this.app, this.month, this.now, this.startDay)
    : m = app.s.money,
      current = cycleMonth(now, startDay: startDay) == month,
      from = cycleRange(month, startDay: startDay).$1,
      to = cycleRange(month, startDay: startDay).$2,
      st = app.stats(month),
      nw = app.netWorthSummaryFor(month);

  String cash(int v, {bool sign = false, bool compact = false}) => app.cash(v, sign: sign, compact: compact);
  int get todayIndex => current ? ((sod(now) - from) / kDay).round() : -1;

  /// "MONTH", or "CYCLE" when the budget month doesn't start on the 1st.
  String get period => startDay > 1 ? 'CYCLE' : 'MONTH';
}

typedef SectionBuilder = List<Widget> Function(BuildContext context, MoneyCtx c, bool first);

final Map<String, SectionBuilder> kSectionBuilders = {
  'review': _review,
  'bills': _bills,
  'budgets': _budgets,
  'pace': _pace,
  'accounts': _accounts,
  'plans': _plans,
  'goals': _goals,
  'loans': _loans,
  'cashflow': _cashflow,
  'breakdown': _breakdown,
  'moons': _moons,
  'networth': _networth,
  'activity': _activity,
};

// ---------------------------------------------------------------------------
// Shared bits

class MoneyHint extends StatelessWidget {
  final String text;
  final String? action;
  final VoidCallback? onAction;
  const MoneyHint(this.text, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: Typo.body(height: kProseHeight, color: pal.sub),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 12), HeadAction(action!, onAction ?? () {})],
        ],
      ),
    );
  }
}

class HeadAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const HeadAction(this.label, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(label, style: Typo.label(color: Pal.of(context).accentInk)),
          ),
        ),
      ),
    ),
  );
}

class HeadSum extends StatelessWidget {
  final String text;
  final Color? color;
  const HeadSum(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Text(text, style: Typo.label(color: color ?? Pal.of(context).sub));
}

/// Emoji in a soft circle of [color].
class EmojiBadge extends StatelessWidget {
  final String emoji, color;
  final double size;
  const EmojiBadge(this.emoji, this.color, {super.key, this.size = 40});
  @override
  Widget build(BuildContext context) {
    final c = hexColor(color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.withValues(alpha: Pal.of(context).light ? .2 : .26),
        border: Border.all(color: c, width: 2),
      ),
      child: Text(
        emoji,
        style: TextStyle(fontSize: size * .44, height: 1.1, color: c), // type-scale: sized to the tile
      ),
    );
  }
}

const kAcctEmoji = {
  'checking': '🏦',
  'savings': '🐷',
  'credit': '💳',
  'cash': '💵',
  'wallet': '👛',
  'investment': '📈',
  'loan': '🧾',
  'property': '🏠',
  'other': '•',
};

/// A plain row on the panel: badge, two lines of text, and something on the right.
class PanelRow extends StatelessWidget {
  final Widget lead;
  final String title;
  final String? sub;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;
  final String? semantics;
  const PanelRow({
    super.key,
    required this.lead,
    required this.title,
    this.sub,
    this.trailing,
    this.below,
    this.onTap,
    this.semantics,
  });
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: onTap != null,
      label: semantics,
      excludeSemantics: semantics != null,
      child: Pressable(
        scale: .985,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            color: pal.row,
            border: Border(bottom: BorderSide(color: pal.rule)),
          ),
          child: Row(
            children: [
              lead,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Typo.heading(height: 1.1, color: pal.text),
                          ),
                        ),
                        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
                      ],
                    ),
                    if (sub != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        sub!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Typo.meta(color: pal.sub).strong,
                      ),
                    ],
                    if (below != null) ...[const SizedBox(height: 8), below!],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _pad(Widget child, {double top = 4, double bottom = 10}) =>
    Padding(padding: EdgeInsets.fromLTRB(20, top, 20, bottom), child: child);

// ---------------------------------------------------------------------------
// To review

List<Widget> _review(BuildContext context, MoneyCtx c, bool first) {
  final q = reviewQueue(c.m);
  if (q.isEmpty) return const [];
  return [
    GroupHead(
      'TO REVIEW',
      count: q.length,
      first: first,
      color: Pal.of(context).accentInk,
      trailing: HeadAction('MARK ALL REVIEWED', c.app.markAllReviewed),
    ),
    for (final t in q.take(4)) TxnRow(key: ValueKey('rv-${t.id}'), txn: t, showDate: true),
    if (q.length > 4) _SeeAll('SEE ALL ${q.length}', () => openTxnList(context, review: true)),
  ];
}

class _SeeAll extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _SeeAll(this.label, this.onTap);
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Pressable(
      scale: .98,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 20),
        decoration: BoxDecoration(
          color: pal.row,
          border: Border(bottom: BorderSide(color: pal.rule)),
        ),
        child: Row(
          children: [
            Text(label, style: Typo.label(color: pal.accentInk)),
            const Spacer(),
            Icon(Icons.chevron_right_rounded, size: 22, color: pal.placeholder),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Upcoming bills

/// Upcoming bills, then spends that look like bills but aren't yet (LOOKS RECURRING).
List<Widget> _bills(BuildContext context, MoneyCtx c, bool first) {
  if (!c.current) return const [];
  final bills = upcomingBills(c.app.s.tasks, c.now);
  return [
    if (bills.isNotEmpty) ...[
      GroupHead(
        'UPCOMING BILLS',
        count: bills.length,
        first: first,
        trailing: HeadSum(c.cash(bills.fold(0, (a, t) => a + t.amount))),
      ),
      for (final t in bills) TaskRow(key: ValueKey('bill-${t.id}|${t.due}'), task: t),
    ],
    ...recurringRows(c.app, first: first && bills.isEmpty),
  ];
}

// ---------------------------------------------------------------------------
// Category budgets

List<Widget> _budgets(BuildContext context, MoneyCtx c, bool first) {
  final st = c.st;
  final cats = c.m.cats.where((x) => !x.income && ((st.byCat[x.id] ?? 0) != 0 || (st.limit[x.id] ?? 0) > 0)).toList()
    ..sort((a, b) {
      final la = st.limit[a.id] ?? 0, lb = st.limit[b.id] ?? 0;
      if ((la > 0) != (lb > 0)) return la > 0 ? -1 : 1;
      return (st.byCat[b.id] ?? 0).compareTo(st.byCat[a.id] ?? 0);
    });
  final out = <Widget>[GroupHead('BUDGETS', first: first, trailing: HeadAction('EDIT', () => openCategories(context)))];
  if (cats.isEmpty) {
    out.add(const MoneyHint('Spending shows up here by category. Give categories a monthly limit under EDIT.'));
    return out;
  }
  final top = st.byCat.values.fold(0, math.max);
  for (final x in cats) {
    out.add(
      CatRow(key: ValueKey('cat-${x.id}'), cat: x, spent: st.byCat[x.id] ?? 0, limit: st.limit[x.id] ?? 0, top: top),
    );
  }
  // Spending in categories with no limit (counted in the total, not in any bar's limit).
  final loose = cats
      .where((x) => (st.limit[x.id] ?? 0) == 0 && !x.excluded)
      .fold(0, (a, x) => a + (st.byCat[x.id] ?? 0));
  if (loose > 0 && cats.any((x) => (st.limit[x.id] ?? 0) > 0)) {
    out.add(MoneyHint('${c.cash(loose)} in categories without a limit.'));
  }
  return out;
}

class CatRow extends StatelessWidget {
  final MCat cat;
  final int spent, limit;

  /// The biggest category's spend: without a limit, bars compare against it.
  final int top;
  const CatRow({super.key, required this.cat, required this.spent, required this.limit, required this.top});
  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final col = hexColor(cat.color);
    final over = limit > 0 && spent > limit;
    final rolled = cat.rollover && limit != app.s.money.limitIn(cat, app.moneyMonth);
    final sub = [
      if (limit > 0) over ? '${app.cash(spent - limit)} over' : '${app.cash(limit - spent)} left',
      if (rolled) 'incl. rollover',
      if (cat.excluded) 'not in budget',
    ].join(' · ');
    return PanelRow(
      onTap: () => openCatSheet(context, cat),
      semantics: '${cat.name}, ${app.cash(spent)} spent${limit > 0 ? ' of ${app.cash(limit)}' : ''}',
      lead: CatBadge(cat, size: 36),
      title: cat.name,
      sub: sub.isEmpty ? null : sub,
      trailing: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: app.cash(spent),
              style: TextStyle(color: over ? pal.red : pal.text),
            ),
            if (limit > 0)
              TextSpan(
                text: ' / ${app.cash(limit)}',
                style: TextStyle(color: pal.sub),
              ),
          ],
        ),
        style: Typo.heading(color: pal.text).heavy.num,
      ),
      below: MoneyBar(
        frac: limit > 0 ? spent / limit : (top <= 0 ? 0 : spent / top),
        color: over ? pal.red : col,
        height: 5,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Spending pace

List<Widget> _pace(BuildContext context, MoneyCtx c, bool first) {
  final daily = dailySpend(c.m, c.month, startDay: c.startDay);
  final cum = cumulative(daily);
  if (cum.isEmpty || (cum.last == 0 && c.st.budget == 0)) return const [];
  final last = cumulative(dailySpend(c.m, addMonths(c.month, -1), startDay: c.startDay));
  final i = c.todayIndex;
  String? status;
  if (c.st.budget > 0) {
    final n = cum.length;
    final at = i >= 0 ? i : n - 1;
    final even = (c.st.budget * (at + 1) / n).round();
    final diff = cum[at] - even;
    status = diff.abs() < c.st.budget * .02
        ? 'ON PACE'
        : (diff > 0 ? '${c.cash(diff, compact: true)} OVER PACE' : '${c.cash(-diff, compact: true)} UNDER PACE');
  }
  final pal = Pal.of(context);
  final chart = PaceChart(
    cum: cum,
    lastCum: last,
    budget: c.st.budget,
    today: i,
    fromMs: c.from,
    startDay: c.startDay,
    money: (v) => c.cash(v, compact: true),
  );
  return [
    GroupHead(
      'SPENDING PACE',
      first: first,
      trailing: status == null ? null : HeadSum(status, color: status.contains('OVER') ? pal.amber : null),
    ),
    _pad(chart),
    _pad(
      // A Wrap, so large text puts EVEN PACE on a second line instead of overflowing.
      Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          // The same colour as this month's line: amber when it's over pace.
          _Key(color: chart.ink(pal), label: monthShort(c.month).toUpperCase()),
          _Key(color: pal.sub.withValues(alpha: .5), label: monthShort(addMonths(c.month, -1)).toUpperCase()),
          if (c.st.budget > 0) _Key(color: pal.sub, label: 'EVEN PACE', dashed: true),
        ],
      ),
      top: 0,
      bottom: 6,
    ),
    if (spendForecast(c.m, c.st, c.month, c.now, startDay: c.startDay) case final f?)
      ForecastLine(f, c.m.currency, key: ValueKey('forecast-${c.month}')),
  ];
}

class _Key extends StatelessWidget {
  final Color color;
  final String label;
  final bool dashed;
  const _Key({required this.color, required this.label, this.dashed = false});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 3,
        decoration: BoxDecoration(
          color: dashed ? null : color,
          borderRadius: BorderRadius.circular(2),
          gradient: dashed
              ? LinearGradient(
                  colors: [color, color, Colors.transparent, Colors.transparent, color, color],
                  stops: const [0, .35, .35, .65, .65, 1],
                )
              : null,
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: Typo.tag(color: Pal.of(context).sub)),
    ],
  );
}
