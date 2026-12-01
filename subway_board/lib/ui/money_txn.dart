// One transaction: the row and the editor sheet.
part of 'money.dart';

class TxnRow extends StatelessWidget {
  final Txn txn;

  /// Show the date instead of just the time (lists that span days).
  final bool showDate;
  const TxnRow({super.key, required this.txn, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final t = txn;
    final cat = m.catOf(t.cat);
    final acct = m.acctOf(t.acct), to = m.acctOf(t.to);
    final goal = m.goalOf(t.goal);
    final plan = m.planOf(t.plan);

    final Widget lead = switch (t.type) {
      'transfer' => const EmojiBadge('⇄', '#71717a', size: 38),
      'adjust' => const EmojiBadge('⚖️', '#71717a', size: 38),
      'save' ||
      'unsave' ||
      'lent' ||
      'borrowed' ||
      'repay' => EmojiBadge(goal?.emoji ?? '🎯', goal?.color ?? '#71717a', size: 38),
      _ => CatBadge(cat, size: 38),
    };
    final kind = switch (t.type) {
      'transfer' => '${acct?.name ?? 'Outside'} → ${to?.name ?? 'Outside'}',
      'adjust' => 'Balance update',
      'save' => 'Into ${goal?.name ?? 'goal'}',
      'unsave' => 'Out of ${goal?.name ?? 'goal'}',
      'lent' => 'Lent · ${goal?.name ?? ''}',
      'borrowed' => 'Borrowed · ${goal?.name ?? ''}',
      'repay' => goal?.kind == 'borrowed' ? 'Repaid · ${goal?.name ?? ''}' : 'Paid back · ${goal?.name ?? ''}',
      'refund' => 'Refund · ${cat.name}',
      _ => cat.name,
    };
    final meta = [
      kind,
      if (acct != null && t.type != 'transfer') acct.name,
      showDate ? '${monthDay(t.at)}, ${fmtT(t.at, use24h: app.use24h)}' : fmtT(t.at, use24h: app.use24h),
      if (plan != null) '${plan.emoji} ${plan.name}',
      if (t.task != null) 'bill',
      for (final g in t.tags) '#$g',
      if (t.note.isNotEmpty) t.note,
    ].join('  ·  ');
    final title = t.title.isNotEmpty
        ? t.title
        : switch (t.type) {
            'transfer' => 'Transfer',
            'adjust' => 'Balance update',
            'save' || 'unsave' || 'lent' || 'borrowed' || 'repay' => goal?.name ?? 'Goal',
            _ => cat.name,
          };

    final plus = t.type == 'income' || t.type == 'refund';
    final neutral = t.isMove;
    // Moves show which way the money went for the account: back in gets a +.
    final back = t.type == 'unsave' || t.type == 'borrowed' || (t.type == 'repay' && goal?.kind != 'borrowed');
    final amountText = t.type == 'adjust' || plus || back ? app.cash(t.amount, sign: true) : app.cash(t.amount);
    final amountColor = plus ? pal.green : (neutral ? pal.sub : pal.text);

    return Semantics(
      button: true,
      label: '$title, $amountText${t.review ? ', to review' : ''}',
      excludeSemantics: true,
      child: Pressable(
        scale: .985,
        onTap: () => openTxnSheet(context, t),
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
                        if (t.review)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 7),
                            decoration: BoxDecoration(color: pal.accentInk, shape: BoxShape.circle),
                          ),
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: cond(22, FontWeight.w700, height: 1.1, color: t.excluded ? pal.sub : pal.text)
                                .copyWith(
                                  decoration: t.excluded ? TextDecoration.lineThrough : null,
                                  decorationColor: pal.sub,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(13, FontWeight.w600, color: pal.sub),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                amountText,
                style: cond(
                  25,
                  FontWeight.w800,
                  color: amountColor,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Transaction editor.

void openTxnSheet(
  BuildContext context,
  Txn? txn, {
  String? title,
  int? amount,
  String? cat,
  bool income = false,
  int? at,
  String? type,
  String? acct,
  String? to,
  String? plan,
  String note = '',
}) {
  final app = context.read<AppState>();
  final m = app.s.money;
  final ty = type ?? (income ? 'income' : 'spend');
  final initAcct = (ty == 'spend' || ty == 'refund') ? app.effectiveSpendAcct : m.newAcct;
  final t =
      txn?.copy() ??
      Txn(
        id: uid(),
        title: title ?? '',
        cat: cat ?? (ty == 'income' ? (matchMCat(m, title ?? '', income: true) ?? m.fallbackIncome) : m.fallbackCat),
        at: at ?? nowMs(),
        amount: amount ?? 0,
        type: ty,
        acct: acct ?? initAcct,
        to: to ?? '',
        plan: plan ?? '',
        note: note,
      );
  showSheet<void>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _TxnSheet(t, isNew: txn == null, acctPreset: acct != null),
    ),
  );
}

class _TxnSheet extends StatefulWidget {
  final Txn t;
  final bool isNew;
  final bool acctPreset;
  const _TxnSheet(this.t, {required this.isNew, this.acctPreset = false});
  @override
  State<_TxnSheet> createState() => _TxnSheetState();
}

class _TxnSheetState extends State<_TxnSheet> {
  late final AppState app = context.read<AppState>();
  late Txn t = widget.t;
  late bool isNew = widget.isNew;
  late final _amount = TextEditingController(text: t.amount != 0 ? plainAmount(t.amount.abs()) : '');
  late final _title = TextEditingController(text: t.title);
  late final _note = TextEditingController(text: t.note);
  late final _tags = TextEditingController(text: t.tags.join(', '));
  late bool _neg = t.type == 'adjust' && t.amount < 0;
  bool _catTouched = false;
  bool _acctTouched = false;
  int _added = 0;

  // Your history, for the category (and account) a title usually gets.
  late final TitleMemory _memSpend = TitleMemory(app.s.money);
  late final TitleMemory _memIncome = TitleMemory(app.s.money, income: true);
  TitleMemory get _mem => t.income ? _memIncome : _memSpend;

  static const _main = {'spend', 'refund', 'income', 'transfer'};

  @override
  void initState() {
    super.initState();
    _catTouched = !isNew;
    _acctTouched = !isNew || widget.acctPreset;
    _title.addListener(() {
      if (!(t.isSpend || t.income)) return;
      final g = _mem.guess(_title.text);
      final c = _catTouched || g.why == CatWhy.fallback ? null : g.cat;
      final a = _acctTouched || _title.text.trim().isEmpty
          ? null
          : _mem.acctFor(_title.text, c ?? t.cat, fallbackAcct: t.isSpend ? app.defaultSpendAcct : null);
      if ((c != null && c != t.cat) || (a != null && a != t.acct)) {
        setState(() {
          if (c != null) t.cat = c;
          if (a != null && t.type != 'transfer') t.acct = a;
        });
      }
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _title.dispose();
    _note.dispose();
    _tags.dispose();
    super.dispose();
  }

  void _setType(String ty) {
    final m = app.s.money;
    setState(() {
      t.type = ty;
      if (ty == 'income' && !m.catOf(t.cat).income) t.cat = matchMCat(m, _title.text, income: true) ?? m.fallbackIncome;
      if ((ty == 'spend' || ty == 'refund') && m.catOf(t.cat).income) {
        t.cat = matchMCat(m, _title.text) ?? m.fallbackCat;
      }
      if (!_acctTouched && _title.text.trim().isEmpty) {
        if (ty == 'spend' || ty == 'refund') t.acct = app.effectiveSpendAcct;
        if (ty == 'income') t.acct = m.newAcct;
      }
      if (ty == 'transfer') {
        final live = m.liveAccounts.toList();
        if (t.acct.isEmpty && live.isNotEmpty) t.acct = live.first.id;
        if (t.to.isEmpty || t.to == t.acct) t.to = live.where((a) => a.id != t.acct).firstOrNull?.id ?? '';
      }
    });
  }

  /// Reads the form into [t]; null with a toast when something's missing.
  Txn? _read() {
    final a = parseAmount(_amount.text);
    if (a == null || a <= 0) {
      app.showToast('Enter an amount');
      return null;
    }
    if (t.type == 'transfer') {
      if (t.acct.isEmpty && t.to.isEmpty) {
        app.showToast('Pick the accounts');
        return null;
      }
      if (t.acct == t.to) {
        app.showToast('Pick two different accounts');
        return null;
      }
    }
    return t
      ..amount = t.type == 'adjust' && _neg ? -a : a
      ..title = _title.text.trim()
      ..note = _note.text.trim()
      ..tags = {
        for (final g in _tags.text.split(RegExp(r'[,\s]+')))
          if (g.trim().isNotEmpty) g.trim().replaceFirst(RegExp('^#'), '').toLowerCase(),
      }.toList();
  }

  void _save({bool reviewed = false}) {
    final x = _read();
    if (x == null) return;
    if (reviewed) x.review = false;
    Navigator.pop(context);
    app.saveTxn(x);
  }

  /// Saves and starts a fresh entry with the same kind, account and day.
  void _saveAndNew() {
    final x = _read();
    if (x == null) return;
    app.saveTxn(x);
    setState(() {
      _added++;
      t = Txn(
        id: uid(),
        title: '',
        cat: x.isSpend ? app.s.money.fallbackCat : x.cat,
        at: x.at,
        amount: 0,
        type: x.type,
        acct: x.acct,
        to: x.to,
        plan: x.plan,
        tags: List.of(x.tags),
      );
      isNew = true;
      _catTouched = false;
      _acctTouched = true; // keep the account the last one used
      _amount.clear();
      _title.clear();
      _note.clear();
    });
  }

  Future<void> _pickAcct({required bool dest}) async {
    final m = app.s.money;
    final cur = dest ? t.to : t.acct;
    final opts = <(String, String)>[
      for (final a in m.accounts)
        if (!a.archived || a.id == cur) (a.id, '${kAcctEmoji[a.type]}  ${a.name}'),
      ('', t.type == 'transfer' ? 'Outside (not tracked)' : 'No account'),
    ];
    final x = await pickOption<String>(context, dest ? 'To' : (t.type == 'transfer' ? 'From' : 'Account'), opts, cur);
    if (x == null) return;
    if (!dest) _acctTouched = true;
    setState(() => dest ? t.to = x : t.acct = x);
  }

  Future<void> _pickPlan() async {
    final m = app.s.money;
    final opts = <(String, String)>[
      for (final p in m.plans)
        if ((!p.archived && p.mode == 'added') || p.id == t.plan) (p.id, '${p.emoji}  ${p.name}'),
      ('', 'None'),
    ];
    final x = await pickOption<String>(context, 'Trip or event', opts, t.plan);
    if (x != null) setState(() => t.plan = x);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final dt = DateTime.fromMillisecondsSinceEpoch(t.at);
    final main = _main.contains(t.type);
    final hasAccts = m.accounts.isNotEmpty;
    final canTransfer = m.liveAccounts.length >= 2 || t.type == 'transfer';
    final green = t.type == 'income' || t.type == 'refund';

    Widget chip(String text, VoidCallback onTap) => Pressable(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .55),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(8)),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: inter(15, FontWeight.w500, color: pal.ink),
        ),
      ),
    );
    Widget fr(String label, Widget control) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: inter(16, FontWeight.w500, color: pal.rowLabel)),
          ),
          control,
        ],
      ),
    );
    String acctName(String id, {String none = 'None'}) {
      final a = m.acctOf(id);
      return a == null ? none : '${kAcctEmoji[a.type]}  ${a.name}';
    }

    final head = switch (t.type) {
      'adjust' => 'Balance update',
      'save' => 'Into goal',
      'unsave' => 'Out of goal',
      'lent' => 'Money lent',
      'borrowed' => 'Money borrowed',
      'repay' => 'Repayment',
      'transfer' => isNew ? 'Log transfer' : 'Transfer',
      'income' => isNew ? 'Log income' : 'Income',
      'refund' => isNew ? 'Log refund' : 'Refund',
      _ => isNew ? 'Log spend' : 'Spend',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(_added > 0 ? '$head · ${_added + 1}' : head),
        if (main)
          Center(
            child: Segmented<String>(
              options: [('spend', 'SPEND'), ('income', 'INCOME'), if (canTransfer) ('transfer', 'TRANSFER')],
              value: t.type == 'refund' ? 'spend' : t.type,
              onChanged: _setType,
              tone: t.type == 'income' ? SegmentedTone.positive : SegmentedTone.neutral,
            ),
          ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            if (t.type == 'adjust')
              Pressable(
                onTap: () => setState(() => _neg = !_neg),
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(_neg ? '−' : '+', style: cond(44, FontWeight.w800, color: _neg ? pal.red : pal.green)),
                ),
              ),
            Text(m.currency.trim(), style: cond(44, FontWeight.w800, color: pal.label)),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _amount,
                autofocus: isNew && t.amount == 0,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: cond(
                  52,
                  FontWeight.w800,
                  color: green ? pal.green : pal.ink,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                cursorColor: kYellow,
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: cond(52, FontWeight.w800, color: pal.placeholder),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
            if (t.type == 'spend' || t.type == 'refund')
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Semantics(
                  toggled: t.type == 'refund',
                  label: 'Refund',
                  child: Pressable(
                    onTap: () => setState(() => t.type = t.type == 'refund' ? 'spend' : 'refund'),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 11),
                      decoration: BoxDecoration(
                        color: t.type == 'refund' ? pal.green : pal.field,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'REFUND',
                        style: cond(
                          13,
                          FontWeight.w800,
                          ls: .08,
                          color: t.type == 'refund' ? onColor(pal.green) : pal.label,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        SheetField(
          controller: _title,
          hint: switch (t.type) {
            'income' => 'From (salary, refund…)',
            'refund' => 'What came back? (Amazon return…)',
            'transfer' => 'What for? (card bill, savings…)',
            _ => 'What for? (lunch, metro…)',
          },
        ),
        if (t.isSpend || t.income) ...[
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text('CATEGORY', style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
          ),
          CatStrip(
            cats: stripOrder(m, income: t.income, selected: t.cat, recent: _mem.recentCats),
            selected: t.cat,
            onPick: (id) {
              tick();
              setState(() {
                t.cat = id;
                _catTouched = true;
              });
            },
            onAll: () async {
              final x = await pickMoneyCat(context, income: t.income, current: t.cat, recent: _mem.recentCats);
              if (x != null && mounted) {
                setState(() {
                  t.cat = x;
                  _catTouched = true;
                });
              }
            },
          ),
        ],
        const SizedBox(height: 8),
        if (t.type == 'transfer') ...[
          fr('From', chip(acctName(t.acct, none: 'Outside'), () => _pickAcct(dest: false))),
          fr('To', chip(acctName(t.to, none: 'Outside'), () => _pickAcct(dest: true))),
        ] else if (hasAccts)
          fr(t.income || t.type == 'refund' ? 'Into' : 'Account', chip(acctName(t.acct), () => _pickAcct(dest: false))),
        fr(
          'When',
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              chip(dueLabel(dstr(t.at), nowMs()), () async {
                final d = await pickDate(context, dt);
                if (d != null) {
                  setState(() => t.at = DateTime(d.year, d.month, d.day, dt.hour, dt.minute).millisecondsSinceEpoch);
                }
              }),
              const SizedBox(width: 8),
              chip(fmtT(t.at, use24h: app.use24h), () async {
                final x = await pickTime(context, TimeOfDay(hour: dt.hour, minute: dt.minute));
                if (x != null) {
                  setState(() => t.at = DateTime(dt.year, dt.month, dt.day, x.hour, x.minute).millisecondsSinceEpoch);
                }
              }),
            ],
          ),
        ),
        if (t.isSpend && m.plans.any((p) => (!p.archived && p.mode == 'added') || p.id == t.plan))
          fr(
            'Trip or event',
            chip(
              m.planOf(t.plan) == null ? 'None' : '${m.planOf(t.plan)!.emoji}  ${m.planOf(t.plan)!.name}',
              _pickPlan,
            ),
          ),
        if (t.isSpend || t.income)
          fr('Leave out of budgets', PillSwitch(value: t.excluded, onChanged: (v) => setState(() => t.excluded = v))),
        const SizedBox(height: 10),
        SheetField(controller: _tags, hint: 'Tags (trip, work…)'),
        const SizedBox(height: 10),
        SheetField(controller: _note, hint: 'Note'),
        if (t.review) ...[
          SheetBtn('Mark reviewed', kind: BtnKind.yellow, onTap: () => _save(reviewed: true)),
          SheetBtn('Save, keep in review', onTap: _save),
        ] else
          SheetBtn(isNew ? head : 'Save', kind: BtnKind.yellow, onTap: _save),
        if (isNew && main) SheetBtn('Save & new', onTap: _saveAndNew),
        if (!isNew)
          SheetBtn(
            'Delete',
            kind: BtnKind.red,
            onTap: () {
              Navigator.pop(context);
              app.deleteTxn(t.id);
            },
          ),
      ],
    );
  }
}
