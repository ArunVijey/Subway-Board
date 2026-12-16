// LOOKS RECURRING on the Money tab, under the upcoming bills: spends that come
// round on a steady beat and aren't a bill yet (core/recurring.dart). Each
// offers "Make it a bill" (the quick-add sheet in TASK with the bill filled
// in, as Money's own "Make it a bill · Monthly" chip does) and "Not a bill"
// (forgotten until its pattern changes; UNDO on the toast).
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/recurring.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'money.dart';
import 'motion.dart';
import 'quick_add.dart';
import 'suggest_chip.dart';
import 'tasks.dart';
import 'theme.dart';

/// Rows shown at most; the rest wait their turn.
const kRecurShown = 5;

/// The LOOKS RECURRING group, or nothing (none found, all dismissed, or turned off).
List<Widget> recurringRows(AppState app, {required bool first}) {
  final list = app.recurringSuggestions();
  if (list.isEmpty) return const [];
  return [
    GroupHead('LOOKS RECURRING', count: list.length, first: first),
    for (final r in list.take(kRecurShown)) RecurringRow(r, key: ValueKey('recur-${r.key}')),
  ];
}

/// "Make it a bill": the quick-add sheet in TASK, on this bill.
void makeRecurringBill(BuildContext context, Recurring r) {
  final app = context.read<AppState>();
  tick();
  openQuickAdd(
    context,
    bill: (
      text: recurBillText(r, app.s.money.currency),
      mcat: r.cat,
      acct: r.acct,
      due: r.next,
      repeat: r.every.repeat,
    ),
  );
}

class RecurringRow extends StatelessWidget {
  final Recurring r;
  const RecurringRow(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    // Amounts hide with net worth, as the account cards do.
    final hidden = app.s.settings.hideNet;
    final amount = hidden ? app.maskedCash : app.cash(r.amount);
    final acct = m.acctOf(r.acct)?.name;
    final when = dueLabel(r.next, nowMs());
    final sub = [recurLabel(r.every), 'next $when', ?acct].join(' · ');
    final said =
        'Looks recurring: ${r.title}, ${hidden ? 'amount hidden' : amount}, ${recurLabel(r.every).toLowerCase()}, '
        'next $when${acct != null ? ', from $acct' : ''}. Seen ${r.count} times.';
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      decoration: BoxDecoration(
        color: pal.row,
        border: Border(bottom: BorderSide(color: pal.rule)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: CatBadge(m.catOf(r.cat), size: 36)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  label: said,
                  excludeSemantics: true,
                  child: _Lines(title: r.title.isEmpty ? m.catOf(r.cat).name : r.title, amount: amount, sub: sub),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SuggestChip(
                      key: ValueKey('recur-bill-${r.key}'),
                      text: 'Make it a bill',
                      semantics: 'Make ${r.title} a bill that repeats ${recurLabel(r.every).toLowerCase()}',
                      icon: Icons.receipt_long_rounded,
                      dense: true,
                      onTap: () => makeRecurringBill(context, r),
                    ),
                    _NotBill(
                      key: ValueKey('recur-no-${r.key}'),
                      title: r.title,
                      onTap: () {
                        tick();
                        app.dismissRecurring(r);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Lines extends StatelessWidget {
  final String title, amount, sub;
  const _Lines({required this.title, required this.amount, required this.sub});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Typo.heading(height: 1.1, color: pal.text),
              ),
            ),
            const SizedBox(width: 10),
            Text(amount, style: Typo.heading(color: pal.text).heavy.num),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Typo.meta(color: pal.sub).strong,
        ),
      ],
    );
  }
}

/// "Not a bill": a quiet text button, a full tap target.
class _NotBill extends StatelessWidget {
  final String title;
  final VoidCallback onTap;
  const _NotBill({super.key, required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: 'Not a bill: stop suggesting $title',
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        child: Center(
          widthFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text('Not a bill', style: Typo.meta(color: Pal.of(context).sub).strong),
          ),
        ),
      ),
    ),
  );
}
