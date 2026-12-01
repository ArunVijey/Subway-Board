// Trip and event budgets.
part of 'money_pages.dart';

void openPlanSheet(BuildContext context, Plan? p) => _sheet(context, _PlanSheet(p));

const _periods = [
  ('custom', 'One-off dates'),
  ('daily', 'Every day'),
  ('weekly', 'Every week'),
  ('monthly', 'Every month'),
  ('yearly', 'Every year'),
];

class _PlanSheet extends StatefulWidget {
  final Plan? p;
  const _PlanSheet(this.p);
  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late final AppState app = context.read<AppState>();
  late final Plan p =
      widget.p?.copy() ??
      Plan(id: 'p${uid()}', name: '', color: kPaletteMoney[6], start: sod(nowMs()), end: addDays(sod(nowMs()), 6));
  late final _name = TextEditingController(text: p.name);
  late final _emoji = TextEditingController(text: p.emoji);
  late final _amount = TextEditingController(text: p.amount > 0 ? plainAmount(p.amount) : '');

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    _amount.dispose();
    super.dispose();
  }

  bool _apply() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      app.showToast('Give it a name');
      return false;
    }
    final v = parseAmount(_amount.text);
    if (v == null || v <= 0) {
      app.showToast('Enter the budget amount');
      return false;
    }
    if (p.period == 'custom' && p.end != 0 && p.end < p.start) {
      app.showToast('The end is before the start');
      return false;
    }
    p
      ..name = name
      ..emoji = _emoji.text.trim().isEmpty ? '🧳' : _emoji.text.trim()
      ..amount = v;
    return true;
  }

  Widget _toggles<T>(Pal pal, List<(T, String, String)> items, List<T> chosen) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (id, label, color) in items)
        Pressable(
          onTap: () => setState(() => chosen.contains(id) ? chosen.remove(id) : chosen.add(id)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            decoration: BoxDecoration(
              color: chosen.contains(id) ? hexColor(color) : pal.field,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              label,
              style: inter(14, FontWeight.w700, color: chosen.contains(id) ? onColor(hexColor(color)) : pal.ink),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final existing = widget.p != null;
    final now = nowMs();
    final spent = existing ? planSpent(m, p, now) : 0;
    final txns = existing ? planTxns(m, p, now) : <Txn>[];
    final (from, to) = planWindow(p, now);
    final daysLeft = to == 0 ? 0 : ((to - sod(now)) / kDay).round();
    String date(int ms) =>
        ms == 0 ? 'Open' : shortDate(ms, year: DateTime.fromMillisecondsSinceEpoch(ms).year != DateTime.now().year);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(existing ? p.name : 'New budget'),
        if (existing) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                app.cash(spent),
                style: cond(
                  48,
                  FontWeight.w800,
                  height: 1,
                  color: spent > p.amount ? pal.red : pal.ink,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 4),
                child: Text('of ${app.cash(p.amount)}', style: cond(22, FontWeight.w700, color: pal.label)),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: MoneyBar(
              frac: p.amount > 0 ? spent / p.amount : 0,
              color: spent > p.amount ? pal.red : hexColor(p.color),
              height: 8,
              mark: to != 0 && now >= from && now < to ? (now - from) / (to - from) : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              [
                rangeLabel(from, to == 0 ? now : to - 1),
                if (planState(p, now) == 'live' && daysLeft > 0 && spent < p.amount)
                  '${app.cash((p.amount - spent) ~/ daysLeft)} a day for $daysLeft more day${daysLeft == 1 ? '' : 's'}',
                if (spent > p.amount) '${app.cash(spent - p.amount)} over',
              ].join(' · '),
              style: inter(14, FontWeight.w600, color: pal.label),
            ),
          ),
          if (p.mode == 'added' && planState(p, now) != 'ended')
            SheetBtn(
              'Add a spend to it',
              kind: BtnKind.yellow,
              onTap: () {
                Navigator.pop(context);
                openTxnSheet(context, null, plan: p.id);
              },
            ),
          if (txns.isNotEmpty) ...[
            _label(pal, 'COUNTED · ${txns.length}'),
            for (final t in txns.take(8)) _MiniTxn(t),
            if (txns.length > 8)
              Pressable(
                onTap: () => openTxnList(context, plan: p.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'SEE ALL ${txns.length}',
                    style: cond(15, FontWeight.w800, ls: .08, color: pal.accentInk),
                  ),
                ),
              ),
          ],
          _label(pal, 'DETAILS'),
        ],
        _nameEmoji(pal, _name, _emoji, hint: 'Goa trip, Diwali, wedding…'),
        _label(pal, 'Budget (${m.currency.trim()})'),
        SheetField(
          controller: _amount,
          hint: 'How much for it',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
        ),
        _label(pal, 'Color'),
        _Colors(p.color, (x) => setState(() => p.color = x)),
        _fr(
          pal,
          'Runs',
          _Chip(_periods.firstWhere((x) => x.$1 == p.period).$2, () async {
            final x = await pickOption<String>(context, 'Runs', _periods, p.period);
            if (x != null) setState(() => p.period = x);
          }),
        ),
        _fr(
          pal,
          p.period == 'custom' ? 'Starts' : 'From',
          _Chip(date(p.start), () async {
            final d = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(p.start));
            if (d != null) setState(() => p.start = d.millisecondsSinceEpoch);
          }),
        ),
        if (p.period == 'custom')
          _fr(
            pal,
            'Ends',
            _Chip(date(p.end), () async {
              final d = await pickDate(
                context,
                DateTime.fromMillisecondsSinceEpoch(p.end == 0 ? addDays(p.start, 6) : p.end),
              );
              if (d != null) setState(() => p.end = d.millisecondsSinceEpoch);
            }, onClear: p.end == 0 ? null : () => setState(() => p.end = 0)),
          ),
        _label(pal, 'What counts'),
        Center(
          child: Segmented<String>(
            options: const [('added', 'ONLY ONES I ADD'), ('all', 'ALL MATCHING')],
            value: p.mode,
            onChanged: (v) => setState(() => p.mode = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            p.mode == 'added'
                ? 'Pick this budget under “Trip or event” when you log a spend.'
                : 'Every spend in its dates counts, narrowed to the categories and accounts below (none picked = all).',
            style: inter(13, FontWeight.w500, height: 1.45, color: pal.label),
          ),
        ),
        if (p.mode == 'all') ...[
          _label(pal, 'Categories'),
          _toggles<String>(pal, [for (final c in m.spendCats) (c.id, '${c.emoji}  ${c.name}', c.color)], p.cats),
          if (m.accounts.isNotEmpty) ...[
            _label(pal, 'Accounts'),
            _toggles<String>(pal, [
              for (final a in m.liveAccounts) (a.id, '${kAcctEmoji[a.type]}  ${a.name}', a.color),
            ], p.accts),
          ],
        ],
        const SizedBox(height: 6),
        _fr(pal, 'Pin to Money tab', PillSwitch(value: p.pinned, onChanged: (v) => setState(() => p.pinned = v))),
        SheetBtn(
          existing ? 'Save' : 'Create budget',
          kind: existing ? BtnKind.plain : BtnKind.yellow,
          onTap: () {
            if (!_apply()) return;
            Navigator.pop(context);
            app.savePlan(p);
          },
        ),
        if (existing)
          SheetBtn(
            p.archived ? 'Bring back' : 'Archive',
            onTap: () {
              if (!_apply()) return;
              Navigator.pop(context);
              app.savePlan(p..archived = !p.archived);
            },
          ),
        if (existing)
          SheetBtn(
            'Delete budget',
            kind: BtnKind.red,
            onTap: () async {
              final ok = await ask<bool>(context, 'Delete ${p.name}?', 'Spends in it stay in your log.', const [
                AskBtn('Delete', true, BtnKind.red),
              ]);
              if (ok != true || !context.mounted) return;
              Navigator.pop(context);
              app.deletePlan(p.id);
            },
          ),
      ],
    );
  }
}
