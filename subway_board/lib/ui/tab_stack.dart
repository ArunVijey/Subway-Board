// The tab pages, kept alive once visited, with the tab-switch cross-fade.
//
// Building a page from scratch took 16-26 ms on the phone, one dropped frame
// or two on every switch. Visited pages now stay mounted, offstage, so a
// switch only fades. A hidden page is gated: it doesn't rebuild for app
// updates (the minute tick, edits) and its animations pause. If anything
// changed while it was hidden, it rebuilds once when shown again.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/util.dart';
import 'motion.dart';

/// Holds a hidden page's [AppState] updates back until it's shown.
class _Gate {
  bool open = true;
  bool _missed = false;
  InheritedContext<AppState?>? _element;
  AppState? _app;

  /// What a page shows that can't wait: the data, the picked day, and the
  /// entrance epoch (the day, view or filters changed). A page that missed an epoch
  /// change rebuilds as it starts to fade in, so its cards slide in with the
  /// fade; caught up afterwards, they would blank and slide in a second time.
  /// Anything else it missed (a toast, the minute tick) waits until the page
  /// has faded in.
  Object? _seen;
  static Object _sig(AppState a) => (a.dataRev, a.sel, a.boardEpoch, todayStr());

  VoidCallback listen(InheritedContext<AppState?> element, AppState app) {
    _element = element;
    _app = app;
    void changed() {
      if (open) {
        element.markNeedsNotifyDependents();
      } else {
        _missed = true;
      }
    }

    app.addListener(changed);
    return () => app.removeListener(changed);
  }

  void hide() {
    open = false;
    if (_app case final app?) _seen = _sig(app);
  }

  /// Shown again. Catches up now if the data or day moved on; returns
  /// whether a catch-up is still owed for after the fade-in.
  bool show() {
    open = true;
    if (!_missed) return false;
    if (_app case final app? when _sig(app) != _seen) {
      flush();
      return false;
    }
    return true;
  }

  void flush() {
    if (!_missed) return;
    _missed = false;
    _element?.markNeedsNotifyDependents();
  }
}

class TabStack extends StatefulWidget {
  /// The tab shown. Each name gets its own page from [page]; names in
  /// [throwaway] (the event form) are dropped once left instead of kept.
  final String tab;
  final Widget Function(String tab) page;
  final bool Function(String tab) throwaway;

  /// No motion: switch at once (reduce motion, or a switch made by the app).
  final bool instant;
  const TabStack({super.key, required this.tab, required this.page, required this.throwaway, required this.instant});

  @override
  State<TabStack> createState() => _TabStackState();
}

class _TabStackState extends State<TabStack> with TickerProviderStateMixin {
  final _visited = <String>[];
  final _gates = <String, _Gate>{};

  /// Each page's widget, made once: a hidden page must not rebuild just
  /// because the shell did.
  final _pages = <String, Widget>{};
  String? _leaving;

  /// A shown tab that still owes a catch-up rebuild once it has faded in.
  String? _owed;

  // The incoming tab rises and settles; the outgoing one fades away quickly.
  late final _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  late final _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 160), value: 0);
  late final Animation<double> _inCurve = CurvedAnimation(parent: _in, curve: Motion.smooth);
  late final Animation<double> _outCurve = CurvedAnimation(parent: _out, curve: Curves.easeOut);

  @override
  void initState() {
    super.initState();
    _visit(widget.tab);
    _in.addStatusListener((s) {
      if (s == AnimationStatus.completed) _flushOwed();
    });
    _out.addStatusListener((s) {
      if (s == AnimationStatus.dismissed && _leaving != null) setState(_dropLeaving);
    });
  }

  void _visit(String tab) {
    if (!_visited.contains(tab)) _visited.add(tab);
    if ((_gates[tab] ??= _Gate()).show()) _owed = tab;
  }

  void _flushOwed() {
    final t = _owed;
    _owed = null;
    if (t != null && t == widget.tab) _gates[t]?.flush();
  }

  /// The tab that was fading out is gone: hidden and gated, or dropped.
  void _dropLeaving() {
    final gone = _leaving;
    _leaving = null;
    if (gone == null || gone == widget.tab) return;
    if (widget.throwaway(gone)) {
      _visited.remove(gone);
      _gates.remove(gone);
      _pages.remove(gone);
    } else {
      _gates[gone]?.hide();
    }
  }

  @override
  void didUpdateWidget(TabStack old) {
    super.didUpdateWidget(old);
    if (old.tab == widget.tab) return;
    // A tab still fading out from an earlier switch goes at once.
    if (_leaving != null) {
      _out.stop();
      _dropLeaving();
    }
    _visit(widget.tab);
    _leaving = old.tab;
    if (widget.instant) {
      _in.value = 1;
      _dropLeaving();
      _flushOwed();
    } else {
      _in.forward(from: 0);
      _out
        ..value = 1
        ..reverse();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _out.dispose();
    super.dispose();
  }

  Widget _move(Animation<double> a, Widget child) => FadeTransition(
    opacity: a.drive(CurveTween(curve: const Interval(0, .6))),
    child: SlideTransition(
      position: a.drive(Tween(begin: const Offset(0, .025), end: Offset.zero)),
      child: ScaleTransition(scale: a.drive(Tween(begin: .985, end: 1)), child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final current = widget.tab;
    // Hidden pages first, then the one leaving, then the current on top.
    final order = [
      for (final t in _visited)
        if (t != current && t != _leaving) t,
      ?_leaving,
      current,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final t in order)
          KeyedSubtree(
            key: ValueKey(t),
            child: Offstage(
              offstage: t != current && t != _leaving,
              child: TickerMode(
                enabled: t == current,
                child: _move(
                  t == current ? _inCurve : (t == _leaving ? _outCurve : kAlwaysCompleteAnimation),
                  InheritedProvider<AppState>.value(
                    value: app,
                    startListening: _gates[t]!.listen,
                    child: _pages[t] ??= widget.page(t),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
