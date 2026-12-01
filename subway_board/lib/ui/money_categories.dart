// The monthly budget and the categories (list and editor).
part of 'money.dart';

void openBudgetSheet(BuildContext context) {
  final app = context.read<AppState>();
  showSheet<void>(context, (_) => ChangeNotifierProvider.value(value: app, child: const _BudgetSheet()));
}

class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet();
  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  late final AppState app = context.read<AppState>();
  late final _ctl = TextEditingController(text: app.s.money.budget > 0 ? '${app.s.money.budget ~/ 100}' : '');

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _save() {
    final v = _ctl.text.trim().isEmpty ? 0 : parseAmount(_ctl.text);
    if (v == null) {
      app.showToast('Enter an amount');
      return;
    }
    Navigator.pop(context);
    app.setMonthBudget(v);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final st = app.stats(cycleMonth(nowMs(), startDay: app.budgetStartDay));
    final catSum = st.limit.values.fold(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Monthly budget'),
        Text(
          'How much you plan to spend in a month. The Money tab counts down from it and works out what you can spend today.',
          style: inter(14, FontWeight.w500, height: 1.5, color: pal.label),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(m.currency.trim(), style: cond(40, FontWeight.w800, color: pal.label)),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _ctl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onSubmitted: (_) => _save(),
                style: cond(48, FontWeight.w800, color: pal.ink),
                cursorColor: kYellow,
                decoration: InputDecoration(
                  hintText: catSum > 0 ? '${catSum ~/ 100}' : '0',
                  hintStyle: cond(48, FontWeight.w800, color: pal.placeholder),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        if (catSum > 0)
          Text(
            'Leave it empty to use your category limits (${app.cash(catSum)} this month).',
            style: inter(13, FontWeight.w500, height: 1.45, color: pal.label),
          ),
        SheetBtn('Save budget', kind: BtnKind.yellow, onTap: _save),
        if (m.budget > 0)
          SheetBtn(
            'Turn off',
            onTap: () {
              Navigator.pop(context);
              app.setMonthBudget(0);
            },
          ),
      ],
    );
  }
}

void openCategories(BuildContext context) {
  final app = context.read<AppState>();
  showSheet<void>(context, (_) => ChangeNotifierProvider.value(value: app, child: const _CatList()));
}

class _CatList extends StatelessWidget {
  const _CatList();
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final month = cycleMonth(nowMs(), startDay: app.budgetStartDay);
    Widget row(MCat c) {
      final lim = m.limitIn(c, month);
      final flags = [if (c.rollover) '↻', if (c.excluded) 'not in budget', if (c.archived) 'hidden'].join(' · ');
      return Pressable(
        scale: .98,
        onTap: () => openCatSheet(context, c),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: pal.panelRule)),
          ),
          child: Row(
            children: [
              Opacity(opacity: c.archived ? kFadedOpacity : 1, child: CatBadge(c, size: 34)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: inter(16, FontWeight.w600, color: c.archived ? pal.label : pal.ink)),
                    if (flags.isNotEmpty) Text(flags, style: inter(12, FontWeight.w600, color: pal.label)),
                  ],
                ),
              ),
              if (!c.income)
                Text(
                  lim > 0 ? '${app.cash(lim)} / mo' : 'No limit',
                  style: inter(14, FontWeight.w600, color: pal.label),
                ),
              const SizedBox(width: 6),
              Text('›', style: TextStyle(fontSize: 24, height: .8, color: pal.placeholder)),
            ],
          ),
        ),
      );
    }

    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 4),
      child: Text(t, style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
    );

    final total = app.stats(month).budget;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Categories'),
        Pressable(
          scale: .98,
          onTap: () => openBudgetSheet(context),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: pal.panelRule)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('Monthly budget', style: inter(16, FontWeight.w600, color: pal.ink)),
                ),
                Text(
                  m.budget > 0 ? app.cash(m.budget) : (total > 0 ? 'Sum · ${app.cash(total)}' : 'Off'),
                  style: inter(15, FontWeight.w600, color: pal.label),
                ),
                const SizedBox(width: 6),
                Text('›', style: TextStyle(fontSize: 24, height: .8, color: pal.placeholder)),
              ],
            ),
          ),
        ),
        label('SPENDING'),
        for (final c in m.cats.where((c) => !c.income)) row(c),
        label('INCOME'),
        for (final c in m.cats.where((c) => c.income)) row(c),
        SheetBtn('Add category', onTap: () => openCatSheet(context, null)),
      ],
    );
  }
}

/// Edits (or adds) a category; resolves to its id once saved.
Future<String?> openCatSheet(BuildContext context, MCat? cat, {bool income = false, String name = ''}) {
  final app = context.read<AppState>();
  return showSheet<String>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _CatSheet(cat, income: income, name: name),
    ),
  );
}

class _CatSheet extends StatefulWidget {
  final MCat? cat;
  final bool income;
  final String name;
  const _CatSheet(this.cat, {this.income = false, this.name = ''});
  @override
  State<_CatSheet> createState() => _CatSheetState();
}

class _CatSheetState extends State<_CatSheet> {
  late final AppState app = context.read<AppState>();
  late final MCat c =
      widget.cat?.copy() ??
      MCat(
        id: 'c${uid()}',
        name: widget.name,
        emoji: '✨',
        income: widget.income,
        color: kPaletteMoney.firstWhere(
          (x) => !app.s.money.cats.any((c) => c.color == x),
          orElse: () => kPaletteMoney.first,
        ),
      );
  late final _name = TextEditingController(text: c.name);
  late final _emoji = TextEditingController(text: c.emoji);
  late final int _lim = widget.cat == null
      ? 0
      : app.s.money.limitIn(widget.cat!, cycleMonth(nowMs(), startDay: app.budgetStartDay));
  late final _limit = TextEditingController(text: _lim > 0 ? plainAmount(_lim) : '');
  late final _kw = TextEditingController(text: c.kw);

  @override
  void dispose() {
    _name.dispose();
    _emoji.dispose();
    _limit.dispose();
    _kw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 5),
      child: Text(t, style: inter(13, FontWeight.w600, color: pal.label)),
    );
    Widget fr(String label, String hint, Widget control) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: inter(16, FontWeight.w500, color: pal.rowLabel)),
                Text(hint, style: inter(12, FontWeight.w500, height: 1.4, color: pal.label)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          control,
        ],
      ),
    );
    final canDelete = widget.cat != null && m.cats.where((x) => x.income == c.income).length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(widget.cat == null ? 'New category' : 'Category'),
        if (widget.cat == null)
          Center(
            child: Segmented<bool>(
              options: const [(false, 'SPENDING'), (true, 'INCOME')],
              value: c.income,
              onChanged: (v) => setState(() => c.income = v),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  label('Name'),
                  SheetField(controller: _name, maxLength: 24),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 76,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  label('Emoji'),
                  SheetField(controller: _emoji, maxLength: 8, center: true),
                ],
              ),
            ),
          ],
        ),
        label('Color'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final x in kPaletteMoney)
              Pressable(
                onTap: () => setState(() => c.color = x),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: hexColor(x),
                    shape: BoxShape.circle,
                    border: Border.all(color: x == c.color ? pal.text : Colors.transparent, width: 3),
                  ),
                ),
              ),
          ],
        ),
        if (!c.income) ...[
          label('Monthly limit (${m.currency.trim()})'),
          SheetField(
            controller: _limit,
            hint: 'No limit',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
          const SizedBox(height: 4),
          fr(
            'Roll over',
            'What’s left (or overspent) carries into next month',
            PillSwitch(value: c.rollover, onChanged: (v) => setState(() => c.rollover = v)),
          ),
          fr(
            'Leave out of budget',
            'Spending here doesn’t count toward the month',
            PillSwitch(value: c.excluded, onChanged: (v) => setState(() => c.excluded = v)),
          ),
        ],
        if (widget.cat != null)
          fr(
            'Hide',
            'Keeps its history but drops it from pickers',
            PillSwitch(value: c.archived, onChanged: (v) => setState(() => c.archived = v)),
          ),
        label('Keywords (sorts new ${c.income ? 'income' : 'spends'} into this category)'),
        SheetField(controller: _kw, hint: c.income ? 'salary, stipend' : 'lunch, swiggy, coffee'),
        SheetBtn(
          'Save',
          kind: BtnKind.yellow,
          onTap: () {
            final name = _name.text.trim();
            if (name.isEmpty) {
              app.showToast('Give it a name');
              return;
            }
            Navigator.pop(context, c.id);
            app.saveMCat(
              c
                ..name = name
                ..emoji = _emoji.text.trim().isEmpty ? '•' : _emoji.text.trim()
                ..budget = c.income ? 0 : (parseAmount(_limit.text) ?? 0)
                ..kw = _kw.text.trim(),
            );
          },
        ),
        if (canDelete)
          SheetBtn(
            'Delete category',
            kind: BtnKind.red,
            onTap: () async {
              final to = m.catOf(c.income ? m.fallbackIncome : m.fallbackCat).name;
              final ok = await ask<bool>(context, 'Delete ${c.name}?', 'Its entries move to $to.', const [
                AskBtn('Delete', true, BtnKind.red),
              ]);
              if (ok != true || !context.mounted) return;
              Navigator.pop(context);
              app.deleteMCat(c.id);
            },
          ),
      ],
    );
  }
}

/// Kept for older call sites.
const kPaletteCats = kPaletteMoney;

/// Shorthand used by sheets that list a task's bill details.
String billLine(AppState app, Task t) => '${app.cash(t.amount)} · ${dueLabel(t.due, nowMs())}';
