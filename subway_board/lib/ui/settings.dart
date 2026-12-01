// Settings hub: Calendar, Tasks and Money area cards, General preferences, Backup link, and About.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/util.dart';
import '../main.dart' show palFor;
import '../services/widget_bridge.dart';
import 'accent.dart';
import 'haptics.dart';
import 'motion.dart';
import 'settings_backup.dart';
import 'settings_calendar.dart';
import 'settings_money.dart';
import 'settings_rows.dart';
import 'settings_tasks.dart';
import 'theme.dart';
import 'widgets.dart';

const kAppVersion = '2.6.0';

void openSettings(BuildContext context) {
  final pal = Pal.of(context);
  final hasOuterPal = Navigator.of(context).context.dependOnInheritedWidgetOfExactType<PalScope>() != null;
  final reduce = MediaQuery.disableAnimationsOf(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: reduce ? const Duration(milliseconds: 140) : Motion.smoothDur,
      reverseTransitionDuration: reduce ? const Duration(milliseconds: 120) : const Duration(milliseconds: 320),
      pageBuilder: (ctx, _, _) {
        if (hasOuterPal) return const SettingsPage();
        final theme = ctx.select<AppState, String>((a) => a.s.settings.theme);
        return PalScope(
          pal: palFor(theme, ctx).light == pal.light ? pal : palFor(theme, ctx),
          child: const SettingsPage(),
        );
      },
      // Slides up like an iOS sheet on a no-bounce spring; leaves on an ease-in.
      transitionsBuilder: (ctx, anim, _, child) {
        if (MediaQuery.disableAnimationsOf(ctx)) return FadeTransition(opacity: anim, child: child);
        return SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Motion.smooth, reverseCurve: Curves.easeInCubic)),
          child: child,
        );
      },
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshNotify();
  }

  String _calendarSummary(AppState app) {
    final st = app.s.settings;
    final sync = switch (st.mode) {
      'api' =>
        app.gConnected
            ? (st.lastSyncError.isNotEmpty
                  ? 'Google · sync error'
                  : (st.lastSync > 0
                        ? 'Google · synced ${fmtT(st.lastSync, use24h: app.use24h)}'
                        : 'Google · connected'))
            : 'Google · not connected',
      'ical' =>
        st.lastSync > 0
            ? 'iCal · synced ${fmtT(st.lastSync, use24h: app.use24h)}'
            : 'iCal · ${st.feeds.length} link${st.feeds.length == 1 ? '' : 's'}',
      _ => 'This device only',
    };
    final lines = '${app.s.lines.length} line${app.s.lines.length == 1 ? '' : 's'}';
    return '$sync · $lines';
  }

  String _tasksSummary(AppState app) {
    final sort = app.taskSort == 'prio' ? 'Sorted by priority' : 'Sorted by due date';
    final done = app.s.tasks.where((t) => t.done).length;
    final open = app.s.tasks.where((t) => !t.done).length;
    final tail = done > 0 ? '$done completed' : '$open open';
    return '$sort · $tail';
  }

  String _moneySummary(AppState app) {
    final m = app.s.money;
    final cur = m.currency.trim();
    final budget = m.budget > 0 ? 'budget ${app.cash(m.budget)}' : 'no budget';
    final accts = '${m.liveAccounts.length} account${m.liveAccounts.length == 1 ? '' : 's'}';
    return '$cur · $budget · $accts';
  }

  String _backupSummary(AppState app) {
    final st = app.s.settings;
    if (st.autoBackup && st.backupUri.isNotEmpty) {
      return st.backupName.isNotEmpty ? 'Daily · ${st.backupName}' : 'Daily';
    }
    return 'Off';
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.watch<AppState>();
    final st = app.s.settings;
    const themes = [('system', 'Match phone'), ('dark', 'Dark'), ('light', 'Light')];
    final accentName = accentPresetName(app.accentPick);

    return SettingsScaffold(
      title: 'Settings',
      hub: true,
      children: [
        _AreaCard(
          heroId: 'calendar',
          icon: 'cal',
          title: 'Calendar',
          summary: _calendarSummary(app),
          onTap: () => openCalendarSettings(context),
        ),
        const SizedBox(height: 10),
        _AreaCard(
          heroId: 'tasks',
          icon: 'tasks',
          title: 'Tasks',
          summary: _tasksSummary(app),
          onTap: () => openTasksSettings(context),
        ),
        const SizedBox(height: 10),
        _AreaCard(
          heroId: 'money',
          icon: 'money',
          title: 'Money',
          summary: _moneySummary(app),
          onTap: () => openMoneySettings(context),
        ),
        SettingsGroup(
          title: 'General',
          children: [
            SettingsValueRow(
              label: 'Appearance',
              value: themes.firstWhere((t) => t.$1 == st.theme).$2,
              onTap: () async {
                final x = await pickOption<String>(context, 'Appearance', themes, st.theme);
                if (x != null) app.setTheme(x);
              },
            ),
            SettingsValueRow(
              label: 'Accent colour',
              value: accentName,
              valueLeading: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: kYellow, shape: BoxShape.circle),
              ),
              onTap: () => openAccentPicker(context),
            ),
            SettingsSwitchRow(
              label: 'Vibration',
              value: st.haptics,
              onChanged: (v) {
                hapticsOn = v;
                app.setHaptics(v);
              },
            ),
            SettingsSwitchRow(
              label: 'Notifications',
              subtitle: app.notifyOn ? 'Event, task and money alerts' : 'All alerts paused',
              value: app.notifyOn,
              onChanged: (v) async {
                final ok = await app.setNotify(v);
                if (v && !ok) app.showToast('Notifications are blocked in phone settings');
                await app.refreshNotify();
              },
            ),
            SettingsLinkRow(
              label: 'Add widget to home screen',
              onTap: () async {
                if (!await WidgetBridge.pin()) app.showToast('Long-press your home screen → Widgets → Subway Board');
              },
            ),
            SettingsLinkRow(
              label: 'Backup & restore',
              trailing: _backupSummary(app),
              onTap: () => openBackupSettings(context),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 22),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.panelRule),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Subway Board', style: cond(18, FontWeight.w800, color: pal.ink)),
                      const SizedBox(height: 2),
                      Text(
                        'Calendar, tasks and money on one departure board.',
                        style: inter(12.5, FontWeight.w500, color: pal.label),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text('v$kAppVersion', style: cond(15, FontWeight.w800, ls: .06, color: pal.accentInk)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AreaCard extends StatelessWidget {
  final String heroId, icon, title, summary;
  final VoidCallback onTap;
  const _AreaCard({
    required this.heroId,
    required this.icon,
    required this.title,
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      label: '$title, $summary',
      excludeSemantics: true,
      child: Pressable(
        scale: .98,
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: HeroMode(
                enabled: !reduce,
                child: Hero(
                  tag: 'settings-surface-$heroId',
                  createRectTween: (begin, end) => MaterialRectArcTween(begin: begin, end: end),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pal.panel,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: pal.panelRule),
                    ),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 72),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(12)),
                      child: SvgIcon(icon, color: pal.accentInk),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HeroMode(
                            enabled: !reduce,
                            child: Hero(
                              tag: 'settings-title-$heroId',
                              child: Material(
                                type: MaterialType.transparency,
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: cond(22, FontWeight.w800, color: pal.ink),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: Duration(milliseconds: reduce ? 120 : 240),
                            switchInCurve: Motion.smooth,
                            switchOutCurve: Curves.easeOut,
                            layoutBuilder: (cur, prev) =>
                                Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                            child: Text(
                              summary,
                              key: ValueKey(summary),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: inter(13, FontWeight.w500, color: pal.label),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 24, color: pal.placeholder),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings gear used on the Board and Lines headers.
class GearButton extends StatelessWidget {
  const GearButton({super.key});
  @override
  Widget build(BuildContext context) =>
      CircleBtn(label: 'Settings', onTap: () => openSettings(context), child: const SvgIcon('gear'));
}
