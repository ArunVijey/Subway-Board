// App frame: top bar, the current tab, bottom tabs and the toast.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/util.dart';
import 'board.dart';
import 'form.dart';
import 'haptics.dart';
import 'money.dart';
import 'motion.dart';
import 'quick_add.dart';
import 'search.dart';
import 'settings.dart';
import 'tasks.dart';
import 'theme.dart';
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

    final view = switch (tab) {
      'tasks' => const TasksView(),
      'money' => const MoneyView(),
      'today' => const TodayView(),
      'add' => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: EventForm(key: ValueKey(formSeq)),
      ),
      _ => const BoardView(),
    };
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
                        child: AnimatedSwitcher(
                          duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
                          reverseDuration: reduce ? Duration.zero : const Duration(milliseconds: 160),
                          switchInCurve: Motion.smooth,
                          switchOutCurve: Curves.easeOut,
                          layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, ?cur]),
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim.drive(CurveTween(curve: const Interval(0, .6))),
                            child: SlideTransition(
                              position: anim.drive(Tween(begin: const Offset(0, .025), end: Offset.zero)),
                              child: ScaleTransition(scale: anim.drive(Tween(begin: .985, end: 1)), child: child),
                            ),
                          ),
                          child: KeyedSubtree(key: ValueKey(tab == 'add' ? 'add$formSeq' : tab), child: view),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const _Toast(),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final (sample, syncError, reconnect, left) = context.select<AppState, (bool, bool, bool, String)>((app) {
      final st = app.s.settings;
      final isSample = app.s.events.any((e) => e.sample);
      final hasSyncErr = st.mode != 'none' && st.lastSyncError.isNotEmpty;
      final needsReconnect = st.mode == 'api' && !app.gConnected;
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
                    ? () async {
                        try {
                          await app.connectGoogle();
                          app.showToast('Reconnected');
                        } on Exception catch (e) {
                          debugPrint('reconnect failed: $e');
                          app.showToast('Could not reconnect to Google');
                        }
                      }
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
                  style: cond(15, FontWeight.w800, ls: .08, color: pal.text),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: 'Search',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: tapped(() => openSearch(context)),
              child: SizedBox(
                width: kMinTap,
                height: kMinTap,
                child: Center(child: Icon(Icons.search, size: 22, color: pal.text)),
              ),
            ),
          ),
          if (sample)
            Semantics(
              button: true,
              label: 'Clear sample day',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: tapped(() async {
                  final ok = await ask<bool>(
                    context,
                    'Clear the sample day?',
                    'Removes the example events so you start with your own.',
                    const [AskBtn('Clear samples', true)],
                  );
                  if (ok == true) app.clearSamples();
                }),
                child: SizedBox(
                  width: kMinTap,
                  height: kMinTap,
                  child: Center(child: Icon(Icons.close_rounded, size: 20, color: pal.text)),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Selector<AppState, (int, bool)>(
                selector: (_, a) => (nowMs() ~/ kMin, a.use24h),
                builder: (_, v, _) => RollingText(
                  fmtT(nowMs(), use24h: v.$2).toUpperCase(),
                  style: cond(
                    12,
                    FontWeight.w800,
                    ls: .06,
                    color: pal.text,
                  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                  animate: !MediaQuery.disableAnimationsOf(context),
                ),
              ),
            ),
        ],
      ),
    );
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
        color: pal.bg,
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
                          decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(2)),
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

class _Toast extends StatefulWidget {
  const _Toast();
  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> {
  ToastMsg? _last; // kept while fading out

  @override
  Widget build(BuildContext context) {
    final t = context.select<AppState, ToastMsg?>((a) => a.toast);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    if (t != null) _last = t;
    final shown = _last;
    final on = t != null;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 16,
      child: IgnorePointer(
        ignoring: !on || t.action == null,
        // Springs up with a little overshoot; drops away on an ease-in.
        child: AnimatedSlide(
          duration: on ? Motion.bouncyDur : const Duration(milliseconds: 260),
          curve: on ? Motion.bouncy : Curves.easeInCubic,
          offset: on ? Offset.zero : const Offset(0, .6),
          child: AnimatedOpacity(
            duration: Duration(milliseconds: on ? 200 : 240),
            opacity: on ? 1 : 0,
            child: Center(
              child: shown == null
                  ? const SizedBox.shrink()
                  : Container(
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .9),
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15),
                      decoration: BoxDecoration(
                        color: pal.toastBg,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [BoxShadow(color: pal.shadow, blurRadius: 30, offset: const Offset(0, 10))],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(shown.text, style: inter(14, FontWeight.w700, color: pal.toastFg)),
                          ),
                          if (shown.action != null) ...[
                            const SizedBox(width: 12),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: tapped(app.runToastAction),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
                                child: Center(
                                  widthFactor: 1,
                                  heightFactor: 1,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                    decoration: BoxDecoration(
                                      color: pal.toastActionBg,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(shown.action!.label, style: inter(12, FontWeight.w900, color: kYellow)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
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
                    AnimatedScale(
                      duration: Motion.bouncyDur,
                      curve: Motion.bouncy,
                      scale: on ? 1.08 : 1,
                      child: SvgIcon(icon, size: 26, color: color),
                    ),
                    Positioned(
                      right: -11,
                      top: -5,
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
                            color: kYellow,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: pal.bg, width: 2),
                          ),
                          child: Text(
                            badge > 99 ? '99+' : '$badge',
                            style: cond(11, FontWeight.w800, color: pal.onAccent, height: 1),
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
                  style: cond(14, FontWeight.w800, ls: .08, color: color),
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
              color: kYellow,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: kYellow.withValues(alpha: .28), blurRadius: 18, offset: const Offset(0, 4))],
            ),
            child: Center(child: SvgIcon('plus', size: 28, color: pal.onAccent)),
          ),
        ),
      ),
    );
  }
}
