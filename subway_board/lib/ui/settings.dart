// Settings: calendar links, alerts, appearance, import/export/backup.
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/util.dart';
import '../services/google_auth.dart';
import '../services/widget_bridge.dart';
import 'lines.dart';
import 'money.dart';
import 'money_pages.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/budget_import.dart';
import 'accent.dart';
import 'haptics.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

const kAppVersion = '2.5.0';

void openSettings(BuildContext context) {
  final pal = Pal.of(context);
  Navigator.of(context).push(PageRouteBuilder<void>(
    transitionDuration: Motion.smoothDur,
    reverseTransitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, _, _) => PalScope(pal: pal, child: const SettingsPage()),
    // Slides up like an iOS sheet on a no-bounce spring; leaves on an ease-in.
    transitionsBuilder: (_, anim, _, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .animate(CurvedAnimation(parent: anim, curve: Motion.smooth, reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  ));
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final AppState app = context.read<AppState>();
  late String mode = app.s.settings.mode;
  late final _feeds = TextEditingController(text: app.s.settings.feeds.map((f) => f.url).join('\n'));
  late final _client = TextEditingController(text: app.s.settings.clientId);
  bool _connecting = false;
  bool _notifyOn = false;

  @override
  void initState() {
    super.initState();
    _feeds.addListener(_onSyncFieldChanged);
    _client.addListener(_onSyncFieldChanged);
    _refreshNotify();
  }

  void _onSyncFieldChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refreshNotify() async {
    final ok = app.s.settings.notify && await app.alerts.enabled();
    if (mounted) setState(() => _notifyOn = ok);
  }

  @override
  void dispose() {
    _feeds.removeListener(_onSyncFieldChanged);
    _client.removeListener(_onSyncFieldChanged);
    _feeds.dispose();
    _client.dispose();
    super.dispose();
  }

  List<String> get _urls => _feeds.text.split(RegExp(r'\s+')).map((u) => u.trim()).where((u) => u.isNotEmpty).toList();

  bool get _syncDirty {
    final st = app.s.settings;
    return mode != st.mode ||
        _urls.join('\n') != st.feeds.map((f) => f.url).join('\n') ||
        _client.text.trim() != st.clientId;
  }

  Future<void> _saveSync() async {
    var removeOld = false;
    final n = app.pendingModeSwitchCount(mode);
    if (n > 0) {
      removeOld = await ask<bool>(context, 'Switch sync method?', 'Remove the $n events from your previous sync? They stay in Google Calendar.',
              const [AskBtn('Remove them', true)]) ==
          true;
      if (!mounted) return;
    }
    app.applySync(mode, _urls, _client.text, removeOld: removeOld);
    final st = app.s.settings;
    if (st.mode == 'none') {
      Navigator.pop(context);
      app.boardEpoch++;
      app.showToast('Saved');
      return;
    }
    if (st.mode == 'ical' && st.feeds.isEmpty) {
      app.showToast('Add an iCal link first');
      return;
    }
    if (st.mode == 'api' && app.clientId.isEmpty) {
      app.showToast('Paste your OAuth Client ID first');
      return;
    }
    await app.runSync(manual: true);
    if (!mounted) return;
    if (st.lastSyncError.isEmpty) {
      Navigator.pop(context);
      app.boardEpoch++;
      app.showToast('Synced · ${st.lastSyncMsg}');
    }
  }

  Future<void> _connect() async {
    if (kGoogleClientId.isEmpty && _client.text.trim().isEmpty) {
      app.showToast('Paste your OAuth Client ID first');
      return;
    }
    app.applySync(mode, _urls, _client.text);
    setState(() => _connecting = true);
    try {
      await app.connectGoogle();
      app.showToast('Connected to Google');
    } catch (e) {
      debugPrint('Google connect error: $e');
      app.showToast('Could not connect to Google. Try again.');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _disconnect() async {
    await app.disconnectGoogle();
    app.showToast('Disconnected');
  }

  Future<String?> _pickText() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return null;
    return utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
  }

  Future<void> _importIcs() async {
    final text = await _pickText();
    if (text == null || !mounted) return;
    if (!RegExp('BEGIN:VCALENDAR', caseSensitive: false).hasMatch(text)) {
      app.showToast("That isn't an .ics calendar file");
      return;
    }
    final r = app.importIcs(text);
    Navigator.pop(context);
    app.showToast('Imported ${r.added} new, ${r.updated} updated');
  }

  Future<void> _save(String name, String text, String mime, String done) async {
    try {
      final uri = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: mime);
      if (uri != null) app.showToast(done);
    } catch (e) {
      debugPrint('Settings file save error: $e');
      app.showToast('Could not save the file');
    }
  }

  Future<void> _restore() async {
    final text = await _pickText();
    if (text == null || !mounted) return;
    final b = app.readBackup(text);
    if (b == null) {
      app.showToast("That isn't a Subway Board backup");
      return;
    }
    final (state, at) = b;
    final when = at == null ? '' : DateTime.tryParse(at)?.toLocal();
    final ok = await ask<bool>(
      context,
      'Restore backup?',
      'This replaces everything on this device with the backup${when is DateTime ? ' from ${monthDay(when.millisecondsSinceEpoch)} ${when.year}, ${fmtT(when.millisecondsSinceEpoch, use24h: app.use24h)}' : ''}.',
      const [AskBtn('Replace with backup', true, BtnKind.red)],
    );
    if (ok != true || !mounted) return;
    Navigator.pop(context);
    app.restoreBackup(state);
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
    Navigator.pop(context);
    app.importBudget(r);
  }

  Future<void> _googleImport() async {
    final r = await showSheet<MergeResult>(context, (_) => const _GoogleImportSheet());
    if (r == null || !mounted) return;
    Navigator.pop(context);
    app.switchTab('board');
    app.showToast('Imported ${r.added} new, ${r.updated} updated');
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    context.watch<AppState>();
    final st = app.s.settings;
    final pad = MediaQuery.paddingOf(context);

    Widget sec(String t, {bool first = false}) => Padding(
          padding: EdgeInsets.only(top: first ? 16 : 28, bottom: 2),
          child: Text(t.toUpperCase(), style: cond(15, FontWeight.w800, ls: .08, color: pal.label)),
        );
    Widget fr(String label, Widget control, {bool enabled = true}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.panelRule))),
          child: Row(children: [
            Expanded(child: Text(label, style: inter(16, FontWeight.w500, color: enabled ? pal.rowLabel : pal.placeholder))),
            const SizedBox(width: 10),
            // A switch is small: the label gets the rest of the row instead of
            // wrapping at a third of it. Pickers keep two thirds.
            if (control is PillSwitch) control else Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: control)),
          ]),
        );
    Widget chip(String text, VoidCallback? onTap) => Semantics(
          button: onTap != null,
          label: text,
          excludeSemantics: true,
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: Pressable(
              scale: .96,
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
                child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(15, FontWeight.w500, color: onTap == null ? pal.placeholder : pal.ink)),
              ),
            ),
          ),
        );
    Widget go(String label, VoidCallback onTap) => InkWell(
          onTap: tapped(onTap),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.panelRule))),
            child: Row(children: [
              Expanded(child: Text(label, style: inter(16, FontWeight.w500, color: pal.rowLabel))),
              Icon(Icons.chevron_right_rounded, size: 24, color: pal.placeholder),
            ]),
          ),
        );

    String? status;
    Color statusColor = pal.label;
    if (mode == st.mode && mode != 'none') {
      if (app.syncing) {
        status = 'Syncing…';
      } else if (st.lastSyncError.isNotEmpty) {
        status = '⚠ ${st.lastSyncError}';
        statusColor = pal.red;
      } else if (st.lastSync > 0) {
        status = '✓ Synced ${fmtT(st.lastSync, use24h: app.use24h)} · ${st.lastSyncMsg}';
        statusColor = pal.green;
      }
    }
    if (mode == 'api') {
      final who = app.google.email;
      final c = app.gConnected ? '● Connected${who != null ? ' as $who' : ''}' : '○ Not connected';
      status = status == null ? c : '$c · $status';
    }

    // Two-way Google sync uses the app's built-in Google client.
    final modes = [
      ('none', 'Off: this device only'),
      ('ical', 'Calendar links (read-only)'),
      ('api', 'Google Calendar (two-way)'),
    ];
    const themes = [('system', 'Match phone'), ('dark', 'Dark'), ('light', 'Light')];
    const sorts = [('due', 'Due date'), ('prio', 'Priority')];
    final hidden = app.hiddenCount;
    final doneTasks = app.s.tasks.where((t) => t.done).length;
    final accentName = accentPresetName(app.accentPick);
    final syncDirty = _syncDirty;
    final syncCanTap = !app.syncing && (syncDirty || mode != 'none');
    final syncBtnLabel = app.syncing
        ? 'SYNCING…'
        : (syncDirty
            ? (mode == 'none' ? 'APPLY SYNC SETTINGS' : 'APPLY & SYNC NOW')
            : (mode == 'none' ? 'SYNC OFF' : 'SYNC NOW'));

    return Scaffold(
      backgroundColor: pal.bg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 10 + pad.top, 18, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const PageHead(
                title: 'Settings',
                trailing: CloseCircleBtn(),
              ),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: pal.panel, borderRadius: const BorderRadius.vertical(top: Radius.circular(16))),
                  child: ListView(padding: EdgeInsets.fromLTRB(18, 0, 18, 28 + pad.bottom), children: [
                    sec('Display', first: true),
                    fr(
                      'Appearance',
                      chip(themes.firstWhere((t) => t.$1 == st.theme).$2, () async {
                        final x = await pickOption<String>(context, 'Appearance', themes, st.theme);
                        if (x != null) app.setTheme(x);
                      }),
                    ),
                    fr(
                      'Accent colour',
                      Semantics(
                        button: true,
                        label: 'Accent colour, $accentName. Change',
                        excludeSemantics: true,
                        child: Pressable(
                          onTap: () => openAccentPicker(context),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48),
                            padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                            decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(width: 22, height: 22, decoration: BoxDecoration(color: kYellow, shape: BoxShape.circle)),
                              const SizedBox(width: 8),
                              Text(accentName, style: inter(15, FontWeight.w500, color: pal.ink)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                    fr(
                      'Vibration',
                      PillSwitch(
                        value: st.haptics,
                        onChanged: (v) {
                          hapticsOn = v;
                          app.setHaptics(v);
                        },
                      ),
                    ),
                    go('Add widget to home screen', () async {
                      if (!await WidgetBridge.pin()) app.showToast('Long-press your home screen → Widgets → Subway Board');
                    }),

                    sec('Board'),
                    go('Lines · ${app.s.lines.length}', () => openLinesPage(context)),
                    fr(
                      'Default event reminder',
                      chip(kRemind[st.remindDefault]!, () async {
                        final x = await pickOption<int>(context, 'Default reminder', kRemind.entries.map((e) => (e.key, e.value)).toList(), st.remindDefault);
                        if (x != null) app.setRemindDefault(x);
                      }),
                    ),
                    if (hidden > 0)
                      go('Restore $hidden hidden event${hidden > 1 ? 's' : ''}', () {
                        app.restoreHidden();
                        app.showToast(st.mode == 'none' ? 'Hidden events return when you import again' : 'Hidden events return on next sync');
                      }),

                    sec('Tasks'),
                    fr(
                      'Default sort',
                      chip(sorts.firstWhere((s) => s.$1 == app.taskSort).$2, () async {
                        final x = await pickOption<String>(context, 'Default sort', sorts, app.taskSort);
                        if (x != null) app.taskSort = x;
                      }),
                    ),
                    if (doneTasks > 0)
                      go('Clear $doneTasks completed task${doneTasks > 1 ? 's' : ''}', () async {
                        final ok = await ask<bool>(
                          context,
                          'Clear completed tasks?',
                          'Removes $doneTasks completed task${doneTasks > 1 ? 's' : ''} from your history.',
                          const [AskBtn('Clear completed', true, BtnKind.red)],
                        );
                        if (ok == true) app.clearCompleted();
                      }),

                    sec('Money'),
                    fr(
                      'Currency',
                      chip(app.s.money.currency.trim(), () async {
                        final cur = app.s.money.currency;
                        final x = await pickOption<String>(context, 'Currency', [for (final c in {...kCurrencies, cur}) (c, '${c.trim()}   ${fmtMoney(123456, c)}')], cur);
                        if (x != null) app.setCurrency(x);
                      }),
                    ),
                    go('Monthly budget${app.s.money.budget > 0 ? ' · ${app.cash(app.s.money.budget)}' : ''}', () => openBudgetSheet(context)),
                    go('Categories & limits', () => openCategories(context)),
                    go('Accounts${app.s.money.accounts.isNotEmpty ? ' · ${app.s.money.liveAccounts.length}' : ''}', () => openAccountsList(context)),
                    go('Money tab: sections & order', () => openSectionsPage(context)),

                    sec('Notifications'),
                    fr(
                      'Notifications',
                      PillSwitch(
                        value: _notifyOn,
                        onChanged: (v) async {
                          final ok = await app.setNotify(v);
                          if (v && !ok) app.showToast('Notifications are blocked in phone settings');
                          await _refreshNotify();
                        },
                      ),
                    ),
                    fr('Chime (while app is open)', PillSwitch(value: st.sound, onChanged: app.setSound)),
                    fr(
                      'Bills due',
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (st.billReminders)
                          Flexible(
                            fit: FlexFit.loose,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: chip(
                                minLabel(st.billTime, use24h: app.use24h),
                                _notifyOn
                                    ? () async {
                                        final x = await pickTime(context, TimeOfDay(hour: st.billTime ~/ 60, minute: st.billTime % 60));
                                        if (x != null) app.setMoneyAlert('bills', minutes: x.hour * 60 + x.minute);
                                      }
                                    : null,
                              ),
                            ),
                          ),
                        PillSwitch(value: st.billReminders, onChanged: _notifyOn ? (v) => app.setMoneyAlert('bills', on: v) : null),
                      ]),
                      enabled: _notifyOn,
                    ),
                    fr(
                      'Evening log reminder',
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (st.logReminder)
                          Flexible(
                            fit: FlexFit.loose,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: chip(
                                minLabel(st.logTime, use24h: app.use24h),
                                _notifyOn
                                    ? () async {
                                        final x = await pickTime(context, TimeOfDay(hour: st.logTime ~/ 60, minute: st.logTime % 60));
                                        if (x != null) app.setMoneyAlert('log', minutes: x.hour * 60 + x.minute);
                                      }
                                    : null,
                              ),
                            ),
                          ),
                        PillSwitch(value: st.logReminder, onChanged: _notifyOn ? (v) => app.setMoneyAlert('log', on: v) : null),
                      ]),
                      enabled: _notifyOn,
                    ),
                    fr(
                      'Budget alerts (80% and 100%)',
                      PillSwitch(value: st.budgetAlerts, onChanged: _notifyOn ? (v) => app.setMoneyAlert('budget', on: v) : null),
                      enabled: _notifyOn,
                    ),
                    if (!_notifyOn)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Turn on Notifications above to set bill, evening log, and budget alerts.',
                            style: inter(12, FontWeight.w500, height: 1.45, color: pal.label)),
                      ),

                    sec('Sync & backup'),
                    fr(
                      'Calendar sync',
                      chip(modes.firstWhere((m) => m.$1 == mode).$2, () async {
                        final x = await pickOption<String>(context, 'Sync', modes, mode);
                        if (x != null) setState(() => mode = x);
                      }),
                    ),
                    if (mode == 'ical')
                      Container(
                        padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.panelRule))),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('ICAL LINKS, ONE PER LINE', style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
                          const SizedBox(height: 8),
                          SheetField(controller: _feeds, hint: 'https://calendar.google.com/calendar/ical/…/basic.ics', maxLines: 5, keyboard: TextInputType.url),
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text('Checked every 10 minutes while the app is open. Events from these links are read-only here.',
                                style: inter(12, FontWeight.w500, height: 1.45, color: pal.label)),
                          ),
                        ]),
                      ),
                    if (mode == 'api') ...[
                      if (kGoogleClientId.isEmpty)
                        Container(
                          padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.panelRule))),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text('GOOGLE CLIENT ID', style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
                            const SizedBox(height: 8),
                            SheetField(controller: _client, hint: '…apps.googleusercontent.com'),
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                  'Enter your Google Client ID if you use a custom sync setup.',
                                  style: inter(12, FontWeight.w500, height: 1.45, color: pal.label)),
                            ),
                          ]),
                        ),
                      if (kGoogleClientId.isNotEmpty && !app.gConnected)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text('Sign in to see and edit your Google Calendar events here. Changes sync both ways.',
                              style: inter(12, FontWeight.w500, height: 1.45, color: pal.label)),
                        ),
                      go(_connecting ? 'Connecting…' : (app.gConnected ? 'Reconnect' : 'Sign in with Google'), _connecting ? () {} : _connect),
                      if (app.gConnected) go('Disconnect', _disconnect),
                      if (st.calendars.isNotEmpty) ...[
                        sec('Show calendars'),
                        for (final c in st.calendars)
                          InkWell(
                            onTap: tapped(c.id == st.defaultCalId ? null : () => app.setCalendarEnabled(c.id, !c.enabled)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(children: [
                                Icon(c.enabled || c.id == st.defaultCalId ? Icons.check_box : Icons.check_box_outline_blank,
                                    size: 22, color: c.id == st.defaultCalId ? pal.placeholder : pal.accentInk),
                                const SizedBox(width: 10),
                                Expanded(child: Text(c.name, style: inter(15, FontWeight.w500, color: pal.ink))),
                              ]),
                            ),
                          ),
                      ],
                    ],
                    if (status != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(status, style: inter(13, FontWeight.w600, height: 1.4, color: statusColor)),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Opacity(
                        opacity: syncCanTap ? 1 : .45,
                        child: Material(
                          color: syncCanTap ? kYellow : pal.field,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: syncCanTap ? tapped(_saveSync) : null,
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              alignment: Alignment.center,
                              child: Text(syncBtnLabel,
                                  style: cond(15, FontWeight.w800, ls: .06, color: syncCanTap ? pal.onAccent : pal.sub)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 6),
                      child: Text(
                        'Applies calendar sync changes above. All other settings save automatically.',
                        style: inter(12, FontWeight.w500, height: 1.4, color: pal.label),
                      ),
                    ),
                    fr(
                      'Auto-backup daily',
                      PillSwitch(
                        value: st.autoBackup && st.backupUri.isNotEmpty,
                        onChanged: (v) async {
                          if (v && st.backupUri.isEmpty) {
                            await app.chooseBackupFile();
                          } else {
                            app.setAutoBackup(v);
                          }
                        },
                      ),
                    ),
                    go(st.backupUri.isEmpty ? 'Choose auto-backup file' : 'Auto-backup file · ${st.backupName}', app.chooseBackupFile),
                    if (st.backupUri.isNotEmpty)
                      go(app.backingUp ? 'Backing up…' : 'Update auto-backup now', () async {
                        if (await app.backupNow()) app.showToast('Backed up to ${st.backupName}');
                      }),
                    go('Save backup file (.json)', () => _save('subway-board-backup-${todayStr()}.json', app.backupJson(), 'application/json', 'Backup saved')),
                    go('Restore from backup', _restore),
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        app.backupError.isNotEmpty
                            ? '⚠ ${app.backupError}'
                            : [
                                if (st.lastBackup > 0)
                                  'Last auto-backup ${dueLabel(dstr(st.lastBackup), nowMs()).toLowerCase()} at ${fmtT(st.lastBackup, use24h: app.use24h)}${st.backupName.isNotEmpty ? ' to ${st.backupName}' : ''}.',
                                'Auto-backup overwrites one chosen file daily (for example in Google Drive). Local snapshots of the last 7 days are also kept on this device.',
                              ].join(' '),
                        style: inter(12, FontWeight.w500, height: 1.45, color: app.backupError.isNotEmpty ? pal.red : pal.label),
                      ),
                    ),

                    sec('Import & export'),
                    go(app.s.money.txns.any((t) => t.src == kBudgetSrc) ? 'Refresh from Budget app' : 'Import from Budget app', _importBudget),
                    go('Import CSV (Cashew, bank statement…)', () => openCsvImport(context)),
                    go('Export transactions (.csv)', () => _save('subway-board-money-${todayStr()}.csv', moneyCsv(app.s.money), 'text/csv', 'Transactions exported')),
                    go('Import a calendar link', _googleImport),
                    go('Import .ics file', _importIcs),
                    go('Export .ics file', () => _save('subway-board.ics', app.exportIcsText(), 'text/calendar', 'Calendar exported')),

                    sec('About'),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(12)),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('Subway Board', style: cond(18, FontWeight.w800, color: pal.ink)),
                              const SizedBox(height: 2),
                              Text('Calendar, tasks and money on one departure board.', style: inter(12.5, FontWeight.w500, color: pal.label)),
                            ]),
                          ),
                          const SizedBox(width: 12),
                          Text('v$kAppVersion', style: cond(15, FontWeight.w800, ls: .06, color: pal.accentInk)),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One-time copy of a Google Calendar using its secret iCal address.
class _GoogleImportSheet extends StatefulWidget {
  const _GoogleImportSheet();
  @override
  State<_GoogleImportSheet> createState() => _GoogleImportSheetState();
}

class _GoogleImportSheetState extends State<_GoogleImportSheet> {
  final _url = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final app = context.read<AppState>();
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Paste the secret address first');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await app.importFromUrl(url);
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      debugPrint('Google iCal import error: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not import from that link. Check the address and internet connection.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final hint = inter(14, FontWeight.w500, height: 1.5, color: pal.label);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetHead('Import Google'),
      Text('Copies your Google Calendar events onto the board once. Later changes in Google won’t show up here until you import again.', style: hint),
      const SizedBox(height: 12),
      Text('1. Open calendar.google.com on a computer\n'
          '2. Settings → pick your calendar under “Settings for my calendars”\n'
          '3. Integrate calendar → copy “Secret address in iCal format”\n'
          '4. Paste it below', style: hint),
      const SizedBox(height: 14),
      SheetField(controller: _url, hint: 'https://calendar.google.com/calendar/ical/…/basic.ics', maxLines: 3, keyboard: TextInputType.url),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('Keep this address private: anyone with it can read the calendar. It is used once and not stored.',
            style: inter(12, FontWeight.w500, height: 1.45, color: pal.label)),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: inter(13, FontWeight.w600, color: pal.red))),
      SheetBtn(_busy ? 'Importing…' : 'Import', kind: BtnKind.yellow, onTap: _busy ? null : _go),
    ]);
  }
}
