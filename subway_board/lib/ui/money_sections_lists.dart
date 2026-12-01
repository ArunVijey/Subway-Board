// Money tab sections that list things: accounts, trip and event budgets, savings goals, loans.
part of 'money_sections.dart';

List<Widget> _accounts(BuildContext context, MoneyCtx c, bool first) {
  final live = c.m.liveAccounts.toList();
  if (live.isEmpty) {
    return [
      GroupHead('ACCOUNTS', first: first),
      MoneyHint(
        'Add your bank accounts, cards and cash to see balances and net worth.',
        action: 'ADD',
        onAction: () => openAccountSheet(context, null),
      ),
    ];
  }
  return [
    GroupHead(
      'ACCOUNTS',
      count: live.length,
      first: first,
      trailing: HeadAction('ALL', () => openAccountsList(context)),
    ),
    _AccountCards(c: c, accounts: live),
  ];
}

class _AccountCards extends StatefulWidget {
  final MoneyCtx c;
  final List<Account> accounts;
  const _AccountCards({required this.c, required this.accounts});
  @override
  State<_AccountCards> createState() => _AccountCardsState();
}

class _AccountCardsState extends State<_AccountCards> {
  // keepPage off: the strip sits inside the Money list, and restoring would pick up the
  // list's scroll offset (far past the strip's end) and jump to the last card.
  final _ctl = PageController(viewportFraction: .78, keepPage: false);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final from = c.from, to = c.nw.until;
    final count = widget.accounts.length;
    // Balances add up to net worth, so they hide with it.
    final hidden = c.app.s.settings.hideNet;
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    return Column(
      children: [
        SizedBox(
          height: 138 + (scale - 1) * 44,
          child: PageView.builder(
            key: const PageStorageKey('account-cards'),
            controller: _ctl,
            padEnds: false,
            itemCount: count,
            onPageChanged: (_) => tick(),
            itemBuilder: (context, i) {
              final left = i == 0 ? 20.0 : 6.0, right = i == count - 1 ? 20.0 : 6.0;
              final a = widget.accounts[i];
              return Padding(
                padding: EdgeInsets.fromLTRB(left, 4, right, 8),
                child: _Card(
                  color: hexColor(a.color),
                  label:
                      '${kAcctEmoji[a.type] ?? '•'}  ${(kAcctTypes[a.type] ?? a.type).toUpperCase()}${c.m.defaultAcct == a.id ? ' · DEFAULT' : ''}',
                  title: hidden ? c.app.maskedCash : c.cash(c.bal[a.id] ?? 0),
                  sub: a.name,
                  change: hidden ? 0 : acctChange(c.m, a.id, from, to),
                  period: c.current ? 'THIS ${c.period}' : 'IN ${monthShort(c.month).toUpperCase()}',
                  money: c.cash,
                  onTap: () => openAccountSheet(context, a),
                ),
              );
            },
          ),
        ),
        if (count > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            // Follows the scroll itself, so a restored position shows the right dot.
            child: AnimatedBuilder(
              animation: _ctl,
              builder: (context, _) {
                final page = _ctl.hasClients && _ctl.position.hasContentDimensions
                    ? (_ctl.position.pixels >= _ctl.position.maxScrollExtent - 1 ? count - 1 : (_ctl.page ?? 0).round())
                    : 0;
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < count; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == page ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == page ? Pal.of(context).accent : Pal.of(context).rule,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  final Color color;
  final String label, title, sub, period;
  final int change;
  final String Function(int, {bool sign, bool compact}) money;
  final VoidCallback onTap;
  const _Card({
    required this.color,
    required this.label,
    required this.title,
    required this.sub,
    required this.change,
    required this.period,
    required this.money,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: '$label $sub $title',
      excludeSemantics: true,
      child: Pressable(
        scale: .97,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          decoration: BoxDecoration(
            color: pal.rowNext,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Typo.tag(color: pal.sub),
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title, style: Typo.headline(color: pal.text, height: 1).num),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Typo.meta(color: pal.sub).strong,
                    ),
                  ),
                  if (change != 0) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${money(change, sign: true, compact: true)} $period',
                          maxLines: 1,
                          style: Typo.tag(color: change > 0 ? pal.green : pal.red),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Trip & event budgets

List<Widget> _plans(BuildContext context, MoneyCtx c, bool first) {
  final list = shownPlans(c.m, c.now);
  final out = <Widget>[
    GroupHead('TRIPS & EVENTS', first: first, trailing: HeadAction('ADD', () => openPlanSheet(context, null))),
  ];
  if (list.isEmpty) {
    out.add(
      MoneyHint(
        c.m.plans.isEmpty
            ? 'Set a budget for a trip, a festival or a project, separate from the month.'
            : 'No pinned budgets. Pin one to keep it here.',
      ),
    );
    return out;
  }
  for (final p in list) {
    out.add(PlanRow(key: ValueKey('plan-${p.id}'), plan: p, c: c));
  }
  return out;
}

class PlanRow extends StatelessWidget {
  final Plan plan;
  final MoneyCtx c;
  const PlanRow({super.key, required this.plan, required this.c});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final p = plan;
    final spent = planSpent(c.m, p, c.now);
    final (from, to) = planWindow(p, c.now);
    final state = planState(p, c.now);
    final over = p.amount > 0 && spent > p.amount;
    String when;
    if (p.period == 'custom') {
      when = to == 0 ? 'From ${monthDay(from)}' : rangeLabel(from, to - 1);
    } else {
      when =
          '${const {'daily': 'Today', 'weekly': 'This week', 'monthly': 'This month', 'yearly': 'This year'}[p.period]} · ${rangeLabel(from, to - 1)}';
    }
    final daysLeft = to == 0 ? 0 : ((to - sod(c.now)) / kDay).round();
    final sub = [
      when,
      if (state == 'upcoming') 'starts ${dueLabel(dstr(from), c.now).toLowerCase()}',
      if (state == 'ended') 'ended',
      if (state == 'live' && p.amount > 0 && !over && daysLeft > 0)
        '${c.cash((p.amount - spent) ~/ daysLeft)}/day left',
    ].join(' · ');
    return PanelRow(
      onTap: () => openPlanSheet(context, p),
      semantics: '${p.name}, ${c.cash(spent)} of ${c.cash(p.amount)}',
      lead: EmojiBadge(p.emoji, p.color, size: 36),
      title: p.name,
      sub: sub,
      trailing: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: c.cash(spent),
              style: TextStyle(color: over ? pal.red : pal.text),
            ),
            if (p.amount > 0)
              TextSpan(
                text: ' / ${c.cash(p.amount)}',
                style: TextStyle(color: pal.sub),
              ),
          ],
        ),
        style: Typo.heading(color: pal.text).heavy.num,
      ),
      below: MoneyBar(
        frac: p.amount > 0 ? spent / p.amount : 0,
        color: over ? pal.red : hexColor(p.color),
        height: 5,
        mark: state == 'live' && to != 0 ? (c.now - from) / (to - from) : null,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Savings goals

List<Widget> _goals(BuildContext context, MoneyCtx c, bool first) {
  final list = c.m.goals.where((g) => g.kind == 'save' && !g.archived).toList();
  final out = <Widget>[
    GroupHead(
      'GOALS',
      count: list.isEmpty ? null : list.length,
      first: first,
      trailing: HeadAction('ADD', () => openGoalSheet(context, null)),
    ),
  ];
  if (list.isEmpty) {
    out.add(
      const MoneyHint('Save toward a trip, a laptop or an emergency fund, and see how much to put aside each month.'),
    );
    return out;
  }
  for (final g in list) {
    out.add(GoalRow(key: ValueKey('goal-${g.id}'), goal: g, c: c));
  }
  return out;
}

class GoalRow extends StatelessWidget {
  final Goal goal;
  final MoneyCtx c;
  const GoalRow({super.key, required this.goal, required this.c});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final g = goal;
    final saved = goalAmount(c.m, g);
    final done = g.target > 0 && saved >= g.target;
    final per = perMonthToGoal(c.m, g, c.now);
    final sub = done
        ? 'Goal reached 🎉'
        : [
            if (g.target > 0) '${c.cash(g.target - saved)} to go',
            if (per > 0) '${c.cash(per)}/month to reach it by ${monthDay(g.end)}',
            if (g.end > 0 && g.end <= c.now) 'target date passed',
          ].join(' · ');
    return PanelRow(
      onTap: () => openGoalSheet(context, g),
      semantics: '${g.name}, ${c.cash(saved)} saved${g.target > 0 ? ' of ${c.cash(g.target)}' : ''}',
      lead: EmojiBadge(g.emoji, g.color, size: 36),
      title: g.name,
      sub: sub.isEmpty ? null : sub,
      trailing: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: c.cash(saved),
              style: TextStyle(color: done ? pal.green : pal.text),
            ),
            if (g.target > 0)
              TextSpan(
                text: ' / ${c.cash(g.target)}',
                style: TextStyle(color: pal.sub),
              ),
          ],
        ),
        style: Typo.heading(color: pal.text).heavy.num,
      ),
      below: g.target > 0
          ? MoneyBar(frac: saved / g.target, color: done ? pal.green : hexColor(g.color), height: 5)
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// Loans

List<Widget> _loans(BuildContext context, MoneyCtx c, bool first) {
  final pal = Pal.of(context);
  final open = c.m.goals.where((g) => g.isLoan && !g.archived).toList();
  final owed = open.where((g) => g.kind == 'lent').fold(0, (a, g) => a + goalAmount(c.m, g));
  final owe = open.where((g) => g.kind == 'borrowed').fold(0, (a, g) => a + goalAmount(c.m, g));
  final out = <Widget>[
    GroupHead(
      'LOANS',
      count: open.isEmpty ? null : open.length,
      first: first,
      trailing: HeadAction('ADD', () => openLoanSheet(context, null)),
    ),
  ];
  if (open.isEmpty) {
    out.add(const MoneyHint('Keep track of money you lent or borrowed, and long-term loans like an EMI.'));
    return out;
  }
  out.add(
    _pad(
      Row(
        children: [
          Expanded(
            child: _Stat(label: 'YOU’RE OWED', value: c.cash(owed), color: owed > 0 ? pal.green : null),
          ),
          Expanded(
            child: _Stat(label: 'YOU OWE', value: c.cash(owe), color: owe > 0 ? pal.red : null),
          ),
        ],
      ),
      top: 0,
    ),
  );
  final short = open.where((g) => !g.longTerm).toList(), long = open.where((g) => g.longTerm).toList();
  for (final g in short) {
    out.add(LoanRow(key: ValueKey('loan-${g.id}'), loan: g, c: c));
  }
  if (long.isNotEmpty) {
    out.add(const GroupHead('LONG-TERM'));
    for (final g in long) {
      out.add(LoanRow(key: ValueKey('loan-${g.id}'), loan: g, c: c));
    }
  }
  return out;
}

class _Stat extends StatelessWidget {
  final String label, value;
  final Color? color;
  const _Stat({required this.label, required this.value, this.color});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Typo.tag(color: pal.sub)),
        const SizedBox(height: 2),
        Text(value, style: Typo.headline(color: color ?? pal.text).num),
      ],
    );
  }
}

class LoanRow extends StatelessWidget {
  final Goal loan;
  final MoneyCtx c;
  const LoanRow({super.key, required this.loan, required this.c});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final g = loan;
    final left = goalAmount(c.m, g), total = loanTotal(c.m, g);
    final paid = math.max(0, total - left);
    final lent = g.kind == 'lent';
    final sub = [
      lent ? 'You lent' : 'You borrowed',
      if (total > 0) '${c.cash(paid)} of ${c.cash(total)} back',
      if (g.end > 0) (g.end < c.now ? 'was due ${monthDay(g.end)}' : 'due ${monthDay(g.end)}'),
    ].join(' · ');
    return PanelRow(
      onTap: () => openLoanSheet(context, g),
      semantics: '${g.name}, ${lent ? 'owes you' : 'you owe'} ${c.cash(left)}',
      lead: EmojiBadge(g.emoji, g.color, size: 36),
      title: g.name,
      sub: sub,
      trailing: Text(
        left <= 0 ? 'SETTLED' : c.cash(left),
        style: left <= 0 ? Typo.label(color: pal.green) : Typo.heading(color: lent ? pal.green : pal.text).heavy.num,
      ),
      below: total > 0 ? MoneyBar(frac: paid / total, color: hexColor(g.color), height: 5) : null,
    );
  }
}
