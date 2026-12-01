// Accounts: the list, one account's sheet, and the big balance stat.
part of 'money_pages.dart';

void openAccountsList(BuildContext context) => _sheet(context, const _AccountsList());

class _AccountsList extends StatelessWidget {
  const _AccountsList();
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final now = nowMs();
    final startDay = app.budgetStartDay;
    final nw = netWorthSummary(
      m,
      month0: cycleMonth(now, startDay: startDay),
      now: now,
      startDay: startDay,
    );
    final bal = nw.bal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Accounts'),
        Row(
          children: [
            Expanded(child: _BigStat('NET WORTH', app.cash(nw.net), pal.ink)),
            Expanded(child: _BigStat('ASSETS', app.cash(nw.assets), pal.green)),
            Expanded(child: _BigStat('DEBTS', app.cash(-nw.debts), nw.debts < 0 ? pal.red : pal.label)),
          ],
        ),
        const SizedBox(height: 10),
        if (m.accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'No accounts yet. Add your bank accounts, cards and cash to track balances.',
              style: inter(14, FontWeight.w500, height: 1.45, color: pal.label),
            ),
          ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: m.accounts.length,
          onReorderStart: (_) => buzz(),
          onReorderItem: app.moveAccount,
          proxyDecorator: (child, _, _) =>
              Material(color: pal.panel, elevation: 6, borderRadius: BorderRadius.circular(10), child: child),
          itemBuilder: (context, i) {
            final a = m.accounts[i];
            final b = bal[a.id] ?? 0;
            return DecoratedBox(
              key: ValueKey(a.id),
              decoration: BoxDecoration(
                color: pal.panel,
                border: Border(bottom: BorderSide(color: pal.panelRule)),
              ),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: Semantics(
                      label: 'Drag to reorder ${a.name}',
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 14, 10, 14),
                        child: Icon(Icons.drag_indicator, size: 22, color: pal.placeholder),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Pressable(
                      scale: .98,
                      onTap: () => openAccountSheet(context, a),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Opacity(
                              opacity: a.archived ? kFadedOpacity : 1,
                              child: EmojiBadge(kAcctEmoji[a.type]!, a.color, size: 34),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    a.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: inter(16, FontWeight.w600, color: a.archived ? pal.label : pal.ink),
                                  ),
                                  Text(
                                    [
                                      kAcctTypes[a.type]!,
                                      if (m.defaultAcct == a.id) 'default',
                                      if (a.archived) 'hidden',
                                    ].join(' · '),
                                    style: inter(12, FontWeight.w600, color: pal.label),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              app.cash(b),
                              style: cond(
                                20,
                                FontWeight.w800,
                                color: b < 0 ? pal.red : pal.ink,
                              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (m.accounts.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Drag the handle to reorder.', style: inter(12, FontWeight.w500, color: pal.label)),
          ),
        SheetBtn('Add account', kind: BtnKind.yellow, onTap: () => openAccountSheet(context, null)),
      ],
    );
  }
}

class _BigStat extends StatelessWidget {
  final String label, value;
  final Color color;
  const _BigStat(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: cond(12, FontWeight.w800, ls: .1, color: pal.label)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: cond(24, FontWeight.w800, color: color).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}

void openAccountSheet(BuildContext context, Account? a) => _sheet(context, _AccountSheet(a));

class _AccountSheet extends StatefulWidget {
  final Account? a;
  const _AccountSheet(this.a);
  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late final AppState app = context.read<AppState>();
  late final Account a =
      widget.a?.copy() ??
      Account(
        id: 'a${uid()}',
        name: '',
        color: kPaletteMoney.firstWhere(
          (x) => !app.s.money.accounts.any((y) => y.color == x),
          orElse: () => kPaletteMoney[1],
        ),
      );
  late final _name = TextEditingController(text: a.name);
  // New accounts: today's balance. Existing ones: the opening balance (before any entries).
  late final _bal = TextEditingController(
    text: widget.a == null ? '' : (a.opening == 0 ? '' : (a.opening < 0 ? '-' : '') + plainAmount(a.opening.abs())),
  );
  late bool _default = app.s.money.defaultAcct == a.id || (widget.a == null && app.s.money.newAcct.isEmpty);

  @override
  void dispose() {
    _name.dispose();
    _bal.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      app.showToast('Give it a name');
      return;
    }
    final v = _bal.text.trim().isEmpty ? 0 : _signed(_bal.text);
    if (v == null) {
      app.showToast('Enter the balance as a number');
      return;
    }
    // A card's balance is what you owe: typing 5,000 means −5,000.
    final opening = widget.a == null && a.debt ? -v.abs() : v;
    Navigator.pop(context);
    app.saveAccount(
      a
        ..name = name
        ..opening = opening,
    );
    if (_default) {
      app.setDefaultAcct(a.id);
    } else if (app.s.money.defaultAcct == a.id) {
      app.setDefaultAcct('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final existing = widget.a != null;
    final bal = existing ? (app.balancesNow()[a.id] ?? 0) : 0;
    final recent = existing
        ? (m.txns.where((t) => t.acct == a.id || t.to == a.id).toList()..sort((x, y) => y.at.compareTo(x.at)))
        : <Txn>[];
    final now = nowMs();
    final startDay = app.budgetStartDay;
    final (cycleFrom, _) = cycleRange(cycleMonth(now, startDay: startDay), startDay: startDay);
    final monthChange = existing ? acctChange(m, a.id, cycleFrom, asOfDayEnd(now)) : 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(existing ? a.name : 'New account'),
        if (existing) ...[
          Text(a.debt && bal < 0 ? 'OWED' : 'BALANCE', style: cond(13, FontWeight.w800, ls: .1, color: pal.label)),
          Text(
            app.cash(a.debt && bal < 0 ? -bal : bal),
            style: cond(
              48,
              FontWeight.w800,
              height: 1,
              color: bal < 0 && !a.debt ? pal.red : pal.ink,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (monthChange != 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${app.cash(monthChange, sign: true)} this ${startDay > 1 ? 'cycle' : 'month'}',
                style: inter(13, FontWeight.w600, color: monthChange > 0 ? pal.green : pal.red),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: SheetBtn(
                  'Update balance',
                  onTap: () async {
                    final ctl = TextEditingController(text: (bal < 0 ? '-' : '') + plainAmount(bal.abs()));
                    final v = await showSheet<int>(context, (ctx) {
                      final p = Pal.of(ctx);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SheetHead('Update balance'),
                          Text(
                            'What does ${a.name} show right now? The difference is logged as a balance update${a.debt ? ' (use − for money owed)' : ''}.',
                            style: inter(14, FontWeight.w500, height: 1.5, color: p.label),
                          ),
                          const SizedBox(height: 10),
                          ChangeNotifierProvider.value(value: app, child: _AmountField(ctl, autofocus: true)),
                          SheetBtn(
                            'Update',
                            kind: BtnKind.yellow,
                            onTap: () {
                              final x = _signed(ctl.text);
                              if (x == null) return;
                              Navigator.pop(ctx, x);
                            },
                          ),
                        ],
                      );
                    });
                    ctl.dispose();
                    if (v != null) app.updateBalance(a.id, v);
                    if (mounted) setState(() {});
                  },
                ),
              ),
              const SizedBox(width: 10),
              if (m.liveAccounts.length >= 2)
                Expanded(
                  child: SheetBtn(
                    'Transfer',
                    onTap: () {
                      Navigator.pop(context);
                      openTxnSheet(context, null, type: 'transfer', acct: a.id);
                    },
                  ),
                ),
            ],
          ),
          if (recent.isNotEmpty) ...[
            _label(pal, 'RECENT'),
            for (final t in recent.take(6)) _MiniTxn(t),
            if (recent.length > 6)
              Pressable(
                onTap: () => openTxnList(context, acct: a.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'SEE ALL ${recent.length}',
                    style: cond(15, FontWeight.w800, ls: .08, color: pal.accentInk),
                  ),
                ),
              ),
          ],
          _label(pal, 'DETAILS'),
        ],
        SheetField(controller: _name, hint: 'Name (HDFC, Cash, Amex…)', maxLength: 28),
        _label(pal, 'Type'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in kAcctTypes.entries)
              Pressable(
                onTap: () => setState(() => a.type = e.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                  decoration: BoxDecoration(
                    color: a.type == e.key ? pal.onBg : pal.field,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${kAcctEmoji[e.key]}  ${e.value}',
                    style: inter(14, FontWeight.w700, color: a.type == e.key ? pal.onFg : pal.ink),
                  ),
                ),
              ),
          ],
        ),
        _label(pal, 'Color'),
        _Colors(a.color, (x) => setState(() => a.color = x)),
        _label(
          pal,
          existing ? 'Opening balance (before the first entry)' : (a.debt ? 'Amount owed now' : 'Balance now'),
        ),
        SheetField(
          controller: _bal,
          hint: '0',
          keyboard: const TextInputType.numberWithOptions(decimal: true, signed: true),
        ),
        _fr(
          pal,
          'Default for new entries',
          PillSwitch(value: _default, onChanged: (v) => setState(() => _default = v)),
        ),
        if (existing)
          _fr(
            pal,
            'Hide',
            PillSwitch(value: a.archived, onChanged: (v) => setState(() => a.archived = v)),
            hint: 'Keeps its history; leaves net worth',
          ),
        SheetBtn(existing ? 'Save' : 'Add account', kind: BtnKind.yellow, onTap: _save),
        if (existing)
          SheetBtn(
            'Delete account',
            kind: BtnKind.red,
            onTap: () async {
              final n = m.txns.where((t) => t.acct == a.id || t.to == a.id).length;
              final ok = await ask<bool>(
                context,
                'Delete ${a.name}?',
                n > 0
                    ? 'Its $n entries stay in your spending but won’t belong to any account. Hiding it keeps everything instead.'
                    : '',
                const [AskBtn('Delete', true, BtnKind.red)],
              );
              if (ok != true || !context.mounted) return;
              Navigator.pop(context);
              app.deleteAccount(a.id);
            },
          ),
      ],
    );
  }
}
