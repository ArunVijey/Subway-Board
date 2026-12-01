// The transaction list, with search and filters.
part of 'money_pages.dart';

void openTxnList(BuildContext context, {int? month, String? cat, String? acct, bool review = false, String? plan}) =>
    _page(context, TxnListPage(month: month, cat: cat, acct: acct, review: review, plan: plan));

class TxnListPage extends StatefulWidget {
  final int? month;
  final String? cat, acct, plan;
  final bool review;
  const TxnListPage({super.key, this.month, this.cat, this.acct, this.review = false, this.plan});
  @override
  State<TxnListPage> createState() => _TxnListPageState();
}

class _TxnListPageState extends State<TxnListPage> {
  final _q = TextEditingController();

  /// `month:MS` | `30` | `90` | `year` | `all`
  late String _period = widget.month != null
      ? 'month:${widget.month}'
      : (widget.review || widget.acct != null || widget.plan != null
            ? 'all'
            : 'month:${cycleMonth(nowMs(), startDay: context.read<AppState>().budgetStartDay)}');
  String _type = 'all';
  late String? _cat = widget.cat, _acct = widget.acct;
  String? _tag;
  late bool _review = widget.review;
  late final String? _plan = widget.plan;

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  (int, int) _range(int startDay) {
    final now = nowMs();
    if (_period.startsWith('month:')) {
      final m0 = int.parse(_period.substring(6));
      return cycleRange(m0, startDay: startDay);
    }
    return switch (_period) {
      '30' => (addDays(sod(now), -29), addDays(sod(now), 1)),
      '90' => (addDays(sod(now), -89), addDays(sod(now), 1)),
      'year' => (
        DateTime(DateTime.now().year).millisecondsSinceEpoch,
        DateTime(DateTime.now().year + 1).millisecondsSinceEpoch,
      ),
      _ => (0, 1 << 52),
    };
  }

  String _periodLabel(int startDay) {
    if (_period.startsWith('month:')) {
      final m0 = int.parse(_period.substring(6));
      return startDay > 1 ? cycleLabel(m0, startDay: startDay) : monthYearLabel(m0);
    }
    return const {'30': 'Last 30 days', '90': 'Last 90 days', 'year': 'This year', 'all': 'All time'}[_period]!;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final startDay = app.budgetStartDay;
    final pad = MediaQuery.paddingOf(context);
    final (from, to) = _range(startDay);
    final q = _q.text.trim().toLowerCase();
    final plan = m.planOf(_plan ?? '');
    final base = plan != null ? planTxns(m, plan, nowMs()) : m.txns;
    final list = base.where((t) {
      if (t.at < from || t.at >= to) return false;
      if (_review && !t.review) return false;
      if (_cat != null && t.cat != _cat) return false;
      if (_acct != null && t.acct != _acct && t.to != _acct) return false;
      if (_tag != null && !t.tags.contains(_tag)) return false;
      switch (_type) {
        case 'spend':
          if (!t.isSpend) return false;
        case 'income':
          if (!t.income) return false;
        case 'moves':
          if (!t.isMove) return false;
      }
      if (q.isNotEmpty) {
        final hay = '${t.title} ${t.note} ${m.catOf(t.cat).name} ${t.tags.join(' ')} ${m.acctOf(t.acct)?.name ?? ''}'
            .toLowerCase();
        if (!hay.contains(q) && !plainAmount(t.amount.abs()).contains(q)) return false;
      }
      return true;
    }).toList()..sort((a, b) => b.at.compareTo(a.at));
    final out = list.fold(0, (a, t) => a + spendOf(t, m));
    final inc = list.where((t) => t.income && !t.excluded).fold(0, (a, t) => a + t.amount);

    // Flatten into day headers and rows.
    final rows = <Object>[];
    String? last;
    for (final t in list) {
      final d = dstr(t.at);
      if (d != last) {
        last = d;
        rows.add(d);
      }
      rows.add(t);
    }

    Widget filter(String label, bool on, VoidCallback onTap, {VoidCallback? onClear}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: EdgeInsets.fromLTRB(14, 9, onClear != null ? 10 : 14, 9),
          decoration: BoxDecoration(color: on ? pal.onBg : pal.track, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: cond(15, FontWeight.w800, ls: .04, color: on ? pal.onFg : pal.chipOffText)),
              if (onClear != null) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: onClear,
                  child: Icon(Icons.close, size: 16, color: on ? pal.onFg : pal.chipOffText),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final tags = allTags(m);
    final title = plan != null ? plan.name : (widget.review ? 'To review' : 'Transactions');

    return Scaffold(
      backgroundColor: pal.bg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 10 + pad.top, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHead(
                  title: title,
                  sub: '${list.length} · OUT ${app.cash(out)}${inc > 0 ? ' · IN ${app.cash(inc)}' : ''}',
                  trailing: const CloseCircleBtn(),
                ),
                TextField(
                  controller: _q,
                  style: inter(16, FontWeight.w500, color: pal.ink),
                  cursorColor: kYellow,
                  decoration: InputDecoration(
                    hintText: 'Search title, note, tag, amount…',
                    hintStyle: inter(16, FontWeight.w500, color: pal.placeholder),
                    prefixIcon: Icon(Icons.search, color: pal.sub),
                    suffixIcon: q.isEmpty
                        ? null
                        : IconButton(
                            onPressed: _q.clear,
                            icon: Icon(Icons.close, color: pal.sub),
                          ),
                    filled: true,
                    fillColor: pal.panel,
                    isDense: true,
                    contentPadding: const EdgeInsets.all(12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      if (plan == null)
                        filter(_periodLabel(startDay).toUpperCase(), true, () async {
                          final cur = cycleMonth(nowMs(), startDay: startDay);
                          final prev = addMonths(cur, -1);
                          final x = await pickOption<String>(context, 'Period', [
                            (
                              'month:$cur',
                              startDay > 1 ? 'This cycle (${cycleLabel(cur, startDay: startDay)})' : 'This month',
                            ),
                            (
                              'month:$prev',
                              startDay > 1 ? 'Last cycle (${cycleLabel(prev, startDay: startDay)})' : 'Last month',
                            ),
                            ('30', 'Last 30 days'),
                            ('90', 'Last 90 days'),
                            ('year', 'This year'),
                            ('all', 'All time'),
                          ], _period);
                          if (x != null) setState(() => _period = x);
                        }),
                      filter(
                        const {
                          'all': 'ALL TYPES',
                          'spend': 'SPENDING',
                          'income': 'INCOME',
                          'moves': 'TRANSFERS & MOVES',
                        }[_type]!,
                        _type != 'all',
                        () async {
                          final x = await pickOption<String>(context, 'Type', const [
                            ('all', 'Everything'),
                            ('spend', 'Spending & refunds'),
                            ('income', 'Income'),
                            ('moves', 'Transfers, goals & loans'),
                          ], _type);
                          if (x != null) setState(() => _type = x);
                        },
                        onClear: _type == 'all' ? null : () => setState(() => _type = 'all'),
                      ),
                      filter(_cat == null ? 'CATEGORY' : m.catOf(_cat!).name.toUpperCase(), _cat != null, () async {
                        final x = await pickOption<String>(context, 'Category', [
                          for (final c in m.cats) (c.id, '${c.emoji}  ${c.name}${c.income ? '  (income)' : ''}'),
                        ], _cat ?? '');
                        if (x != null) setState(() => _cat = x);
                      }, onClear: _cat == null ? null : () => setState(() => _cat = null)),
                      if (m.accounts.isNotEmpty)
                        filter(
                          _acct == null ? 'ACCOUNT' : (m.acctOf(_acct!)?.name ?? 'ACCOUNT').toUpperCase(),
                          _acct != null,
                          () async {
                            final x = await pickOption<String>(context, 'Account', [
                              for (final a in m.accounts) (a.id, '${kAcctEmoji[a.type]}  ${a.name}'),
                            ], _acct ?? '');
                            if (x != null) setState(() => _acct = x);
                          },
                          onClear: _acct == null ? null : () => setState(() => _acct = null),
                        ),
                      if (tags.isNotEmpty)
                        filter(_tag == null ? 'TAG' : '#${_tag!.toUpperCase()}', _tag != null, () async {
                          final x = await pickOption<String>(context, 'Tag', [
                            for (final g in tags) (g, '#$g'),
                          ], _tag ?? '');
                          if (x != null) setState(() => _tag = x);
                        }, onClear: _tag == null ? null : () => setState(() => _tag = null)),
                      filter('TO REVIEW', _review, () => setState(() => _review = !_review)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: EdgePanel(
                    child: rows.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              q.isNotEmpty ? 'Nothing matches “${_q.text.trim()}”.' : 'Nothing here.',
                              style: inter(15, FontWeight.w500, color: pal.sub),
                            ),
                          )
                        : ListView.builder(
                            padding: EdgeInsets.only(bottom: 40 + pad.bottom),
                            itemCount: rows.length,
                            itemBuilder: (context, i) {
                              final r = rows[i];
                              if (r is String) {
                                final d = dms(r);
                                final y = DateTime.fromMillisecondsSinceEpoch(d).year;
                                return DayLine.of(
                                  context,
                                  '${dueLabel(r, nowMs())}${y != DateTime.now().year && !dueLabel(r, nowMs()).contains('$y') ? ', $y' : ''}'
                                      .toUpperCase(),
                                  list.where((t) => dstr(t.at) == r),
                                );
                              }
                              return TxnRow(key: ValueKey((r as Txn).id), txn: r);
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
