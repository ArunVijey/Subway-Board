// Small shared widgets: icons, line badges, switch, sheets, pickers.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/model.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'icons.dart';
import 'motion.dart';
import 'theme.dart';

export 'icons.dart' show SvgIcon;

/// Colored circle with the line letter.
class LineBadge extends StatelessWidget {
  final Line line;
  final double size, fontSize;
  final bool outline; // live row: transparent with a black ring
  const LineBadge(this.line, {super.key, this.size = 40, this.fontSize = 17, this.outline = false});
  @override
  Widget build(BuildContext context) {
    final bg = hexColor(line.color);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: outline ? Colors.transparent : bg,
        border: outline ? Border.all(width: 2.5) : null,
      ),
      child: Text(
        line.label,
        style: cond(
          fontSize,
          FontWeight.w800,
          color: outline ? Colors.black : (darkTextOn(line.color) ? Colors.black : Colors.white),
        ),
      ),
    );
  }
}

/// iOS-style 50×30 switch, yellow when on (48dp vertical hit area).
class PillSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const PillSwitch({super.key, required this.value, this.onChanged});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    // Disabled (e.g. alerts while notifications are off) shows as off: the
    // choice is kept, but it isn't doing anything right now.
    final on = value && onChanged != null;
    return Semantics(
      toggled: on,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tapped(onChanged == null ? null : () => onChanged!(!value)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Opacity(
            opacity: onChanged == null ? .4 : 1,
            child: AnimatedContainer(
              duration: Duration(milliseconds: reduce ? 100 : 250),
              curve: reduce ? Curves.linear : Curves.easeOutCubic,
              width: 50,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: on ? kYellow : pal.switchOff, borderRadius: BorderRadius.circular(15)),
              child: AnimatedAlign(
                duration: reduce ? const Duration(milliseconds: 100) : Motion.bouncyDur,
                curve: reduce ? Curves.linear : Motion.bouncy,
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: pal.shadow, blurRadius: 3, offset: const Offset(0, 1))],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Round button with >= 48×48dp tap target (settings gear, form reset/close).
class CircleBtn extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final String label;
  const CircleBtn({super.key, required this.child, required this.onTap, required this.label});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: onTap,
        child: Container(
          width: kMinTap,
          height: kMinTap,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: pal.btnCircle,
            border: Border.all(color: pal.btnCircleBorder, width: 1.5),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Shared close button used by PageHead on sub-pages.
class CloseCircleBtn extends StatelessWidget {
  final VoidCallback? onTap;
  const CloseCircleBtn({super.key, this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return CircleBtn(
      label: 'Close',
      onTap: onTap ?? () => Navigator.pop(context),
      child: Icon(Icons.close_rounded, size: 20, color: pal.text),
    );
  }
}

/// Light mode's header wash: a soft accent gradient pinned to the top of the
/// screen, so the header stands apart from the paper list the way the black
/// header does in dark mode. Every header piece paints the same screen-fixed
/// gradient, so the top bar, the collapsing title and the sub-header read as
/// one band however far the page has scrolled. Dark mode paints plain [Pal.bg].
class HeadWash extends SingleChildRenderObjectWidget {
  const HeadWash({super.key, super.child});

  /// How far down the screen the wash reaches before it settles into [Pal.bg].
  static double reach(BuildContext context) => MediaQuery.paddingOf(context).top + 400;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderHeadWash(Pal.of(context), kYellow, reach(context));

  @override
  void updateRenderObject(BuildContext context, RenderHeadWash renderObject) => renderObject
    ..pal = Pal.of(context)
    ..accent = kYellow
    ..reach = reach(context);
}

class RenderHeadWash extends RenderProxyBox {
  RenderHeadWash(this._pal, this._accent, this._reach);
  Pal _pal;
  Color _accent;
  double _reach;
  set pal(Pal v) {
    if (identical(v, _pal)) return;
    _pal = v;
    markNeedsPaint();
  }

  set accent(Color v) {
    if (v == _accent) return;
    _accent = v;
    markNeedsPaint();
  }

  set reach(double v) {
    if (v == _reach) return;
    _reach = v;
    markNeedsPaint();
  }

  /// This box's top on screen once transitions settle: page slides and tab
  /// scale/rise animations are skipped. A route paints once mid-slide and keeps
  /// that layer, so measuring the animated position would leave the wash
  /// shifted after the slide ends.
  double _restingTop() {
    var dy = 0.0;
    RenderObject child = this;
    var p = parent;
    while (p != null && p is! RenderView) {
      if (p is! RenderFractionalTranslation && p is! RenderTransform) {
        final m = Matrix4.identity();
        p.applyPaintTransform(child, m);
        dy += m.getTranslation().y;
      }
      child = p;
      p = p.parent;
    }
    return dy;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final rect = offset & size;
    final paint = Paint();
    if (!_pal.light) {
      paint.color = _pal.bg;
    } else {
      // Where the top of the screen sits in this layer's coordinates.
      final top = offset.dy - _restingTop();
      paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(_pal.bg, _accent, .46)!,
          Color.lerp(_pal.bg, _accent, .24)!,
          Color.lerp(_pal.bg, _accent, .08)!,
          _pal.bg,
        ],
        stops: const [0, .45, .8, 1],
      ).createShader(Rect.fromLTWH(rect.left, top, rect.width, _reach));
    }
    context.canvas.drawRect(rect, paint);
    super.paint(context, offset);
  }
}

/// Shared page title block across Today, Board, Tasks, Money and sub-pages.
class PageHead extends StatelessWidget {
  final String title;
  final String? titleMuted;
  final bool twoLine;
  final VoidCallback? onTitleTap;
  final String? titleLabel;
  final Key? titleKey;
  final String? sub;
  final Widget? action;
  final Widget trailing;
  final String? titleHeroTag;
  const PageHead({
    super.key,
    required this.title,
    this.titleMuted,
    this.twoLine = false,
    this.onTitleTap,
    this.titleLabel,
    this.titleKey,
    this.sub,
    this.action,
    required this.trailing,
    this.titleHeroTag,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final baseStyle = cond(48, FontWeight.w800, ls: -.01, height: .95, color: pal.text);
    final muted = titleMuted;
    final rich = Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          TextSpan(text: title.toUpperCase()),
          if (muted != null && twoLine) ...[
            if (onTitleTap != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: SvgIcon('chev', color: pal.sub),
                ),
              ),
            TextSpan(text: '\n${muted.toUpperCase()}'),
          ] else ...[
            if (muted != null)
              TextSpan(
                text: ' ${muted.toUpperCase()}',
                style: TextStyle(color: pal.sub),
              ),
            if (onTitleTap != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: SvgIcon('chev', color: pal.sub),
                ),
              ),
          ],
        ],
      ),
    );

    final reduce = MediaQuery.disableAnimationsOf(context);
    Widget heading = FittedBox(key: titleKey, fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: rich);
    if (titleKey != null) {
      heading = AnimatedSwitcher(
        duration: Duration(milliseconds: reduce ? 100 : 180),
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
        child: heading,
      );
    }
    if (onTitleTap != null) {
      heading = Semantics(
        button: true,
        label: titleLabel ?? title,
        excludeSemantics: true,
        child: Pressable(
          scale: .98,
          onTap: onTitleTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinTap),
            child: Align(alignment: Alignment.centerLeft, child: heading),
          ),
        ),
      );
    }
    if (titleHeroTag != null) {
      heading = HeroMode(
        enabled: !reduce,
        child: Hero(
          tag: titleHeroTag!,
          flightShuttleBuilder: (_, anim, dir, fromCtx, toCtx) {
            Widget unwrap(BuildContext c) => c.widget is Hero ? (c.widget as Hero).child : c.widget;
            final card = unwrap(dir == HeroFlightDirection.push ? fromCtx : toCtx);
            final page = unwrap(dir == HeroFlightDirection.push ? toCtx : fromCtx);
            return AnimatedBuilder(
              animation: anim,
              builder: (_, _) {
                final t = Curves.easeInOutCubic.transform(anim.value);
                return Material(
                  type: MaterialType.transparency,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      if (t < 1)
                        Opacity(
                          opacity: 1 - t,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: card),
                          ),
                        ),
                      if (t > 0)
                        Opacity(
                          opacity: t,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: page),
                          ),
                        ),
                    ],
                  ),
                );
              },
            );
          },
          child: Material(type: MaterialType.transparency, child: heading),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(sub!, style: inter(12, FontWeight.w800, ls: .08, color: pal.sub)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Row(mainAxisSize: MainAxisSize.min, children: [?action, trailing]),
        ],
      ),
    );
  }
}

/// Configuration for a collapsing [PageHead] inside [CollapsingPage].
class PageHeadConfig {
  final String title;
  final String? titleMuted, sub, titleLabel;
  final bool twoLine;
  final Key? titleKey;
  final VoidCallback? onTitleTap;
  final Widget? action, compactExtra;
  final Widget trailing;
  const PageHeadConfig({
    required this.title,
    this.titleMuted,
    this.sub,
    this.twoLine = false,
    this.titleKey,
    this.titleLabel,
    this.onTitleTap,
    this.action,
    this.compactExtra,
    required this.trailing,
  });
}

/// Shared collapsing scroll layout for Today, Board, Tasks, and Money:
/// collapses the large [PageHead] into a compact pinned bar on scroll,
/// scrolls optional [subHeader] widgets away, and paints [panelSlivers]
/// edge-to-edge on [Pal.board].
///
/// The header's two heights come from laying out the real expanded and
/// compact headers ([SliverResizingHeader] prototypes), so they stay right
/// at any text size and whatever the header holds; nothing is estimated.
class CollapsingPage extends StatelessWidget {
  final PageHeadConfig head;
  final List<Widget> subHeader;
  final List<Widget> panelSlivers;
  final Key? scrollKey;
  final Widget Function(Widget child)? wrapScroll;
  final double bottomPad;
  const CollapsingPage({
    super.key,
    required this.head,
    this.subHeader = const [],
    required this.panelSlivers,
    this.scrollKey,
    this.wrapScroll,
    this.bottomPad = 120,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    Widget frame(Widget child) => HeadWash(
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: child),
    );
    final range = _HeadRange();
    Widget scroll = CustomScrollView(
      key: scrollKey,
      slivers: [
        SliverResizingHeader(
          minExtentPrototype: _Prototype(ExcludeSemantics(child: frame(_CompactHead(head)))),
          maxExtentPrototype: _Prototype(ExcludeSemantics(child: frame(_ExpandedHead(head)))),
          child: frame(
            _CrossfadeByHeight(
              rule: pal.rule,
              range: range,
              expanded: _ExpandedHead(head),
              compact: _CompactHead(head),
            ),
          ),
        ),
        for (final w in subHeader)
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: w),
          ),
        DecoratedSliver(
          decoration: BoxDecoration(
            color: pal.board,
            border: Border(top: BorderSide(color: pal.rule, width: 2)),
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              ...panelSlivers,
              SliverFillRemaining(hasScrollBody: false, child: SizedBox(height: bottomPad)),
            ],
          ),
        ),
      ],
    );
    // Never rest half-collapsed: let go mid-squeeze and the header settles
    // open or closed, whichever is nearer (open when the page is too short
    // to close it all the way).
    scroll = NotificationListener<ScrollEndNotification>(
      onNotification: (n) {
        final m = n.metrics, r = range.value;
        if (n.depth != 0 || m.axis != Axis.vertical || r <= 0) return false;
        final off = m.pixels;
        if (off <= 0 || off >= r) return false;
        final to = off < r / 2 || m.maxScrollExtent < r ? 0.0 : r;
        final pos = Scrollable.maybeOf(n.context!)?.position;
        final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (pos != null) {
          Future.microtask(() {
            if (pos.hasPixels && (pos.pixels - off).abs() < .5) {
              reduce
                  ? pos.jumpTo(to)
                  : pos.animateTo(to, duration: const Duration(milliseconds: 260), curve: Motion.smooth);
            }
          });
        }
        return false;
      },
      child: scroll,
    );
    if (wrapScroll != null) scroll = wrapScroll!(scroll);
    return scroll;
  }
}

class _ExpandedHead extends StatelessWidget {
  final PageHeadConfig head;
  const _ExpandedHead(this.head);
  @override
  Widget build(BuildContext context) => PageHead(
    title: head.title,
    titleMuted: head.titleMuted,
    twoLine: head.twoLine,
    titleKey: head.titleKey,
    titleLabel: head.titleLabel,
    onTitleTap: head.onTitleTap,
    sub: head.sub,
    action: head.action,
    trailing: head.trailing,
  );
}

/// The pinned bar: one-line title (and an optional figure) left, actions right.
class _CompactHead extends StatelessWidget {
  final PageHeadConfig head;
  const _CompactHead(this.head);
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final text = '${head.title.toUpperCase()}${head.titleMuted != null ? ' ${head.titleMuted!.toUpperCase()}' : ''}';
    Widget heading = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: cond(24, FontWeight.w800, ls: .01, color: pal.text)),
          if (head.onTitleTap != null) ...[const SizedBox(width: 6), SvgIcon('chev', size: 14, color: pal.sub)],
        ],
      ),
    );
    if (head.onTitleTap != null) {
      heading = Semantics(
        button: true,
        label: head.titleLabel ?? head.title,
        excludeSemantics: true,
        child: Pressable(
          scale: .98,
          onTap: head.onTitleTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kMinTap),
            child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: heading),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinTap),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, b) => Row(
                  children: [
                    Flexible(child: heading),
                    if (head.compactExtra != null) ...[
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: b.maxWidth * 0.4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: head.compactExtra,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Row(mainAxisSize: MainAxisSize.min, children: [?head.action, head.trailing]),
          ],
        ),
      ),
    );
  }
}

/// Fills the header's current height: the expanded head fades out over the
/// first 55% of the squeeze and the compact bar fades in over the rest, with
/// a hairline under it once it's mostly collapsed. Both are laid out at
/// their natural heights, so the progress is exact; only the one in front
/// takes taps and is read out.
class _CrossfadeByHeight extends MultiChildRenderObjectWidget {
  final Color rule;
  final _HeadRange range;
  _CrossfadeByHeight({required this.rule, required this.range, required Widget expanded, required Widget compact})
    : super(children: [expanded, compact]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCrossfade(rule)..range = range;

  @override
  void updateRenderObject(BuildContext context, _RenderCrossfade r) => r
    ..rule = rule
    ..range = range;

  @override
  MultiChildRenderObjectElement createElement() => _CrossfadeElement(this);
}

/// Only the head in front counts as on screen (for finders and inspectors).
class _CrossfadeElement extends MultiChildRenderObjectElement {
  _CrossfadeElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if (children.length < 2) return;
    final r = renderObject as _RenderCrossfade;
    visitor(r._compactInFront ? children.last : children.first);
  }
}

/// A header laid out only to size [SliverResizingHeader]; never shown, so
/// it's offstage for finders and inspectors.
class _Prototype extends SingleChildRenderObjectWidget {
  const _Prototype(Widget child) : super(child: child);

  @override
  RenderObject createRenderObject(BuildContext context) => RenderProxyBox();

  @override
  SingleChildRenderObjectElement createElement() => _PrototypeElement(this);
}

class _PrototypeElement extends SingleChildRenderObjectElement {
  _PrototypeElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {}
}

class _CrossfadeData extends ContainerBoxParentData<RenderBox> {}

/// The header's squeeze range, written at layout, read when a scroll ends.
class _HeadRange {
  double value = 0;
}

class _RenderCrossfade extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _CrossfadeData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _CrossfadeData> {
  _RenderCrossfade(this._rule);

  /// How far the header squeezes (expanded − compact height), for snapping.
  double _range = 0;
  _HeadRange? _out;
  set range(_HeadRange v) {
    _out = v..value = _range;
  }

  Color _rule;
  set rule(Color v) {
    if (v == _rule) return;
    _rule = v;
    markNeedsPaint();
  }

  /// 0 = fully expanded, 1 = fully collapsed.
  double _t = 0;
  final _expandedLayer = LayerHandle<OpacityLayer>();
  final _compactLayer = LayerHandle<OpacityLayer>();
  final _clipLayer = LayerHandle<ClipRectLayer>();

  RenderBox get _expanded => firstChild!;
  RenderBox get _compact => lastChild!;
  bool get _compactInFront => _t >= .55;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _CrossfadeData) child.parentData = _CrossfadeData();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    final loose = BoxConstraints(minWidth: w, maxWidth: w);
    _expanded.layout(loose, parentUsesSize: true);
    _compact.layout(loose, parentUsesSize: true);
    final e = _expanded.size.height, c = _compact.size.height;
    size = constraints.constrain(Size(w, e));
    final h = size.height;
    _t = e - c <= 0 ? 0 : ((e - h) / (e - c)).clamp(0.0, 1.0);
    _range = math.max(0, e - c);
    _out?.value = _range;
    (_expanded.parentData! as _CrossfadeData).offset = Offset.zero;
    (_compact.parentData! as _CrossfadeData).offset = Offset(0, math.max(0, (h - c) / 2));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = constraints.maxWidth;
    return constraints.constrain(Size(w, _expanded.getDryLayout(BoxConstraints(minWidth: w, maxWidth: w)).height));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final a = (1 - _t / .55).clamp(0.0, 1.0);
    final b = ((_t - .55) / .45).clamp(0.0, 1.0);
    _clipLayer.layer = context.pushClipRect(needsCompositing, offset, Offset.zero & size, (context, offset) {
      _expandedLayer.layer = a <= 0
          ? null
          : context.pushOpacity(
              offset,
              (a * 255).round(),
              (c, o) => c.paintChild(_expanded, o + _childOffset(_expanded)),
              oldLayer: _expandedLayer.layer,
            );
      _compactLayer.layer = b <= 0
          ? null
          : context.pushOpacity(
              offset,
              (b * 255).round(),
              (c, o) => c.paintChild(_compact, o + _childOffset(_compact)),
              oldLayer: _compactLayer.layer,
            );
    }, oldLayer: _clipLayer.layer);
    final line = _t > .65 ? ((_t - .65) / .35).clamp(0.0, 1.0) : 0.0;
    if (line > 0) {
      final y = offset.dy + size.height - 1;
      context.canvas.drawRect(
        Rect.fromLTWH(offset.dx - 18, y, size.width + 36, 1),
        Paint()..color = _rule.withValues(alpha: _rule.a * line),
      );
    }
  }

  Offset _childOffset(RenderBox child) => (child.parentData! as _CrossfadeData).offset;

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = _compactInFront ? _compact : _expanded;
    return result.addWithPaintOffset(
      offset: _childOffset(child),
      position: position,
      hitTest: (r, p) => child.hitTest(r, position: p),
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_compactInFront ? _compact : _expanded);

  @override
  void dispose() {
    _expandedLayer.layer = null;
    _compactLayer.layer = null;
    _clipLayer.layer = null;
    super.dispose();
  }
}

/// Opens a bottom sheet with the web app's look.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final pal = Pal.of(context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  // The status bar's height from the window itself: the page's MediaQuery
  // (inside a Scaffold) and the sheet's own both have it removed.
  final topSafe = MediaQueryData.fromView(View.of(context)).viewPadding.top;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: pal.scrim,
    sheetAnimationStyle: AnimationStyle(
      duration: reduce ? const Duration(milliseconds: 120) : Motion.smoothDur,
      reverseDuration: Duration(milliseconds: reduce ? 100 : 280),
      curve: reduce ? Curves.linear : Motion.smooth,
    ),
    builder: (ctx) => PalScope(
      pal: pal,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          // Never taller than the space between the status bar and the
          // keyboard, so the top row can't slide under the clock.
          constraints: BoxConstraints(
            maxHeight: math.max(
              0,
              math.min(
                MediaQuery.sizeOf(ctx).height * .9,
                MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom - topSafe - 8,
              ),
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            padding: EdgeInsets.fromLTRB(18, 20, 18, 20 + MediaQuery.paddingOf(ctx).bottom),
            child: SingleChildScrollView(child: builder(ctx)),
          ),
        ),
      ),
    ),
  );
}

/// Sheet title row: big condensed title + ✕ (>= 48dp touch target).
class SheetHead extends StatelessWidget {
  final String title;
  const SheetHead(this.title, {super.key});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(title.toUpperCase(), style: cond(28, FontWeight.w800, color: pal.ink)),
          ),
          Semantics(
            button: true,
            label: 'Close',
            excludeSemantics: true,
            child: Pressable(
              scale: .85,
              onTap: () => Navigator.pop(context),
              child: SizedBox(
                width: kMinTap,
                height: kMinTap,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pal.btn, shape: BoxShape.circle),
                    child: Icon(Icons.close_rounded, size: 18, color: pal.ink),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum BtnKind { plain, yellow, red }

/// Full-width uppercase button used in sheets.
class SheetBtn extends StatelessWidget {
  final String label;
  final BtnKind kind;
  final VoidCallback? onTap;
  const SheetBtn(this.label, {super.key, this.kind = BtnKind.plain, this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final (bg, fg) = switch (kind) {
      BtnKind.yellow => (kYellow, pal.onAccent),
      BtnKind.red => (pal.redBtn, Colors.white),
      BtnKind.plain => (pal.btn, pal.ink),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Pressable(
        scale: .97,
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: kMinTap),
            padding: const EdgeInsets.all(14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Text(label.toUpperCase(), style: cond(16, FontWeight.w800, ls: .06, color: fg)),
          ),
        ),
      ),
    );
  }
}

class AskBtn<T> {
  final String label;
  final T value;
  final BtnKind kind;
  const AskBtn(this.label, this.value, [this.kind = BtnKind.plain]);
}

/// Confirmation sheet; resolves to the tapped button's value, or null on cancel.
Future<T?> ask<T>(BuildContext context, String title, String text, List<AskBtn<T>> btns) {
  return showSheet<T>(context, (ctx) {
    final pal = Pal.of(ctx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(title.toUpperCase(), style: cond(28, FontWeight.w800, color: pal.ink)),
        ),
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(text, style: inter(14, FontWeight.w500, color: pal.label, height: 1.45)),
          ),
        for (final b in btns) SheetBtn(b.label, kind: b.kind, onTap: () => Navigator.pop(ctx, b.value)),
        SheetBtn('Cancel', onTap: () => Navigator.pop(ctx)),
      ],
    );
  });
}

/// Option list sheet (stands in for the web app's <select>).
Future<T?> pickOption<T>(BuildContext context, String title, List<(T, String)> options, T current) {
  return showSheet<T>(context, (ctx) {
    final pal = Pal.of(ctx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(title),
        for (final (v, label) in options)
          InkWell(
            onTap: tapped(() => Navigator.pop(ctx, v)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: pal.panelRule)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: inter(16, FontWeight.w500, color: pal.ink)),
                  ),
                  if (v == current) Icon(Icons.check, color: pal.accentInk, size: 20),
                ],
              ),
            ),
          ),
      ],
    );
  });
}

AppState? _maybeApp(BuildContext context) {
  try {
    return Provider.of<AppState>(context, listen: false);
  } on ProviderNotFoundException catch (_) {
    return null;
  }
}

class _WeekStartMaterialLocalizations extends DefaultMaterialLocalizations {
  final int _firstDay;
  const _WeekStartMaterialLocalizations(this._firstDay);
  @override
  int get firstDayOfWeekIndex => _firstDay;
}

class _WeekStartLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  final int firstDayIndex;
  const _WeekStartLocalizationsDelegate(this.firstDayIndex);
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) async => _WeekStartMaterialLocalizations(firstDayIndex);
  @override
  bool shouldReload(_WeekStartLocalizationsDelegate old) => old.firstDayIndex != firstDayIndex;
}

/// Date picker themed to match.
Future<DateTime?> pickDate(BuildContext context, DateTime initial, {int? weekStart}) {
  final pal = Pal.of(context);
  final ws = normalizeWeekStart(weekStart ?? _maybeApp(context)?.weekStart);
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    builder: (ctx, child) => Theme(
      data: pickerTheme(pal),
      child: Localizations.override(context: ctx, delegates: [_WeekStartLocalizationsDelegate(ws % 7)], child: child),
    ),
  );
}

Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initial, {bool? use24h}) {
  final pal = Pal.of(context);
  final u24 = use24h ?? _maybeApp(context)?.use24h;
  return showTimePicker(
    context: context,
    initialTime: initial,
    builder: (ctx, child) {
      final themed = Theme(data: pickerTheme(pal), child: child!);
      if (u24 == null) return themed;
      return MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: u24),
        child: themed,
      );
    },
  );
}

ThemeData pickerTheme(Pal pal) {
  final scheme = pal.light
      ? ColorScheme.light(primary: pal.onBg, onPrimary: kYellow, surface: pal.panel, onSurface: pal.ink)
      : ColorScheme.dark(primary: kYellow, onPrimary: pal.onAccent, surface: pal.panel, onSurface: pal.ink);
  return ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: 'Inter');
}

/// The yellow pill in a page header that jumps back to today (or this month).
/// Pops in when [show] turns on and out when it turns off.
class JumpBackPill extends StatelessWidget {
  final String label;
  final bool show;
  final VoidCallback onTap;
  const JumpBackPill({super.key, required this.label, required this.show, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return AnimatedSwitcher(
      duration: Motion.bouncyDur,
      reverseDuration: const Duration(milliseconds: 180),
      switchInCurve: Motion.bouncy,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: anim.drive(Tween(begin: .6, end: 1)), child: child),
      ),
      child: !show
          ? const SizedBox.shrink(key: ValueKey('hidden'))
          : Pressable(
              key: const ValueKey('shown'),
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
                margin: const EdgeInsets.only(right: 10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(kMinTap / 2)),
                child: Text(label, style: cond(15, FontWeight.w800, ls: .06, color: pal.onAccent)),
              ),
            ),
    );
  }
}

/// Scrolls a sideways row (only the row, not the sheet or page around it) so
/// the item built at [item] is fully on screen. [row] is the row's own context.
void revealInRow(ScrollController scroll, BuildContext row, BuildContext? item) {
  final box = item?.findRenderObject() as RenderBox?;
  final rowBox = row.findRenderObject() as RenderBox?;
  if (box == null || rowBox == null || !scroll.hasClients || !box.attached) return;
  final x = box.localToGlobal(Offset.zero, ancestor: rowBox).dx;
  final double to;
  if (x < 0) {
    to = scroll.offset + x;
  } else if (x + box.size.width > rowBox.size.width) {
    to = scroll.offset + x + box.size.width - rowBox.size.width;
  } else {
    return;
  }
  final target = to.clamp(0.0, scroll.position.maxScrollExtent);
  if (MediaQuery.disableAnimationsOf(row)) {
    scroll.jumpTo(target);
  } else {
    unawaited(scroll.animateTo(target, duration: Motion.snappyDur, curve: Motion.smooth));
  }
}
