// Money settings sub-page: currency, budget, categories, accounts, sections, alerts, and import/export.
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/budget_import.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'money.dart';
import 'money_pages.dart';
import 'settings_lock_extra.dart';
import 'settings_money_extra.dart';
import 'settings_rows.dart';
import 'widgets.dart';

void openMoneySettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const MoneySettingsPage(), heroId: 'money'));
}

class MoneySettingsPage extends StatefulWidget {
  const MoneySettingsPage({super.key});
  @override
  State<MoneySettingsPage> createState() => _MoneySettingsPageState();
}

class _MoneySettingsPageState extends State<MoneySettingsPage> {
  late final AppState app = context.read<AppState>();

  @override
  void initState() {
    super.initState();
    app.refreshNotify();
  }

  Future<String?> _pickText() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return null;
    return utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
  }

  Future<void> _save(String name, String text, String mime, String done) async {
    try {
      final uri = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: mime);
      if (uri != null) app.showToast(done);
    } on Exception catch (e) {
      debugPrint('Money export error: $e');
      app.showToast('Could not save the file');
    }
  }

  /// Reads a backup from the Budget app (Settings → Back Up Now there) and adds its spending.
  Future<void> _importBudget() async {
    final text = await _pickText();
    if (text == null || !mounted) return;
    final home = app.s.lines.where((l) => l.name.toLowerCase() == 'personal').firstOrNull?.id ?? app.s.lines.first.id;
    final r = readBudgetBackup(text, app.s.money, existingTasks: app.s.tasks.map((t) => t.id).toSet(), lineId: home);
    if (r == null) {
      app.showToast("That isn't a Budget app backup");
      return;
    }
    String n(int k, String one, String many) => '$k ${k == 1 ? one : many}';
    final loans = r.goals.where((g) => g.isLoan).length, goals = r.goals.length - loans;
    final what = [
      n(r.txns.length, 'transaction', 'transactions'),
      if (r.accounts.isNotEmpty) n(r.accounts.length, 'account', 'accounts'),
      if (r.newCats.isNotEmpty) n(r.newCats.length, 'new category', 'new categories'),
      if (r.history.isNotEmpty) '${n(r.history.length, 'month', 'months')} of budgets',
      if (r.bills.isNotEmpty) n(r.bills.length, 'recurring bill', 'recurring bills'),
      if (goals > 0) n(goals, 'goal', 'goals'),
      if (loans > 0) n(loans, 'loan', 'loans'),
      if (r.plans.isNotEmpty) n(r.plans.length, 'trip/event budget', 'trip/event budgets'),
    ].join(', ').replaceFirst(RegExp(r', (?=[^,]*$)'), ' and ');
    final again = app.s.money.txns.any((t) => t.src == kBudgetSrc);
    final ok = await ask<bool>(
      context,
      again ? 'Refresh from Budget?' : 'Import from Budget?',
      'Brings in $what.${again ? ' Entries from your last import are replaced with these; anything you added here stays.' : ''} The Budget app isn’t changed. You can undo right after.',
      [AskBtn(again ? 'Refresh' : 'Import', true, BtnKind.yellow)],
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.importBudget(r);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final st = app.s.settings;
    final m = app.s.money;
    final notifyOn = app.notifyOn;

    return SettingsScaffold(
      title: 'Money',
      heroId: 'money',
      children: [
        SettingsGroup(
          title: 'Budget & accounts',
          first: true,
          children: [
            SettingsValueRow(
              label: 'Currency',
              value: m.currency.trim(),
              onTap: () async {
                final cur = m.currency;
                final x = await pickOption<String>(
                  context,
                  'Currency',
                  [for (final c in {...kCurrencies, cur}) (c, '${c.trim()}   ${fmtMoney(123456, c)}')],
                  cur,
                );
                if (x != null) app.setCurrency(x);
              },
            ),
            SettingsLinkRow(
              label: 'Monthly budget',
              trailing: m.budget > 0 ? app.cash(m.budget) : 'Off',
              onTap: () => openBudgetSheet(context),
            ),
            SettingsLinkRow(
              label: 'Categories & limits',
              onTap: () => openCategories(context),
            ),
            SettingsLinkRow(
              label: 'Accounts',
              trailing: m.accounts.isNotEmpty ? '${m.liveAccounts.length}' : null,
              onTap: () => openAccountsList(context),
            ),
            SettingsLinkRow(
              label: 'Money tab',
              subtitle: 'Sections & order',
              onTap: () => openSectionsPage(context),
            ),
          ],
        ),
        const MoneyExtraSettings(),
        SettingsGroup(
          title: 'Alerts',
          children: [
            if (!notifyOn) const NotificationsOffBanner(),
            SettingsSwitchRow(
              label: 'Bills due',
              subtitle: st.billReminders ? 'Morning heads-up at ${minLabel(st.billTime, use24h: app.use24h)}' : 'Morning heads-up before & on due day',
              value: st.billReminders,
              onChanged: notifyOn ? (v) => app.setMoneyAlert('bills', on: v) : null,
            ),
            if (st.billReminders)
              SettingsValueRow(
                label: 'Bill reminder time',
                value: minLabel(st.billTime, use24h: app.use24h),
                onTap: notifyOn
                    ? () async {
                        final x = await pickTime(context, TimeOfDay(hour: st.billTime ~/ 60, minute: st.billTime % 60));
                        if (x != null) app.setMoneyAlert('bills', minutes: x.hour * 60 + x.minute);
                      }
                    : null,
              ),
            SettingsSwitchRow(
              label: 'Evening log reminder',
              subtitle: st.logReminder ? 'Daily at ${minLabel(st.logTime, use24h: app.use24h)}' : 'Nudge if nothing logged today',
              value: st.logReminder,
              onChanged: notifyOn ? (v) => app.setMoneyAlert('log', on: v) : null,
            ),
            if (st.logReminder)
              SettingsValueRow(
                label: 'Log reminder time',
                value: minLabel(st.logTime, use24h: app.use24h),
                onTap: notifyOn
                    ? () async {
                        final x = await pickTime(context, TimeOfDay(hour: st.logTime ~/ 60, minute: st.logTime % 60));
                        if (x != null) app.setMoneyAlert('log', minutes: x.hour * 60 + x.minute);
                      }
                    : null,
              ),
            SettingsSwitchRow(
              label: 'Budget alerts',
              subtitle: 'At 80% and 100% of limit',
              value: st.budgetAlerts,
              onChanged: notifyOn ? (v) => app.setMoneyAlert('budget', on: v) : null,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Import & export',
          children: [
            SettingsLinkRow(
              label: m.txns.any((t) => t.src == kBudgetSrc) ? 'Refresh from Budget app' : 'Import from Budget app',
              onTap: _importBudget,
            ),
            SettingsLinkRow(
              label: 'Import CSV',
              subtitle: 'Cashew, bank statement…',
              onTap: () => openCsvImport(context),
            ),
            SettingsLinkRow(
              label: 'Export transactions (.csv)',
              onTap: () => _save('subway-board-money-${todayStr()}.csv', moneyCsv(m), 'text/csv', 'Transactions exported'),
            ),
          ],
        ),
        const SettingsLockGroup(),
      ],
    );
  }
}
