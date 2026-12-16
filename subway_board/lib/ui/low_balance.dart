// The low-balance warning on a bill's row (Tasks, Today, Money's upcoming
// bills): its account can't cover it, after earlier bills from the same account.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/bill_warnings.dart';
import 'theme.dart';

/// "⚠ Low balance · HDFC ₹8,000 · ₹4,000 short" under a bill's title. The
/// balance and shortfall are left out while balances are hidden (Hide net
/// worth, or Today's amounts masked).
class LowBalanceNote extends StatelessWidget {
  final LowBalance warning;
  const LowBalanceNote(this.warning, {super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final hidden = app.s.settings.hideNet || app.todayAmountsHidden;
    final cur = app.s.money.currency;
    final w = warning;
    final spoken = hidden
        ? 'Warning: low balance. ${w.acct.name} may not cover this bill.'
        : 'Warning: low balance. ${w.acct.name} has ${app.cash(w.balance)}'
              '${w.ahead > 0 ? ', ${app.cash(w.ahead)} of it for earlier bills' : ''}; '
              '${app.cash(w.short)} short.';
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Row(
        key: ValueKey('lowbal-${w.key}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.warning_amber_rounded, size: 16, color: pal.amber),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              lowBalanceLine(w, cur, hidden: hidden),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Typo.meta(color: pal.amber).strong,
            ),
          ),
        ],
      ),
    );
  }
}
