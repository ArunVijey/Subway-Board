// App frame: top bar, the current tab, bottom tabs and the toast.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/error_log.dart';
import '../core/money.dart';
import '../core/quick.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import '../services/resume.dart';
import 'board.dart';
import 'form.dart';
import 'haptics.dart';
import 'money.dart';
import 'motion.dart';
import 'quick_add.dart';
import 'search.dart';
import 'settings.dart';
import 'tab_stack.dart';
import 'tasks.dart';
import 'theme.dart';
import 'toast.dart';
import 'today.dart';
import 'widgets.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  AppState? _app;

  void _syncHaptics() {
    final a = _app;
    if (a != null) hapticsOn = a.s.settings.haptics;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) reopenLeftForm(context);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = context.read<AppState>();
    if (_app != app) {
      _app?.removeListener(_syncHaptics);
      _app = app;
      app.addListener(_syncHaptics);
    }
    app.use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    hapticsOn = app.s.settings.haptics;
  }

  @override
  void dispose() {
    _app?.removeListener(_syncHaptics);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = context.read<AppState>();
    if (state == AppLifecycleState.resumed) {
      app.resumed();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      app.paused();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (tab, instantTab, formSeq) = context.select<AppState, (String, bool, int)>(
      (a) => (a.tab, a.instantTab, a.formSeq),
    );
    final mq = MediaQuery.of(context);
    final keyboard = mq.viewInsets.bottom > 0;

    final reduce = mq.disableAnimations || instantTab;

    final pal = Pal.of(context);
    return PopScope(
      canPop: tab == 'today',
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.read<AppState>().switchTab('today');
      },
      child: Scaffold(
        backgroundColor: pal.bg,
        bottomNavigationBar: keyboard ? null : const _Tabs(),
        body: Stack(
          children: [
            const Positioned.fill(child: HeadWash()),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Padding(
                  padding: EdgeInsets.only(top: 10 + mq.padding.top),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(padding: EdgeInsets.symmetric(horizontal: 18), child: _TopBar()),
                      Expanded(
                        // Tabs cross-fade with a slight rise and settle, like a UIKit tab switch.
                        child: TabStack(
                          tab: tab == 'add' ? 'add$formSeq' : tab,
                          page: _page,
                          throwaway: (t) => t.startsWith('add'),
                          instant: reduce,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const ToastLayer(),
          ],
        ),
      ),
    );
  }
}

/// The page for a tab name (see [TabStack]); `add<n>` is the n-th new-event form.
Widget _page(String tab) => switch (tab) {
  'tasks' => const TasksView(),
  'money' => const MoneyView(),
  'today' => const TodayView(),
  'board' => const BoardView(),
  _ when tab.startsWith('add') => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: EventForm(key: ValueKey(tab)),
  ),
  _ => const BoardView(),
};

class _TopBar extends StatelessWidget {
  const _TopBar();
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final (sample, syncError, reconnect, left) = context.select<AppState, (bool, bool, bool, String)>((app) {
      final st = app.s.settings;
      final isSample = app.s.events.any((e) => e.sample);
      final hasSyncErr = st.mode != 'none' && st.lastSyncError.isNotEmpty;
      final needsReconnect = st.mode == 'api' && !app.sync.connected;
      final text = needsReconnect
          ? 'TAP TO RECONNECT GOOGLE'
          : hasSyncErr
          ? 'SUBWAY BOARD · SYNC ⚠'
          : isSample
          ? 'SAMPLE DAY'
          : app.activeCat != null
          ? 'LINE ${app.lineOf(app.activeCat!).label} · ${app.lineOf(app.activeCat!).name.toUpperCase()}'
          : 'SUBWAY BOARD';
      return (isSample, hasSyncErr, needsReconnect, text);
    });
    final app = context.read<AppState>();
    return Container(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.text, width: 2)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: tapped(
                reconnect
                    ? () => _reconnect(app)
                    : syncError
                    ? () => openSettings(context)
                    : null,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.label(color: pal.text),
                ),
              ),
            ),
          ),
          _iconBtn('Search', Icon(Icons.search, size: 22, color: pal.text), () => openSearch(context)),
          if (sample)
            _iconBtn(
              'Clear sample day',
              Icon(Icons.close_rounded, size: 20, color: pal.text),
              () => _clearSamples(context, app),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Selector<AppState, (int, bool)>(
                selector: (_, a) => (nowMs() ~/ kMin, a.use24h),
                builder: (_, v, _) => RollingText(
                  fmtT(nowMs(), use24h: v.$2).toUpperCase(),
                  style: Typo.tag(color: pal.text).num,
                  animate: !MediaQuery.disableAnimationsOf(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// A 48 dp icon button.
  static Widget _iconBtn(String label, Widget icon, VoidCallback onTap) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tapped(onTap),
      child: SizedBox(
        width: kMinTap,
        height: kMinTap,
        child: Center(child: icon),
      ),
    ),
  );

  static Future<void> _reconnect(AppState app) async {
    try {
      await app.sync.connect();
      app.showToast('Reconnected');
    } on Exception catch (e, st) {
      errorLog.recordUnexplained('Google reconnect', e, st);
      app.showToast('Could not reconnect to Google');
    }
  }

  static Future<void> _clearSamples(BuildContext context, AppState app) async {
    final ok = await ask<bool>(
      context,
      'Clear the sample day?',
      'Removes the example events so you start with your own.',
      const [AskBtn('Clear samples', true)],
    );
    if (ok == true) app.clearSamples();
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs();
  static const _slots = ['today', 'board', 'tasks', 'money', '+'];

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final today = todayStr();
    // Open tasks due today or overdue, shown as a count on TASKS.
    final (curTab, due) = context.select<AppState, (String, int)>(
      (a) => (a.tab, a.s.tasks.where((t) => !t.done && t.due.isNotEmpty && t.due.compareTo(today) <= 0).length),
    );
    final app = context.read<AppState>();
    final idx = _slots.indexOf(curTab);

    return Container(
      decoration: BoxDecoration(
        color: pal.navBar,
        border: Border(top: BorderSide(color: pal.tabBarBorder)),
      ),
      padding: EdgeInsets.fromLTRB(0, 8, 0, 8 + bottom),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Row(
                children: [
                  for (final (id, icon, label) in const [
                    ('today', 'today', 'TODAY'),
                    ('board', 'grid', 'BOARD'),
                    ('tasks', 'tasks', 'TASKS'),
                    ('money', 'money', 'MONEY'),
                  ])
                    Expanded(
                      child: _TabButton(
                        icon: icon,
                        label: label,
                        on: curTab == id,
                        badge: id == 'tasks' ? due : 0,
                        onTap: () => app.switchTab(id),
                      ),
                    ),
                  const Expanded(child: _PlusButton()),
                ],
              ),
              // The yellow bar glides to the active tab on a spring.
              if (idx >= 0)
                Positioned(
                  left: 0,
                  right: 0,
                  top: -1,
                  child: AnimatedAlign(
                    duration: Motion.snappyDur,
                    curve: Motion.snappy,
                    alignment: Alignment(-1 + 2 * idx / (_slots.length - 1), 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / _slots.length,
                      child: Center(
                        child: Container(
                          width: 28,
                          height: 3,
                          decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(2)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tab in the bottom bar: its icon (with a count badge) and name, tinted when on.
class _TabButton extends StatelessWidget {
  final String icon, label;
  final bool on;
  final int badge;
  final VoidCallback onTap;
  const _TabButton({
    required this.icon,
    required this.label,
    required this.on,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      selected: on,
      label: badge > 0 ? '$label, $badge due' : label,
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 4),
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: on ? pal.accentInk : pal.tabIdle),
            duration: const Duration(milliseconds: 250),
            builder: (_, color, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // The active tab sits on a soft accent pill.
                    AnimatedContainer(
                      duration: Motion.snappyDur,
                      curve: Motion.snappy,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                      decoration: BoxDecoration(
                        color: on ? pal.accentSoft : pal.accentSoft.withValues(alpha: 0),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: AnimatedScale(
                        duration: Motion.bouncyDur,
                        curve: Motion.bouncy,
                        scale: on ? 1.08 : 1,
                        child: SvgIcon(icon, size: 26, color: color),
                      ),
                    ),
                    Positioned(
                      right: 3,
                      top: -2,
                      child: AnimatedScale(
                        duration: Motion.bouncyDur,
                        curve: Motion.bouncy,
                        scale: badge > 0 ? 1 : 0,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 18),
                          height: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: pal.accent,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: pal.navBar, width: 2),
                          ),
                          child: Text(
                            badge > 99 ? '99+' : '$badge',
                            style: Typo.tag(color: pal.onAccent, height: 1).tight,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.label(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The round yellow + at the end of the tab bar: opens quick add.
class _PlusButton extends StatelessWidget {
  const _PlusButton();

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: 'Add a task, event or spend',
      excludeSemantics: true,
      child: Pressable(
        scale: .88,
        onTap: () => openQuickAdd(context),
        child: Center(
          heightFactor: 1,
          child: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: pal.accent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: pal.accent.withValues(alpha: .28), blurRadius: 18, offset: const Offset(0, 4)),
              ],
            ),
            child: Center(child: SvgIcon('plus', size: 28, color: pal.onAccent)),
          ),
        ),
      ),
    );
  }
}

/// Reopens the form that was open when Android closed the app (see
/// services/resume.dart), with what was typed. An edit whose item is gone
/// is dropped. App lock still covers it until unlocked.
void reopenLeftForm(BuildContext context) {
  final r = resume.take();
  if (r == null) return;
  final app = context.read<AppState>();
  final d = r.data;
  final isNew = d['isNew'] != false;
  var opened = true;
  switch (r.kind) {
    case 'event':
      final id = d['edit'];
      final ev = id is String ? app.s.events.where((e) => e.id == id).firstOrNull : null;
      if (id is String && ev == null) {
        opened = false;
      } else {
        app.resumeEvent = d;
        app.openForm(ev);
      }
    case 'task':
      final m = d['task'];
      final t = m is Map ? taskFromJson(m, {for (final l in app.s.lines) l.id}, app.s.lines.first.id) : null;
      final was = isNew || t == null ? null : app.s.tasks.where((x) => x.id == t.id).firstOrNull;
      if (t == null || (!isNew && was == null)) {
        opened = false;
      } else {
        openTaskSheet(context, was, draft: t, onBoard: d['onBoard'] == true);
      }
    case 'txn':
      final t = txnFromJson(d['txn'], app.s.money);
      final was = isNew || t == null ? null : app.s.money.txns.where((x) => x.id == t.id).firstOrNull;
      if (t == null || (!isNew && was == null)) {
        opened = false;
      } else {
        openTxnSheet(context, was, resume: t);
      }
    case 'quick':
      final mode = QMode.values.where((x) => x.name == d['mode']).firstOrNull ?? QMode.task;
      resumeQuickAdd(context, mode, '${d['text'] ?? ''}', '${d['note'] ?? ''}');
    default:
      opened = false;
  }
  // The event form opens as the Add tab, so say why; a sheet coming back
  // with its text says so itself (and would hide the toast).
  if (opened && r.kind == 'event') app.showToast('Picked up where you left off');
}
