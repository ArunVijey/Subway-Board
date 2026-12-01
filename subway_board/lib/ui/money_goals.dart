// Savings goals and loans (money lent or borrowed).
part of 'money_pages.dart';

void openGoalSheet(BuildContext context, Goal? g) => _sheet(context, _GoalSheet(g));

class _GoalSheet extends StatefulWidget {
  final Goal? g;
  const _GoalSheet(this.g);
  @override
  State<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends State<_GoalSheet> {
  late final AppState app = context.read<AppState>();
  late final Goal g = widget.g?.copy() ?? Goal(id: 'g${uid()}', name: '', color: kPaletteMoney[5]);
  late final _name = TextEditingController(text: g.name);
  late final _emoji = TextEditingController(text: g.emoji);
  late final _target = TextEditingController(text: g.target > 0 ? plainAmount(g.target) : '');
  late final _offset = TextEditingController(text: g.offset > 0 ? plainAmount(g.offset) : '');

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    _target.dispose();
    _offset.dispose();
    super.dispose();
  }

  bool _apply() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      app.showToast('Give it a name');
      return false;
    }
    g
      ..name = name
      ..emoji = _emoji.text.trim().isEmpty ? '🎯' : _emoji.text.trim()
      ..target = parseAmount(_target.text) ?? 0
      ..offset = parseAmount(_offset.text) ?? 0;
    return true;
  }

  Future<void> _move(bool into) async {
    final r = await _askAmount(
      context,
      title: into ? 'Add to ${g.name}' : 'Take from ${g.name}',
      cta: into ? 'Add' : 'Take out',
      acct: app.s.money.newAcct,
      acctLabel: into ? 'From account' : 'Back into',
    );
    if (r == null || !mounted) return;
    final (v, acct, at, note) = r;
    app.saveTxn(
      Txn(
        id: uid(),
        title: '',
        note: note,
        cat: app.s.money.fallbackCat,
        at: at,
        amount: v,
        type: into ? 'save' : 'unsave',
        acct: acct,
        goal: g.id,
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final existing = widget.g != null;
    final m = app.s.money;
    final saved = existing ? goalAmount(m, g) : 0;
    final per = existing ? perMonthToGoal(m, g, nowMs()) : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(existing ? g.name : 'New goal'),
        if (existing) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                app.cash(saved),
                style: cond(
                  48,
                  FontWeight.w800,
                  height: 1,
                  color: pal.ink,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (g.target > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 4),
                  child: Text('of ${app.cash(g.target)}', style: cond(22, FontWeight.w700, color: pal.label)),
                ),
            ],
          ),
          if (g.target > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: MoneyBar(frac: saved / g.target, color: hexColor(g.color), height: 8),
            ),
          if (per > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Put aside ${app.cash(per)} a month to reach it by ${monthDay(g.end)}.',
                style: inter(14, FontWeight.w600, color: pal.label),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: SheetBtn('Add money', kind: BtnKind.yellow, onTap: () => _move(true)),
              ),
              const SizedBox(width: 10),
              Expanded(child: SheetBtn('Take out', onTap: saved > 0 ? () => _move(false) : null)),
            ],
          ),
          if (goalTxns(m, g).isNotEmpty) ...[
            _label(pal, 'HISTORY'),
            for (final t in goalTxns(m, g).take(8)) _MiniTxn(t),
          ],
          _label(pal, 'DETAILS'),
        ],
        _nameEmoji(pal, _name, _emoji, hint: 'Laptop, trip, emergency fund…'),
        _label(pal, 'Color'),
        _Colors(g.color, (x) => setState(() => g.color = x)),
        _label(pal, 'Target (${m.currency.trim()})'),
        SheetField(
          controller: _target,
          hint: 'How much you need',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
        ),
        _fr(
          pal,
          'Target date',
          _Chip(
            g.end == 0 ? 'None' : '${monthDay(g.end)}, ${DateTime.fromMillisecondsSinceEpoch(g.end).year}',
            () async {
              final d = await pickDate(
                context,
                DateTime.fromMillisecondsSinceEpoch(g.end == 0 ? addMonths(nowMs(), 6) : g.end),
              );
              if (d != null) setState(() => g.end = d.millisecondsSinceEpoch);
            },
            onClear: g.end == 0 ? null : () => setState(() => g.end = 0),
          ),
        ),
        _label(pal, 'Already saved before tracking here'),
        SheetField(controller: _offset, hint: '0', keyboard: const TextInputType.numberWithOptions(decimal: true)),
        SheetBtn(
          existing ? 'Save' : 'Create goal',
          kind: existing ? BtnKind.plain : BtnKind.yellow,
          onTap: () {
            if (!_apply()) return;
            Navigator.pop(context);
            app.saveGoal(g);
          },
        ),
        if (existing)
          SheetBtn(
            g.archived ? 'Bring back' : 'Mark done',
            onTap: () {
              if (!_apply()) return;
              Navigator.pop(context);
              app.saveGoal(g..archived = !g.archived);
            },
          ),
        if (existing)
          SheetBtn(
            'Delete goal',
            kind: BtnKind.red,
            onTap: () async {
              final ok = await ask<bool>(
                context,
                'Delete ${g.name}?',
                'Its history goes too. Money put into it counts as back in its account.',
                const [AskBtn('Delete', true, BtnKind.red)],
              );
              if (ok != true || !context.mounted) return;
              Navigator.pop(context);
              app.deleteGoal(g.id);
            },
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Loans

void openLoanSheet(BuildContext context, Goal? g) => _sheet(context, _LoanSheet(g));

class _LoanSheet extends StatefulWidget {
  final Goal? g;
  const _LoanSheet(this.g);
  @override
  State<_LoanSheet> createState() => _LoanSheetState();
}

class _LoanSheetState extends State<_LoanSheet> {
  late final AppState app = context.read<AppState>();
  late final Goal g =
      widget.g?.copy() ?? Goal(id: 'l${uid()}', name: '', emoji: '🤝', color: kPaletteMoney[0], kind: 'lent');
  late final _name = TextEditingController(text: g.name);
  late final _emoji = TextEditingController(text: g.emoji);
  final _amount = TextEditingController();
  late String _acct = app.s.money.newAcct;
  int _at = nowMs();

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    _amount.dispose();
    super.dispose();
  }

  bool get _lent => g.kind == 'lent';

  Future<void> _move(bool repay) async {
    final r = await _askAmount(
      context,
      title: repay ? (_lent ? '${g.name} paid back' : 'You paid back') : (_lent ? 'Lend more' : 'Borrow more'),
      cta: repay ? 'Record repayment' : (_lent ? 'Record' : 'Record'),
      acct: app.s.money.newAcct,
      acctLabel: (repay == _lent) ? 'Into' : 'From',
    );
    if (r == null || !mounted) return;
    final (v, acct, at, note) = r;
    app.saveTxn(
      Txn(
        id: uid(),
        title: '',
        note: note,
        cat: app.s.money.fallbackCat,
        at: at,
        amount: v,
        type: repay ? 'repay' : g.kind,
        acct: acct,
        goal: g.id,
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final existing = widget.g != null;
    final left = existing ? goalAmount(m, g) : 0, total = existing ? loanTotal(m, g) : 0;
    final dt = DateTime.fromMillisecondsSinceEpoch(_at);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(existing ? g.name : 'New loan'),
        if (!existing)
          Center(
            child: Segmented<String>(
              options: const [('lent', 'I LENT'), ('borrowed', 'I BORROWED')],
              value: g.kind,
              onChanged: (v) => setState(() {
                g.kind = v;
                if (_emoji.text == '🤝' || _emoji.text == '🏦') _emoji.text = v == 'lent' ? '🤝' : '🏦';
              }),
            ),
          ),
        if (existing) ...[
          Text(
            left <= 0 ? 'SETTLED' : (_lent ? '${g.name.toUpperCase()} OWES YOU' : 'YOU OWE'),
            style: cond(13, FontWeight.w800, ls: .1, color: pal.label),
          ),
          Text(
            app.cash(math.max(0, left)),
            style: cond(
              48,
              FontWeight.w800,
              height: 1,
              color: left <= 0 ? pal.green : pal.ink,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (total > 0) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: MoneyBar(frac: (total - left) / total, color: hexColor(g.color), height: 8),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${app.cash(math.max(0, total - left))} of ${app.cash(total)} back',
                style: inter(13, FontWeight.w600, color: pal.label),
              ),
            ),
          ],
          Row(
            children: [
              Expanded(
                child: SheetBtn('Repayment', kind: BtnKind.yellow, onTap: left > 0 ? () => _move(true) : null),
              ),
              const SizedBox(width: 10),
              Expanded(child: SheetBtn(_lent ? 'Lend more' : 'Borrow more', onTap: () => _move(false))),
            ],
          ),
          if (goalTxns(m, g).isNotEmpty) ...[
            _label(pal, 'HISTORY'),
            for (final t in goalTxns(m, g).take(10)) _MiniTxn(t),
          ],
          _label(pal, 'DETAILS'),
        ],
        _nameEmoji(
          pal,
          _name,
          _emoji,
          nameLabel: _lent ? 'Who has it' : 'Who from (or what for)',
          hint: _lent ? 'Sam' : 'Bike loan, Dad…',
        ),
        if (!existing) ...[
          _label(pal, 'Amount'),
          _AmountField(_amount),
          if (m.accounts.isNotEmpty)
            _fr(
              pal,
              _lent ? 'From account' : 'Into account',
              _Chip(_acctLabel(m, _acct), () async {
                final x = await _pickAcct(context, 'Account', _acct);
                if (x != null) setState(() => _acct = x);
              }),
            ),
          _fr(
            pal,
            'When',
            _Chip(dueLabel(dstr(_at), nowMs()), () async {
              final d = await pickDate(context, dt);
              if (d != null) {
                setState(() => _at = DateTime(d.year, d.month, d.day, dt.hour, dt.minute).millisecondsSinceEpoch);
              }
            }),
          ),
        ],
        _label(pal, 'Color'),
        _Colors(g.color, (x) => setState(() => g.color = x)),
        _fr(
          pal,
          'Due',
          _Chip(
            g.end == 0 ? 'No date' : '${monthDay(g.end)}, ${DateTime.fromMillisecondsSinceEpoch(g.end).year}',
            () async {
              final d = await pickDate(
                context,
                DateTime.fromMillisecondsSinceEpoch(g.end == 0 ? addMonths(nowMs(), 1) : g.end),
              );
              if (d != null) setState(() => g.end = d.millisecondsSinceEpoch);
            },
            onClear: g.end == 0 ? null : () => setState(() => g.end = 0),
          ),
        ),
        _fr(
          pal,
          'Long-term',
          PillSwitch(value: g.longTerm, onChanged: (v) => setState(() => g.longTerm = v)),
          hint: 'An EMI or loan that runs for months',
        ),
        SheetBtn(
          existing ? 'Save' : 'Add loan',
          kind: existing ? BtnKind.plain : BtnKind.yellow,
          onTap: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              app.showToast(_lent ? 'Who did you lend it to?' : 'Who did you borrow from?');
              return;
            }
            g
              ..name = name
              ..emoji = _emoji.text.trim().isEmpty ? (_lent ? '🤝' : '🏦') : _emoji.text.trim();
            if (existing) {
              Navigator.pop(context);
              app.saveGoal(g);
              return;
            }
            final v = parseAmount(_amount.text);
            if (v == null || v <= 0) {
              app.showToast('Enter an amount');
              return;
            }
            Navigator.pop(context);
            g.start = _at;
            app.saveGoal(
              g,
              first: Txn(
                id: uid(),
                title: '',
                cat: m.fallbackCat,
                at: _at,
                amount: v,
                type: g.kind,
                acct: _acct,
                goal: g.id,
              ),
            );
          },
        ),
        if (existing)
          SheetBtn(
            g.archived ? 'Reopen' : 'Mark settled',
            onTap: () {
              Navigator.pop(context);
              app.saveGoal(g..archived = !g.archived);
            },
          ),
        if (existing)
          SheetBtn(
            'Delete loan',
            kind: BtnKind.red,
            onTap: () async {
              final ok = await ask<bool>(
                context,
                'Delete ${g.name}?',
                'Its history goes too, and account balances change back.',
                const [AskBtn('Delete', true, BtnKind.red)],
              );
              if (ok != true || !context.mounted) return;
              Navigator.pop(context);
              app.deleteGoal(g.id);
            },
          ),
      ],
    );
  }
}
