// Extra Money settings group: default spend account, budget cycle start day, hide amounts by
// default, recurring spend suggestions, and the low-balance bill warning with how far ahead it looks.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/bill_warnings.dart';
import '../core/money.dart';
import '../core/util.dart';
import 'pickers.dart';
import 'settings_rows.dart';
import 'widgets.dart';

String _ordinal(int n) {
  if (n >= 11 && n <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

String _days(int d) => d == 1 ? '1 day' : '$d days';

class MoneyExtraSettings extends StatelessWidget {
  const MoneyExtraSettings({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.clockRev));
    final app = context.read<AppState>();
    final m = app.s.money;
    final now = nowMs();
    final startDay = app.moneyPrefs.budgetStartDay;
    final curCycle = cycleMonth(now, startDay: startDay);
    final spendAcct = app.moneyPrefs.defaultSpendAcct;
    final spendAcctName = spendAcct.isEmpty
        ? 'Learned from history'
        : (m.acctOf(spendAcct)?.name ?? 'Learned from history');

    return SettingsGroup(
      title: 'Preferences',
      children: [
        SettingsValueRow(
          label: 'Default spend account',
          subtitle: spendAcct.isEmpty ? 'Uses title & category history' : 'Used when title has no history',
          value: spendAcctName,
          onTap: () async {
            final x = await pickOption<String>(context, 'Default spend account', [
              ('', 'Learned from history'),
              for (final a in m.liveAccounts) (a.id, acctText(m, a.id)),
            ], spendAcct);
            if (x != null) app.moneyPrefs.setDefaultSpendAcct(x);
          },
        ),
        SettingsValueRow(
          label: 'Budget month starts',
          subtitle: startDay > 1
              ? 'Current: ${cycleLabel(curCycle, startDay: startDay)}'
              : 'Calendar month (1st to end)',
          value: startDay == 1 ? '1st (calendar)' : _ordinal(startDay),
          onTap: () async {
            final x = await pickOption<int>(context, 'Budget month starts on', [
              for (var d = 1; d <= 28; d++)
                (
                  d,
                  d == 1
                      ? '1st (calendar month)'
                      : '${_ordinal(d)} · ${cycleLabel(cycleMonth(now, startDay: d), startDay: d)}',
                ),
            ], startDay);
            if (x != null) app.moneyPrefs.setBudgetStartDay(x);
          },
        ),
        SettingsSwitchRow(
          label: 'Hide net worth by default',
          subtitle: 'Net worth & account balances stay masked until you tap',
          value: app.moneyPrefs.hideAmountsByDefault,
          onChanged: app.moneyPrefs.setHideAmountsByDefault,
        ),
        ..._recurRows(app),
        SettingsSwitchRow(
          label: 'Low-balance bill warning',
          subtitle: 'On a bill its account can’t cover · cards and loans aren’t checked',
          value: app.moneyPrefs.lowBalWarn,
          onChanged: app.moneyPrefs.setLowBalWarn,
        ),
        if (app.moneyPrefs.lowBalWarn || app.moneyPrefs.lowBalNotify)
          SettingsValueRow(
            label: 'Check bills due within',
            value: _days(app.moneyPrefs.lowBalDays),
            onTap: () async {
              final x = await pickOption<int>(context, 'Check bills due within', [
                for (final d in kLowBalDays) (d, _days(d)),
              ], app.moneyPrefs.lowBalDays);
              if (x != null) app.moneyPrefs.setLowBalDays(x);
            },
          ),
      ],
    );
  }
}

/// The recurring-spend suggestions switch, and a way to bring back the ones dismissed.
List<Widget> _recurRows(AppState app) => [
  SettingsSwitchRow(
    label: 'Spot recurring spends',
    subtitle: 'Offer to make regular spends bills, on the Money tab',
    value: app.moneyPrefs.recurOn,
    onChanged: app.moneyPrefs.setRecurOn,
  ),
  if (app.moneyPrefs.recurOn && app.moneyPrefs.recurNo.isNotEmpty)
    SettingsValueRow(
      label: 'Dismissed as not a bill',
      subtitle: 'Tap to suggest them again',
      value: '${app.moneyPrefs.recurNo.length}',
      onTap: app.moneyPrefs.clearRecurNo,
    ),
];
