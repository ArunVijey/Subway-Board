// Money tab: the month at the top (what's left, per day), then the sections
// in the order set under Settings → Money tab. Plus the transaction editor and
// the budget / category sheets.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'form_rows.dart';
import 'haptics.dart';
import 'lines.dart';
import 'money_pages.dart';
import 'money_sections.dart';
import 'motion.dart';
import 'pickers.dart';
import 'settings.dart';
import 'theme.dart';
import 'widgets.dart';

part 'money_categories.dart';
part 'money_txn.dart';

class MoneyView extends StatefulWidget {
  const MoneyView({super.key});
  @override
  State<MoneyView> createState() => _MoneyViewState();
}

class _MoneyViewState extends State<MoneyView> with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(vsync: this, duration: Entrance.total);
  int? _epoch;
  Offset? _s0, _s1;

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (_epoch != app.boardEpoch) {
      _epoch = app.boardEpoch;
      if (MediaQuery.disableAnimationsOf(context)) {
        _intro.value = 1;
      } else {
        _intro.forward(from: 0);
      }
    }
    final c = MoneyCtx(app);

    final items = <Widget>[];
    var k = 0;
    Widget enter(Widget w) => Entrance(intro: _intro, index: k++, child: w);
    for (final s in c.m.sections) {
      if (!s.on) continue;
      for (final row in kSectionBuilders[s.id]!(context, c, items.isEmpty)) {
        items.add(enter(row));
      }
    }
    items.add(enter(const _Customise()));

    return CollapsingPage(
      scrollKey: PageStorageKey('money-${c.month}'),
      head: _monthHeadConfig(context, app, month: c.month, current: c.current, c: c),
      subHeader: [MoneyHero(c: c)],
      wrapScroll: (child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (d) => _s0 = _s1 = d.globalPosition,
        onHorizontalDragUpdate: (d) => _s1 = d.globalPosition,
        onHorizontalDragEnd: (_) {
          final a = _s0, b = _s1;
          _s0 = _s1 = null;
          if (a == null || b == null) return;
          final dx = b.dx - a.dx, dy = b.dy - a.dy;
          if (dx.abs() > 60 && dx.abs() > dy.abs() * 1.5) {
            buzz();
            app.shiftMonth(dx < 0 ? 1 : -1);
          }
        },
        child: child,
      ),
      panelSlivers: [SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => items[i])],
    );
  }
}

class _Customise extends StatelessWidget {
  const _Customise();
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
      child: Pressable(
        scale: .97,
        onTap: () => openSectionsPage(context),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border.all(color: pal.rule, width: 1.5),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune, size: 18, color: pal.sub),
              const SizedBox(width: 8),
              Text('ARRANGE THIS PAGE', style: cond(15, FontWeight.w800, ls: .08, color: pal.sub)),
            ],
          ),
        ),
      ),
    );
  }
}

PageHeadConfig _monthHeadConfig(
  BuildContext context,
  AppState app, {
  required int month,
  required bool current,
  required MoneyCtx c,
}) {
  final pal = Pal.of(context);
  final year = DateTime.fromMillisecondsSinceEpoch(month).year;
  final startDay = app.budgetStartDay;
  final over = c.st.budget > 0 && c.st.left < 0;
  return PageHeadConfig(
    title: monthLong(month),
    titleMuted: '$year',
    sub: startDay > 1 ? cycleLabel(month, startDay: startDay).toUpperCase() : null,
    titleKey: ValueKey('$month-$startDay'),
    titleLabel: 'Pick a month',
    onTitleTap: () async {
      final cur = cycleMonth(nowMs(), startDay: startDay);
      final first = app.s.money.txns.fold<int>(nowMs(), (a, t) => t.at < a ? t.at : a);
      final back = ((cur - cycleMonth(first, startDay: startDay)) / (30.44 * kDay)).round().clamp(12, 120);
      final opts = [for (var i = -back; i <= 1; i++) addMonths(cur, i)].reversed.toList();
      final x = await pickOption<int>(context, 'Month', [
        for (final o in opts)
          (o, startDay > 1 ? '${monthYearLabel(o)} · ${cycleLabel(o, startDay: startDay)}' : monthYearLabel(o)),
      ], month);
      if (x != null) app.setMoneyMonth(x);
    },
    compactExtra: c.m.accounts.isEmpty
        ? null
        : Semantics(
            label: 'Spent ${app.cash(c.st.spent)}',
            excludeSemantics: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'SPENT ',
                    style: cond(11.5, FontWeight.w800, ls: .08, color: pal.sub),
                  ),
                  TextSpan(
                    text: app.cash(c.st.spent ~/ 100 * 100, compact: true),
                    style: cond(15, FontWeight.w800, color: over ? pal.red : pal.accentInk),
                  ),
                ],
              ),
            ),
          ),
    action: JumpBackPill(label: 'NOW', show: !current, onTap: () => app.setMoneyMonth(nowMs())),
    trailing: const GearButton(),
  );
}

/// Net worth at the top: today's (or the month-end figure for a past month),
/// how it moved this month, and the month's spending beside it.
class MoneyHero extends StatelessWidget {
  final MoneyCtx c;

  /// On the Today tab: an arrow by NET WORTH folds the numbers away (its own
  /// switch), instead of the Money tab's eye that turns them to dots.
  final bool today;
  const MoneyHero({super.key, required this.c, this.today = false});
  static const _num = [FontFeature.tabularFigures()];

  TextStyle _small(Pal pal) => cond(15, FontWeight.w800, ls: .06, color: pal.sub);

  /// On Today with amounts hidden: tapping shows them.
  bool get _maskToday => today && c.app.todayAmountsHidden;

  void _reveal() {
    tick();
    c.app.revealTodayAmounts();
  }

  @override
  Widget build(BuildContext context) {
    if (c.m.accounts.isEmpty) return _noAccounts(context);
    if (today && c.app.s.settings.foldTodayNet) return _folded(context);
    return _full(context);
  }

  /// No accounts yet: spending is the headline, with a way to add one.
  Widget _noAccounts(BuildContext context) {
    final pal = Pal.of(context);
    final app = c.app;
    final st = c.st;
    final small = _small(pal);
    final maskToday = _maskToday;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Pressable(
              scale: .99,
              onTap: maskToday
                  ? () {
                      tick();
                      app.revealTodayAmounts();
                    }
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SPENT', style: small),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: RollingText(
                      maskToday ? app.maskedCash : app.cash(st.spent),
                      style: cond(
                        54,
                        FontWeight.w800,
                        ls: -.01,
                        height: .95,
                        color: pal.text,
                      ).copyWith(fontFeatures: _num),
                      animate: !MediaQuery.disableAnimationsOf(context),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    maskToday
                        ? 'TAP TO REVEAL'
                        : (st.income > 0 ? 'IN ${app.cash(st.income)}' : 'ADD AN ACCOUNT TO SEE NET WORTH'),
                    style: small,
                  ),
                ],
              ),
            ),
          ),
          Pressable(
            onTap: () => openAccountSheet(context, null),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
              decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(20)),
              child: Text('ADD ACCOUNT', style: cond(15, FontWeight.w800, ls: .06, color: pal.onAccent)),
            ),
          ),
        ],
      ),
    );
  }

  /// Today tab, folded: one slim line, the arrow to open it and the month's spending.
  Widget _folded(BuildContext context) {
    final pal = Pal.of(context);
    final app = c.app;
    final st = c.st;
    final maskToday = _maskToday;
    final over = st.budget > 0 && st.left < 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          const TodayNetFold(),
          const Spacer(),
          ExcludeSemantics(child: Text('SPENT ', style: _small(pal))),
          Pressable(
            scale: .95,
            onTap: maskToday
                ? () {
                    tick();
                    app.revealTodayAmounts();
                  }
                : null,
            child: RollingText(
              maskToday ? app.maskedCash : app.cash(st.spent ~/ 100 * 100),
              style: cond(
                15,
                FontWeight.w800,
                ls: .06,
                color: maskToday ? pal.sub : (over ? pal.red : pal.accentInk),
              ).copyWith(fontFeatures: _num),
              animate: !MediaQuery.disableAnimationsOf(context),
            ),
          ),
        ],
      ),
    );
  }

  /// Net worth (or the month-end figure for a past month), the month's
  /// spending beside it, and how it moved under them. Tap for the accounts.
  Widget _full(BuildContext context) {
    final app = c.app;
    final st = c.st;
    final nw = c.nw;
    final hidden = today ? app.todayAmountsHidden : app.s.settings.hideNet;
    final maskToday = _maskToday;
    return Semantics(
      button: true,
      label: hidden
          ? (maskToday ? 'Amounts hidden. Tap to reveal.' : 'Net worth hidden. Spent ${app.cash(st.spent)}.')
          : 'Net worth ${app.cash(nw.net)}, ${app.cash(nw.change, sign: true)} this ${c.period.toLowerCase()}. Spent ${app.cash(st.spent)}.',
      // Its texts are summed up in the label; only the eye inside stays a button of its own.
      child: Pressable(
        scale: .99,
        onTap: maskToday ? _reveal : () => openAccountsList(context),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _topRow(context, hidden: hidden),
              const SizedBox(height: 10),
              _footer(context, hidden: hidden),
            ],
          ),
        ),
      ),
    );
  }

  /// NET WORTH with its figure, and SPENT beside it.
  Widget _topRow(BuildContext context, {required bool hidden}) {
    final pal = Pal.of(context);
    final app = c.app;
    final st = c.st;
    final net = c.nw.net;
    final small = _small(pal);
    final maskToday = _maskToday;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final over = st.budget > 0 && st.left < 0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: ExcludeSemantics(
                      child: Text(
                        c.current ? 'NET WORTH' : 'NET WORTH · ${monthShort(c.month).toUpperCase()} END',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small,
                      ),
                    ),
                  ),
                  if (today) ...[
                    if (maskToday)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Icon(Icons.visibility_off_outlined, size: 15, color: pal.sub),
                      ),
                    const TodayNetFold(compact: true),
                  ] else
                    NetEye(hidden: hidden),
                ],
              ),
              const SizedBox(height: 4),
              ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: RollingText(
                    hidden ? app.maskedCash : app.cash(net),
                    style: cond(
                      54,
                      FontWeight.w800,
                      ls: -.01,
                      height: .95,
                      color: net < 0 && !hidden ? pal.red : pal.text,
                    ).copyWith(fontFeatures: _num),
                    animate: !reduce,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('SPENT', style: small),
              const SizedBox(height: 4),
              RollingText(
                maskToday ? app.maskedCash : app.cash(st.spent ~/ 100 * 100),
                style: cond(
                  30,
                  FontWeight.w800,
                  color: maskToday ? pal.sub : (over ? pal.red : pal.accentInk),
                ).copyWith(fontFeatures: _num),
                animate: !reduce,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// How net worth moved, debts or the account count, and what's left.
  Widget _footer(BuildContext context, {required bool hidden}) {
    final pal = Pal.of(context);
    final app = c.app;
    final st = c.st;
    final change = c.nw.change, debts = c.nw.debts, assets = c.nw.assets;
    final live = c.m.liveAccounts;
    final small = _small(pal);
    final maskToday = _maskToday;
    final hasBudget = st.budget > 0;
    final over = hasBudget && st.left < 0;
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  if (hidden)
                    const TextSpan(text: '••••')
                  else
                    TextSpan(
                      text: change == 0 ? 'NO CHANGE' : app.cash(change, sign: true, compact: true),
                      style: TextStyle(color: change > 0 ? pal.green : (change < 0 ? pal.red : pal.sub)),
                    ),
                  TextSpan(text: c.current ? ' THIS ${c.period}' : ' IN ${monthShort(c.month).toUpperCase()}'),
                  if (debts < 0) TextSpan(text: '  ·  DEBTS ${hidden ? '••••' : app.cash(-debts, compact: true)}'),
                  if (debts == 0 && assets > 0)
                    TextSpan(text: '  ·  ${live.length} ACCOUNT${live.length == 1 ? '' : 'S'}'),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: small,
            ),
            if (hasBudget || st.income > 0)
              Text(
                maskToday
                    ? '••••'
                    : (hasBudget
                          ? (over ? '${app.cash(-st.left)} OVER' : '${app.cash(st.left)} LEFT')
                          : 'IN ${app.cash(st.income, compact: true)}'),
                style: small.copyWith(color: !maskToday && over ? pal.red : pal.sub),
              ),
          ],
        ),
      ),
    );
  }
}

/// Today tab: the arrow by NET WORTH. Folded, it reads "NET WORTH ⌄" and
/// opens the numbers and graph again; open ([compact]), just the arrow.
class TodayNetFold extends StatelessWidget {
  final bool compact;
  const TodayNetFold({super.key, this.compact = false});
  @override
  Widget build(BuildContext context) {
    final open = !context.watch<AppState>().s.settings.foldTodayNet;
    final pal = Pal.of(context);
    final small = cond(15, FontWeight.w800, ls: .06, color: pal.sub);
    return Semantics(
      button: true,
      expanded: open,
      label: open ? 'Fold away net worth' : 'Show net worth',
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: () {
          tick();
          context.read<AppState>().toggleTodayNet();
        },
        // A bigger tap target than the arrow, without moving the label.
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 8 : 0, 8, 8, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!compact) ...[Text('NET WORTH', style: small), const SizedBox(width: 8)],
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: Motion.snappyDur,
                curve: Motion.snappy,
                child: SvgIcon('chev', size: 14, color: pal.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The eye by NET WORTH: hides the amount (dots) or shows it again.
class NetEye extends StatelessWidget {
  final bool hidden;
  final Color? color;
  const NetEye({super.key, required this.hidden, this.color});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: hidden ? 'Show net worth' : 'Hide net worth',
      excludeSemantics: true,
      child: Pressable(
        scale: .8,
        onTap: () {
          tick();
          context.read<AppState>().toggleHideNet();
        },
        // A bigger tap target than the icon, without moving the label.
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: AnimatedSwitcher(
            duration: Motion.snappyDur,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: a.drive(Tween(begin: .7, end: 1)), child: c),
            ),
            child: Icon(
              hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              key: ValueKey(hidden),
              size: 17,
              color: color ?? pal.sub,
            ),
          ),
        ),
      ),
    );
  }
}

/// Emoji in a soft circle of the category color.
class CatBadge extends StatelessWidget {
  final MCat cat;
  final double size;
  const CatBadge(this.cat, {super.key, this.size = 40});
  @override
  Widget build(BuildContext context) => EmojiBadge(cat.emoji, cat.color, size: size);
}
