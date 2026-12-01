// Money tab sections that chart things: income vs spending, by category, daily moons, net worth, and this month's transactions.
part of 'money_sections.dart';

List<Widget> _cashflow(BuildContext context, MoneyCtx c, bool first) {
  final pal = Pal.of(context);
  final months = cashflow(c.m, c.month, 6, startDay: c.startDay);
  if (months.every((x) => x.income == 0 && x.spent == 0)) return const [];
  final net = months.last.net;
  return [
    GroupHead(
      'INCOME VS SPENDING',
      first: first,
      trailing: HeadSum(
        '${monthShort(c.month).toUpperCase()} ${c.cash(net, sign: true, compact: true)}',
        color: net >= 0 ? pal.green : pal.red,
      ),
    ),
    _pad(
      FlowChart(
        months: months,
        selected: c.month,
        money: (v) => c.cash(v, sign: true, compact: true),
        onTap: (m0) {
          tick();
          c.app.setMoneyMonth(m0);
        },
      ),
    ),
    _pad(
      Row(
        children: [
          _Key(color: pal.green, label: 'IN'),
          const SizedBox(width: 16),
          _Key(color: pal.text.withValues(alpha: .82), label: 'OUT'),
          const Spacer(),
          Text('TAP A MONTH TO OPEN IT', style: cond(12, FontWeight.w800, ls: .08, color: pal.placeholder)),
        ],
      ),
      top: 0,
      bottom: 6,
    ),
  ];
}

// ---------------------------------------------------------------------------
// Spending by category

List<Widget> _breakdown(BuildContext context, MoneyCtx c, bool first) {
  final byCat = c.st.byCat.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
  if (byCat.isEmpty) return const [];
  final total = byCat.fold(0, (a, e) => a + e.value);
  const top = 6;
  final shown = byCat.take(top).toList();
  final rest = byCat.skip(top).fold(0, (a, e) => a + e.value);
  final pal = Pal.of(context);
  return [
    GroupHead('WHERE IT WENT', first: first, trailing: HeadSum(c.cash(total))),
    _pad(
      ShareBar(
        parts: [
          for (final e in shown) (hexColor(c.m.catOf(e.key).color), e.value),
          if (rest > 0) (pal.placeholder, rest),
        ],
      ),
      top: 2,
      bottom: 8,
    ),
    for (final e in shown) _ShareRow(cat: c.m.catOf(e.key), amount: e.value, total: total, c: c),
    if (rest > 0)
      _ShareRow(
        cat: MCat(id: '_rest', name: '${byCat.length - top} more', emoji: '…', color: '#71717a'),
        amount: rest,
        total: total,
        c: c,
      ),
  ];
}

class _ShareRow extends StatelessWidget {
  final MCat cat;
  final int amount, total;
  final MoneyCtx c;
  const _ShareRow({required this.cat, required this.amount, required this.total, required this.c});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final pct = total <= 0 ? 0 : (amount * 100 / total).round();
    return Pressable(
      scale: .985,
      onTap: cat.id == '_rest' ? null : () => openTxnList(context, cat: cat.id, month: c.month),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 7, 20, 7),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: hexColor(cat.color), shape: BoxShape.circle),
            ),
            const SizedBox(width: 12),
            Text(cat.emoji, style: const TextStyle(fontSize: 15)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                cat.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(15, FontWeight.w600, color: pal.text),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$pct%',
              textAlign: TextAlign.right,
              style: cond(16, FontWeight.w800, color: pal.sub),
            ),
            const SizedBox(width: 12),
            Text(c.cash(amount), textAlign: TextAlign.right, style: _num(18, pal.text)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Daily moons

List<Widget> _moons(BuildContext context, MoneyCtx c, bool first) {
  final daily = dailySpend(c.m, c.month, startDay: c.startDay);
  final peak = daily.fold(0, math.max);
  if (peak == 0 && !c.current) return const [];
  final big = daily.indexOf(peak);
  final bigDay = addDays(c.from, big);
  return [
    GroupHead(
      'DAILY MOONS',
      first: first,
      trailing: peak > 0 ? HeadSum('FULLEST ${monthDay(bigDay).toUpperCase()} · ${c.cash(peak, compact: true)}') : null,
    ),
    _pad(
      MoonGrid(
        daily: daily,
        month0: c.month,
        startMs: c.from,
        startDay: c.startDay,
        weekStart: c.app.weekStart,
        today: c.todayIndex,
        onTap: (d) {
          final day0 = addDays(c.from, d);
          final n = c.m.txns.where((t) => t.isSpend && dstr(t.at) == dstr(day0)).length;
          c.app.showToast(
            '${weekdayShort(day0)}, ${monthDay(day0)} · ${daily[d] == 0 ? 'nothing spent' : '${c.cash(daily[d])} · $n spend${n == 1 ? '' : 's'}'}',
          );
        },
      ),
      top: 2,
    ),
  ];
}

// ---------------------------------------------------------------------------
// Net worth

List<Widget> _networth(BuildContext context, MoneyCtx c, bool first) {
  if (c.m.accounts.isEmpty) return const [];
  return [
    GroupHead('NET WORTH', first: first, trailing: HeadAction('ACCOUNTS', () => openAccountsList(context))),
    _pad(
      c.app.s.settings.hideNet ? const HiddenNetCard() : NetWorthCard(m: c.m, money: c.cash, showTotal: false),
      top: 0,
      bottom: 14,
    ),
  ];
}

/// Stands in for the net-worth graph while net worth is hidden.
class HiddenNetCard extends StatelessWidget {
  const HiddenNetCard({super.key});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.rule, width: 1.4),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text('Hidden. Tap the eye to show it.', style: inter(14, FontWeight.w500, color: pal.sub)),
          ),
          NetEye(hidden: true, color: pal.sub),
        ],
      ),
    );
  }
}
// ---------------------------------------------------------------------------
// This month's transactions

List<Widget> _activity(BuildContext context, MoneyCtx c, bool first) {
  final from = c.from, to = c.to;
  final txns = c.m.txns.where((t) => t.at >= from && t.at < to).toList()..sort((a, b) => b.at.compareTo(a.at));
  final out = <Widget>[
    GroupHead(
      'TRANSACTIONS',
      count: txns.isEmpty ? null : txns.length,
      first: first,
      trailing: HeadAction('SEARCH', () => openTxnList(context, month: c.month)),
    ),
  ];
  if (txns.isEmpty) {
    out.add(MoneyHint(c.current ? 'Nothing logged yet. Tap + and type “Lunch 180”.' : 'Nothing logged this month.'));
    return out;
  }
  String? lastDay;
  for (final t in txns.take(120)) {
    final d = dstr(t.at);
    if (d != lastDay) {
      lastDay = d;
      out.add(DayLine.of(context, dueLabel(d, c.now).toUpperCase(), txns.where((x) => dstr(x.at) == d)));
    }
    out.add(TxnRow(key: ValueKey(t.id), txn: t));
  }
  if (txns.length > 120) out.add(_SeeAll('SEE ALL ${txns.length}', () => openTxnList(context, month: c.month)));
  return out;
}

/// A day's heading in a list of transactions, with the day's net on the
/// right: +₹56 in green when more came in than went out, −₹86 when it didn't.
class DayLine extends StatelessWidget {
  final String label, total;

  /// Positive (more came in), negative, or zero / unknown.
  final int net;
  const DayLine({super.key, required this.label, required this.total, this.net = 0});

  /// The heading for [day]'s transactions.
  factory DayLine.of(BuildContext context, String label, Iterable<Txn> day) {
    final app = context.read<AppState>();
    final d = dayNet(day, app.s.money);
    return DayLine(
      label: label,
      total: d.any ? app.cash(d.net, sign: d.net > 0) : '',
      net: d.net,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.rule)),
      ),
      child: Row(
        children: [
          Text(label, style: cond(13, FontWeight.w800, ls: .1, color: pal.sub)),
          const Spacer(),
          Semantics(
            label: total.isEmpty ? null : (net > 0 ? 'Net $total in' : (net < 0 ? 'Net $total out' : 'Net even')),
            excludeSemantics: true,
            child: Text(total, style: cond(13, FontWeight.w800, ls: .1, color: net > 0 ? pal.green : pal.sub)),
          ),
        ],
      ),
    );
  }
}
