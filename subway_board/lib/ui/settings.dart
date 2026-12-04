// Settings hub: Calendar, Tasks and Money area cards, General (Look & feel,
// notifications, backup, tips), and Check for updates with the version.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/util.dart';
import '../main.dart' show palFor;
import 'motion.dart';
import 'settings_about.dart';
import 'settings_backup.dart';
import 'settings_calendar.dart';
import 'settings_health.dart';
import 'settings_look.dart';
import 'settings_money.dart';
import 'settings_rows.dart';
import 'settings_tasks.dart';
import 'settings_tips.dart';
import 'theme.dart';
import 'toast.dart';
import 'widgets.dart';

export 'settings_about.dart' show kAppVersion;

void openSettings(BuildContext context) {
  final pal = Pal.of(context);
  final hasOuterPal = Navigator.of(context).context.dependOnInheritedWidgetOfExactType<PalScope>() != null;
  final reduce = MediaQuery.disableAnimationsOf(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: reduce ? Motion.reduced : Motion.smoothDur,
      reverseTransitionDuration: reduce ? Motion.reduced : const Duration(milliseconds: 320),
      pageBuilder: (ctx, _, _) {
        if (hasOuterPal) return BackScrub(child: withToasts(const SettingsPage()));
        final theme = ctx.select<AppState, String>((a) => a.s.settings.theme);
        return BackScrub(
          child: PalScope(
            pal: palFor(theme, ctx).light == pal.light ? pal : palFor(theme, ctx),
            child: withToasts(const SettingsPage()),
          ),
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
        app.sync.connected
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
    context.select<AppState, Object>((a) => (a.dataRev, a.notifyOn, a.sync.connected, a.taskSort, a.use24h));
    final app = context.read<AppState>();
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
        _general(app),
      ],
    );
  }

  /// Look & feel, notifications, backups, tips, stability and updates: one
  /// row each, in one group, so the hub
  /// fits on one screen (the rows they stand for are a tap further in).
  Widget _general(AppState app) => SettingsGroup(
    title: 'General',
    children: [
      // The theme by name and the accent as its dot ("Match phone ●"): both
      // names together don't fit beside the label.
      SettingsValueRow(
        label: 'Look & feel',
        value: lookSummary(app),
        valueLeading: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(color: Pal.of(context).accent, shape: BoxShape.circle),
        ),
        onTap: () => openLookSettings(context),
      ),
      SettingsSwitchRow(
        label: 'Notifications',
        subtitle: app.notifyOn ? null : 'All alerts paused',
        value: app.notifyOn,
        onChanged: (v) async {
          final ok = await app.setNotify(v);
          if (v && !ok) app.showToast('Notifications are blocked in phone settings');
          await app.refreshNotify();
        },
      ),
      SettingsLinkRow(
        label: 'Backup & export',
        trailing: _backupSummary(app),
        onTap: () => openBackupSettings(context),
      ),
      SettingsLinkRow(label: 'Tips & gestures', onTap: () => openTips(context)),
      const HealthRow(),
      const UpdateRow(),
    ],
  );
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
            Positioned.fill(child: _surface(pal, reduce: reduce)),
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
                    Expanded(child: _texts(pal, reduce: reduce)),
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

  /// The card, which grows into the page it opens (a shared hero).
  Widget _surface(Pal pal, {required bool reduce}) => HeroMode(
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
  );

  /// The title (which flies to the page's title) and its summary.
  Widget _texts(Pal pal, {required bool reduce}) => Column(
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
              style: Typo.heading(color: pal.ink).heavy,
            ),
          ),
        ),
      ),
      const SizedBox(height: 2),
      AnimatedSwitcher(
        duration: Duration(milliseconds: reduce ? 120 : 240),
        switchInCurve: Motion.smooth,
        switchOutCurve: Curves.easeOut,
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
        child: Text(
          summary,
          key: ValueKey(summary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Typo.meta(color: pal.label),
        ),
      ),
    ],
  );
}

/// Settings gear used on the Board and Lines headers.
class GearButton extends StatelessWidget {
  const GearButton({super.key});
  @override
  Widget build(BuildContext context) =>
      CircleBtn(label: 'Settings', onTap: () => openSettings(context), child: const SvgIcon('gear'));
}
