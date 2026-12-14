// Small shared widgets: icons, line badges, switch, sheets, pickers.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/model.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'icons.dart';
import 'motion.dart';
import 'theme.dart';

export 'icons.dart' show SvgIcon;

part 'page_head.dart';
part 'sheets.dart';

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

  /// What TalkBack calls it, when no row around it says (a FormRow does).
  final String? label;
  const PillSwitch({super.key, required this.value, this.onChanged, this.label});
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
      label: label,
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
              decoration: BoxDecoration(
                color: on ? pal.accent : pal.switchOff,
                borderRadius: BorderRadius.circular(15),
              ),
              child: AnimatedAlign(
                duration: reduce ? Motion.reduced : Motion.bouncyDur,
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
                decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(kMinTap / 2)),
                child: Text(label, style: Typo.label(color: pal.onAccent)),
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
