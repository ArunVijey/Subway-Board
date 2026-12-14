// Motion toolkit: SwiftUI-style springs, press feedback, rolling digits and
// staggered entrances. Everything checks reduce-motion.
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:material_ui/material_ui.dart';

import 'haptics.dart';
import 'theme.dart';

/// A spring as a [Curve], so implicit animations can use it. `span` is how
/// long the spring takes to settle; give the animation that duration.
class SpringCurve extends Curve {
  final SpringSimulation _sim;
  final double _span;
  SpringCurve(Duration response, double bounce, Duration span)
    : _sim = SpringSimulation(SpringDescription.withDurationAndBounce(duration: response, bounce: bounce), 0, 1, 0),
      _span = span.inMicroseconds / 1e6;

  @override
  double transformInternal(double t) => _sim.x(t * _span);
}

/// The SwiftUI presets: smooth (no bounce), snappy (a little) and bouncy.
abstract final class Motion {
  static const smoothDur = Duration(milliseconds: 700);
  static const snappyDur = Duration(milliseconds: 550);
  static const bouncyDur = Duration(milliseconds: 800);

  static final Curve smooth = SpringCurve(const Duration(milliseconds: 450), 0, smoothDur);
  static final Curve snappy = SpringCurve(const Duration(milliseconds: 350), .15, snappyDur);
  static final Curve bouncy = SpringCurve(const Duration(milliseconds: 450), .28, bouncyDur);

  /// Colour, opacity and size changes on a control (a chip picked, a row ticked).
  static const tint = Duration(milliseconds: 200);

  /// Swapping one thing for another in place (an icon, a heading, a count).
  static const swap = Duration(milliseconds: 260);

  /// What reduce-motion gets instead: a short fade, no travel.
  static const reduced = Duration(milliseconds: 120);

  /// One breath of the live row's glow (and the other pulses that match it).
  static const glow = Duration(milliseconds: 1500);

  /// Used for presses, where the spring runs as a real simulation.
  static final SpringDescription pressSpring = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 300),
    bounce: .2,
  );
}

/// Shrinks slightly while pressed and springs back on release, like a UIKit
/// button. A quick tap still shows a short dip. Vibrates on tap.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  const Pressable({super.key, required this.child, this.onTap, this.scale = .96});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this);

  void _to(double target, [double velocity = 0]) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _c.animateWith(SpringSimulation(Motion.pressSpring, _c.value, target, velocity));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _to(1) : null,
      // Released before the press showed: kick it down so the tap is still seen.
      onTapUp: enabled ? (_) => _to(0, _c.value < .5 ? 9 : 0) : null,
      onTapCancel: enabled ? () => _to(0) : null,
      onTap: tapped(widget.onTap),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Transform.scale(scale: 1 - (1 - widget.scale) * _c.value.clamp(-.5, 1.5), child: child),
        child: widget.child,
      ),
    );
  }
}

/// Flips a board row down into place (rotateX -80° → 0), staggered 50 ms by
/// [index], like the departure board redrawing. Driven by a shared [intro]
/// controller; once it completes, rows render untouched.
class Entrance extends StatelessWidget {
  static const total = Duration(milliseconds: 900);
  static const _each = 400.0, _gap = 50.0, _maxIndex = 10;
  static const _ease = Cubic(.22, 1, .36, 1);

  final Animation<double> intro;
  final int index;
  final Widget child;
  const Entrance({super.key, required this.intro, required this.index, required this.child});

  /// Replays a page's entrance on [intro] when the app's entrance [epoch]
  /// has moved past [seen]; returns the epoch the page has now shown.
  ///
  /// A page whose tickers are off (on its way out of a tab switch, or hidden)
  /// keeps what it shows instead of blanking its rows; it replays when it is
  /// shown again.
  static int? sync(BuildContext context, AnimationController intro, {required int? seen, required int epoch}) {
    if (seen == epoch || !TickerMode.valuesOf(context).enabled) return seen;
    if (MediaQuery.disableAnimationsOf(context)) {
      intro.value = 1;
    } else {
      intro.forward(from: 0);
    }
    return epoch;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: intro,
    builder: (_, child) {
      if (intro.value >= 1) return child!;
      final ms = intro.value * total.inMilliseconds - math.min(index, _maxIndex) * _gap;
      final v = _ease.transform((ms / _each).clamp(0.0, 1.0));
      if (v >= 1) return child!;
      return Opacity(
        opacity: v,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 1 / 600)
            ..rotateX(-80 * math.pi / 180 * (1 - v)),
          child: child,
        ),
      );
    },
    child: child,
  );
}

/// How faded finished, past, archived or switched-off things sit (ended
/// departures, past week cards, archived accounts, disabled controls).
const kFadedOpacity = .45;

/// The opacity for something that's over (an ended departure): [kFadedOpacity],
/// raised just enough that each (text, surface) pair in [pairs], faded over
/// [under], still has 3:1 contrast. Done looks done, and stays readable.
double fadedFor(Iterable<(Color, Color)> pairs, Color under, {double floor = 3}) {
  bool ok(double a) => pairs.every(
    (p) =>
        contrastRatio(
          Color.alphaBlend(p.$1.withValues(alpha: a), under),
          Color.alphaBlend(p.$2.withValues(alpha: a), under),
        ) >=
        floor,
  );
  var a = kFadedOpacity;
  while (a < 1 && !ok(a)) {
    a = math.min(1, a + .01);
  }
  return a;
}

/// Unfolds [child] downward from the top edge (height and fade); fully closed
/// it takes no space and builds nothing. Open, it fades in to [dimTo].
class Fold extends StatefulWidget {
  final bool open;
  final double dimTo;
  final Widget child;
  const Fold({super.key, required this.open, this.dimTo = 1, required this.child});
  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> with SingleTickerProviderStateMixin {
  static const _closeDur = Duration(milliseconds: 360);

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.smoothDur,
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(Fold old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = widget.open ? 1 : 0;
    } else if (widget.open) {
      _c.animateTo(1, curve: Motion.smooth);
    } else {
      _c.animateBack(0, duration: _closeDur, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, child) {
      if (_c.value == 0 && !widget.open) return const SizedBox(width: double.infinity);
      final v = _c.value.clamp(0.0, 1.0);
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: v,
          child: Opacity(opacity: widget.dimTo * Curves.easeOut.transform(v), child: child),
        ),
      );
    },
    child: widget.child,
  );
}

/// Text whose characters roll to their new value, like SwiftUI's
/// `.contentTransition(.numericText())`. Counting down rolls downward.
class RollingText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool animate;
  const RollingText(this.text, {super.key, required this.style, this.animate = true});
  @override
  State<RollingText> createState() => _RollingTextState();
}

class _RollingTextState extends State<RollingText> {
  bool _down = true;

  static num? _value(String s) => num.tryParse(s.replaceAll(RegExp(r'[^0-9]'), ''));

  @override
  void didUpdateWidget(RollingText old) {
    super.didUpdateWidget(old);
    final a = _value(old.text), b = _value(widget.text);
    if (a != null && b != null && a != b) _down = b < a;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.text;
    // Read as one string, not character by character.
    return Semantics(
      label: t,
      excludeSemantics: true,
      child: AnimatedSize(
        duration: Motion.snappyDur,
        curve: Motion.snappy,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keyed from the right so the ones digit stays the ones digit when the length changes.
            for (var i = 0; i < t.length; i++)
              _RollChar(
                key: ValueKey(t.length - i),
                char: t[i],
                style: widget.style,
                down: _down,
                animate: widget.animate,
              ),
          ],
        ),
      ),
    );
  }
}

class _RollChar extends StatefulWidget {
  final String char;
  final TextStyle style;
  final bool down, animate;
  const _RollChar({super.key, required this.char, required this.style, required this.down, required this.animate});
  @override
  State<_RollChar> createState() => _RollCharState();
}

class _RollCharState extends State<_RollChar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.snappyDur, value: 1);
  String? _old;

  @override
  void didUpdateWidget(_RollChar old) {
    super.didUpdateWidget(old);
    if (old.char != widget.char && widget.animate) {
      _old = old.char;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, _) {
      final cur = Text(widget.char, style: widget.style);
      if (_c.value >= 1 || _old == null) return cur;
      final v = Motion.snappy.transform(_c.value);
      final h = (widget.style.fontSize ?? 14) * .75;
      final dir = widget.down ? -1.0 : 1.0; // new digit enters from above when counting down
      Widget part(String ch, double y, double o) {
        final op = o.clamp(0.0, 1.0);
        if (op <= .01) return const SizedBox.shrink();
        final sigma = 3.5 * (1 - op);
        final text = Text(ch, style: widget.style);
        return Opacity(
          opacity: op,
          child: Transform.translate(
            offset: Offset(0, y),
            // The blur is a layer of its own: only while it shows.
            child: sigma < .2
                ? text
                : ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaY: sigma, tileMode: TileMode.decal),
                    child: text,
                  ),
          ),
        );
      }

      return ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            part(widget.char, dir * h * (1 - v), v),
            Positioned(left: 0, top: 0, child: part(_old!, -dir * h * v, 1 - v)),
          ],
        ),
      );
    },
  );
}

enum SegmentedTone { neutral, accent, positive }

/// Pill segmented control with a spring-driven thumb (UISegmentedControl feel).
/// Sizes to its text and expands touch targets to at least 48dp vertically.
class Segmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final SegmentedTone tone;
  final bool expand;
  final double minHeight;

  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.tone = SegmentedTone.neutral,
    this.expand = false,
    this.minHeight = 36,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final style = Typo.label();
    final (thumb, onFg) = switch (tone) {
      SegmentedTone.accent => (pal.accent, pal.onAccent),
      SegmentedTone.positive => (pal.green, onColor(pal.green)),
      SegmentedTone.neutral => (pal.onBg, pal.onFg),
    };
    final offFg = pal.label;
    final i = math.max(0, options.indexWhere((o) => o.$1 == value));
    final n = math.max(1, options.length);

    final (maxTextW, textH) = _widestLabel(style, scaler);

    final visualH = math.max(minHeight, textH + 14);
    final touchH = math.max(kMinTap, visualH);

    return LayoutBuilder(
      builder: (context, box) {
        const segPad = 18.0;
        final desiredW = (maxTextW + segPad) * n + 6;
        final maxW = box.hasBoundedWidth ? box.maxWidth : desiredW;
        final totalW = expand ? maxW : math.min(maxW, desiredW);
        final segW = math.max(0.0, (totalW - 6) / n);

        return SizedBox(
          width: totalW,
          height: touchH,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _track(pal, thumb, width: totalW, height: visualH, segW: segW, i: i, n: n, reduce: reduce),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Row(
                  children: [
                    for (final (v, label) in options)
                      SizedBox(
                        width: segW,
                        height: touchH,
                        child: _segment(v, label, style.copyWith(color: v == value ? onFg : offFg), reduce: reduce),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The widest and tallest of the labels, as laid out at the current text size.
  (double, double) _widestLabel(TextStyle style, TextScaler scaler) {
    var w = 0.0, h = 0.0;
    for (final (_, label) in options) {
      final tp = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (tp.width > w) w = tp.width;
      if (tp.height > h) h = tp.height;
    }
    return (w, h);
  }

  /// The pill track and the thumb sliding to segment [i] of [n].
  Widget _track(
    Pal pal,
    Color thumb, {
    required double width,
    required double height,
    required double segW,
    required int i,
    required int n,
    required bool reduce,
  }) => Container(
    width: width,
    height: height,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(height / 2)),
    child: AnimatedAlign(
      duration: reduce ? Motion.reduced : Motion.snappyDur,
      curve: reduce ? Curves.linear : Motion.snappy,
      alignment: Alignment(n == 1 ? 0 : -1 + 2 * i / (n - 1), 0),
      child: Container(
        width: segW,
        height: height - 6,
        decoration: BoxDecoration(
          color: thumb,
          borderRadius: BorderRadius.circular((height - 6) / 2),
          boxShadow: [BoxShadow(color: pal.shadow.withValues(alpha: .28), blurRadius: 6, offset: const Offset(0, 2))],
        ),
      ),
    ),
  );

  /// One option's label and tap target.
  Widget _segment(T v, String label, TextStyle style, {required bool reduce}) => Semantics(
    button: true,
    selected: v == value,
    label: label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (v == value) return;
        tick();
        onChanged(v);
      },
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: Duration(milliseconds: reduce ? 100 : 220),
              style: style,
              child: Text(label, maxLines: 1),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A page transition's curve, except while a back gesture drags it: then the
/// page follows the finger one to one (a curve would hold it still and then
/// rush), as Flutter's own back-swipe pages do.
Animation<double> pageCurve(
  BuildContext context,
  Animation<double> anim, {
  Curve? curve,
  Curve reverse = Curves.easeInCubic,
}) {
  final route = ModalRoute.of(context);
  if (route is PageRoute && route.popGestureInProgress) return anim;
  return CurvedAnimation(parent: anim, curve: curve ?? Motion.smooth, reverseCurve: reverse);
}

/// Android's predictive back on a page with its own transition: as the back
/// gesture moves, the page's transition runs backwards under the finger (the
/// page below shows through), and letting go finishes or cancels it. Flutter
/// does this only for its Material page transition; the app's pages slide
/// and fade their own way, so each wraps its contents in this. A back
/// button press (not a gesture) is left to the Navigator, as before.
class BackScrub extends StatefulWidget {
  final Widget child;
  const BackScrub({super.key, required this.child});

  @override
  State<BackScrub> createState() => _BackScrubState();
}

class _BackScrubState extends State<BackScrub> with WidgetsBindingObserver {
  TransitionRoute<Object?>? _route;
  bool _active = false;

  TransitionRoute<Object?>? get _current {
    final r = ModalRoute.of(context);
    return r != null && r.isCurrent && r.popGestureEnabled ? r : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final r = backEvent.isButtonEvent ? null : _current;
    if (r == null) return false;
    _route = r;
    _active = true;
    r.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (_active) _route?.handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (_active) _route?.handleCancelBackGesture();
    _active = false;
    _route = null;
  }

  @override
  void handleCommitBackGesture() {
    if (_active) _route?.handleCommitBackGesture();
    _active = false;
    _route = null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
