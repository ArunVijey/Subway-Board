// One transaction: the row and the editor sheet.
part of 'money.dart';

/// How one entry reads, shared by the Money tab's [TxnRow] and Today's week
/// cards: its badge, title, kind line, signed amount, colour and spoken label.
class TxnLook {
  final Txn txn;
  final MCat cat;
  final Account? acct, to;
  final Goal? goal;

  TxnLook(this.txn, Money m)
    : cat = m.catOf(txn.cat),
      acct = m.acctOf(txn.acct),
      to = m.acctOf(txn.to),
      goal = m.goalOf(txn.goal);

  String get _goalName => goal?.name ?? '';

  /// The title, or what kind of entry it is when it has none.
  String get title => txn.title.isNotEmpty
      ? txn.title
      : switch (txn.type) {
          'transfer' => 'Transfer',
          'adjust' => 'Balance update',
          'save' || 'unsave' || 'lent' || 'borrowed' || 'repay' => goal?.name ?? 'Goal',
          _ => cat.name,
        };

  /// What kind of entry it is, for the line under the title.
  String get kind => switch (txn.type) {
    'transfer' => '${acct?.name ?? 'Outside'} → ${to?.name ?? 'Outside'}',
    'adjust' => 'Balance update',
    'save' => 'Into ${goal?.name ?? 'goal'}',
    'unsave' => 'Out of ${goal?.name ?? 'goal'}',
    'lent' => 'Lent · $_goalName',
    'borrowed' => 'Borrowed · $_goalName',
    'repay' => goal?.kind == 'borrowed' ? 'Repaid · $_goalName' : 'Paid back · $_goalName',
    'refund' => 'Refund · ${cat.name}',
    _ => cat.name,
  };

  /// The kind and which way the money went, in words for TalkBack.
  String get spokenKind => switch (txn.type) {
    'income' => 'income, ${cat.name}',
    'refund' => 'refund, ${cat.name}',
    'transfer' => 'transfer from ${acct?.name ?? 'outside'} to ${to?.name ?? 'outside'}',
    'adjust' => 'balance update',
    'save' => 'saved into ${goal?.name ?? 'goal'}',
    'unsave' => 'taken out of ${goal?.name ?? 'goal'}',
    'lent' => 'lent to $_goalName',
    'borrowed' => 'borrowed from $_goalName',
    'repay' => goal?.kind == 'borrowed' ? 'repaid to $_goalName' : 'paid back by $_goalName',
    _ => 'spent, ${cat.name}',
  };

  /// Income or a refund: green, with a +.
  bool get plus => txn.type == 'income' || txn.type == 'refund';

  /// Moves show which way the money went for the account: back in gets a +.
  bool get back => txn.type == 'unsave' || txn.type == 'borrowed' || (txn.type == 'repay' && goal?.kind != 'borrowed');

  String amountText(AppState app) =>
      txn.type == 'adjust' || plus || back ? app.cash(txn.amount, sign: true) : app.cash(txn.amount);

  /// Green for money in, grey for moves between your own pots, ink for spends.
  Color amountColor(Pal pal) => plus ? pal.green : (txn.isMove ? pal.sub : pal.text);

  /// "Card bill, transfer from SBI Savings to HDFC Credit, ₹12,000, to review".
  String label(AppState app) => '$title, $spokenKind, ${amountText(app)}${txn.review ? ', to review' : ''}';

  /// The badge: ⇄ for transfers, ⚖️ for balance updates, the goal's for
  /// goal and loan moves, else the category's.
  Widget badge({double size = 38}) => switch (txn.type) {
    'transfer' => EmojiBadge('⇄', '#71717a', size: size),
    'adjust' => EmojiBadge('⚖️', '#71717a', size: size),
    'save' ||
    'unsave' ||
    'lent' ||
    'borrowed' ||
    'repay' => EmojiBadge(goal?.emoji ?? '🎯', goal?.color ?? '#71717a', size: size),
    _ => CatBadge(cat, size: size),
  };
}

/// The purple dot before a title that's waiting in To review.
class ReviewDot extends StatelessWidget {
  const ReviewDot({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'To review',
    child: Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(right: 7),
      decoration: BoxDecoration(color: Pal.of(context).accentInk, shape: BoxShape.circle),
    ),
  );
}

class TxnRow extends StatelessWidget {
  final Txn txn;

  /// Show the date instead of just the time (lists that span days).
  final bool showDate;
  const TxnRow({super.key, required this.txn, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.clockRev, a.use24h));
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final t = txn;
    final look = TxnLook(t, m);
    final acct = look.acct;
    final plan = m.planOf(t.plan);

    // When first, like a task row's line: a long category or account name
    // is what gets cut, not the time.
    final meta = [
      showDate ? '${monthDay(t.at)}, ${fmtT(t.at, use24h: app.use24h)}' : fmtT(t.at, use24h: app.use24h),
      look.kind,
      // The purple dot's meaning, in words (it isn't explained anywhere else on Today).
      if (t.review) 'to review',
      if (acct != null && t.type != 'transfer') acct.name,
      if (plan != null) '${plan.emoji} ${plan.name}',
      if (t.task != null) 'bill',
      for (final g in t.tags) '#$g',
      if (t.note.isNotEmpty) t.note,
    ].join('  ·  ');

    return Semantics(
      button: true,
      label: look.label(app),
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
              look.badge(),
              const SizedBox(width: 14),
              Expanded(
                child: TxnTexts(txn: t, title: look.title, meta: meta),
              ),
              const SizedBox(width: 12),
              Text(look.amountText(app), style: Typo.rowTitle(color: look.amountColor(pal)).num.heavy),
            ],
          ),
        ),
      ),
    );
  }
}

/// The title (a dot when it's waiting for review, struck through when left
/// out of the budget) and the line under it.
class TxnTexts extends StatelessWidget {
  final Txn txn;
  final String title, meta;
  final double titleHeight, gap;
  const TxnTexts({
    super.key,
    required this.txn,
    required this.title,
    required this.meta,
    this.titleHeight = 1.1,
    this.gap = 2,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (txn.review) const ReviewDot(),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Typo.heading(
                  height: titleHeight,
                  color: txn.excluded ? pal.sub : pal.text,
                ).copyWith(decoration: txn.excluded ? TextDecoration.lineThrough : null, decorationColor: pal.sub),
              ),
            ),
          ],
        ),
        SizedBox(height: gap),
        Text(
          meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Typo.meta(color: pal.sub).strong,
        ),
      ],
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
  Txn? resume,
}) {
  final app = context.read<AppState>();
  final m = app.s.money;
  final ty = type ?? (income ? 'income' : 'spend');
  final initAcct = (ty == 'spend' || ty == 'refund') ? app.effectiveSpendAcct : m.newAcct;
  final t =
      resume ??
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

class _TxnSheetState extends State<_TxnSheet> with KeepsDraft<_TxnSheet> {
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
          : _mem.acctFor(_title.text, c ?? t.cat, fallbackAcct: t.isSpend ? app.moneyPrefs.defaultSpendAcct : null);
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
  @override
  String get draftKind => 'txn';

  /// An edit, or a new entry with an amount or a title typed. Kept as typed,
  /// without the checks saving does.
  @override
  Map<String, Object?>? draftData() {
    final a = parseAmount(_amount.text) ?? 0;
    if (isNew && a == 0 && _title.text.trim().isEmpty) return null;
    final x = t.copy()
      ..amount = t.type == 'adjust' && _neg ? -a : a
      ..title = _title.text
      ..note = _note.text
      ..tags = [
        for (final g in _tags.text.split(RegExp(r'[,\s]+')))
          if (g.trim().isNotEmpty) g.trim(),
      ];
    return {'isNew': isNew, 'txn': x.toJson()};
  }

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
    if (x == null || !mounted) return;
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
    if (x != null && mounted) setState(() => t.plan = x);
  }

  @override
  Widget build(BuildContext context) {
    final m = app.s.money;
    final main = _main.contains(t.type);
    final canTransfer = m.liveAccounts.length >= 2 || t.type == 'transfer';
    final head = _heading;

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
        _amountRow(),
        SheetField(
          controller: _title,
          hint: switch (t.type) {
            'income' => 'From (salary, refund…)',
            'refund' => 'What came back? (Amazon return…)',
            'transfer' => 'What for? (card bill, savings…)',
            _ => 'What for? (lunch, metro…)',
          },
        ),
        if (t.isSpend || t.income) ..._categoryRows(),
        const SizedBox(height: 8),
        ..._detailRows(),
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

  /// The sheet's title: what kind of entry this is.
  String get _heading {
    return switch (t.type) {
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
  }

  /// The amount, big; ± for a balance update and a REFUND switch for spends.
  Widget _amountRow() {
    final pal = Pal.of(context);
    final m = app.s.money;
    final green = t.type == 'income' || t.type == 'refund';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (t.type == 'adjust')
          Pressable(
            onTap: () => setState(() => _neg = !_neg),
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(_neg ? '−' : '+', style: Typo.display(color: _neg ? pal.red : pal.green)),
            ),
          ),
        Text(m.currency.trim(), style: Typo.display(color: pal.label)),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: _amount,
            autofocus: isNew && t.amount == 0,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: Typo.hero(color: green ? pal.green : pal.ink),
            cursorColor: pal.accent,
            decoration: InputDecoration(
              hintText: '0',
              hintStyle: Typo.hero(color: pal.placeholder),
              border: InputBorder.none,
              isDense: true,
            ),
          ),
        ),
        if (t.type == 'spend' || t.type == 'refund')
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Semantics(
              button: true,
              toggled: t.type == 'refund',
              label: 'Refund',
              excludeSemantics: true, // its REFUND text would repeat the label
              onTap: () => setState(() => t.type = t.type == 'refund' ? 'spend' : 'refund'),
              child: Pressable(
                onTap: () => setState(() => t.type = t.type == 'refund' ? 'spend' : 'refund'),
                // 48 dp to tap; the chip itself stays its size.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: kMinTap),
                  child: Align(
                    widthFactor: 1,
                    child: AnimatedContainer(
                      duration: Motion.tint,
                      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 11),
                      decoration: BoxDecoration(
                        color: t.type == 'refund' ? pal.green : pal.field,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        'REFUND',
                        style: Typo.label(color: t.type == 'refund' ? onColor(pal.green) : pal.label),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// The category strip, and ALL for the rest.
  List<Widget> _categoryRows() {
    final pal = Pal.of(context);
    final m = app.s.money;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text('CATEGORY', style: Typo.tag(color: pal.label)),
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
    ];
  }

  /// Accounts (from and to, for a transfer), when, trip or event, and budgets.
  List<Widget> _detailRows() {
    final m = app.s.money;
    final dt = DateTime.fromMillisecondsSinceEpoch(t.at);
    Widget fr(String label, Widget control) => FormRow(label, control, controlFlex: null);
    String acctName(String id, {String none = 'None'}) {
      final a = m.acctOf(id);
      return a == null ? none : '${kAcctEmoji[a.type]}  ${a.name}';
    }

    return [
      if (t.type == 'transfer') ...[
        fr('From', FormChip(acctName(t.acct, none: 'Outside'), () => _pickAcct(dest: false))),
        fr('To', FormChip(acctName(t.to, none: 'Outside'), () => _pickAcct(dest: true))),
      ] else if (m.accounts.isNotEmpty)
        fr(
          t.income || t.type == 'refund' ? 'Into' : 'Account',
          FormChip(acctName(t.acct), () => _pickAcct(dest: false)),
        ),
      fr(
        'When',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FormChip(dueLabel(dstr(t.at), nowMs()), () async {
              final d = await pickDate(context, dt);
              if (d != null && mounted) {
                setState(() => t.at = DateTime(d.year, d.month, d.day, dt.hour, dt.minute).millisecondsSinceEpoch);
              }
            }),
            const SizedBox(width: 8),
            FormChip(fmtT(t.at, use24h: app.use24h), () async {
              final x = await pickTime(context, TimeOfDay(hour: dt.hour, minute: dt.minute));
              if (x != null && mounted) {
                setState(() => t.at = DateTime(dt.year, dt.month, dt.day, x.hour, x.minute).millisecondsSinceEpoch);
              }
            }),
          ],
        ),
      ),
      if (t.isSpend && m.plans.any((p) => (!p.archived && p.mode == 'added') || p.id == t.plan))
        fr(
          'Trip or event',
          FormChip(
            m.planOf(t.plan) == null ? 'None' : '${m.planOf(t.plan)!.emoji}  ${m.planOf(t.plan)!.name}',
            _pickPlan,
          ),
        ),
      if (t.isSpend || t.income)
        fr('Leave out of budgets', PillSwitch(value: t.excluded, onChanged: (v) => setState(() => t.excluded = v))),
    ];
  }
}
