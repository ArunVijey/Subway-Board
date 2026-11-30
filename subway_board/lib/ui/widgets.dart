// Small shared widgets: icons, line badges, switch, sheets, pickers.
import 'package:flutter/material.dart';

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
        border: outline ? Border.all(color: Colors.black, width: 2.5) : null,
      ),
      child: Text(line.label,
          style: cond(fontSize, FontWeight.w800, color: outline ? Colors.black : (darkTextOn(line.color) ? Colors.black : Colors.white))),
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
    return Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tapped(onChanged == null ? null : () => onChanged!(!value)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Opacity(
            opacity: onChanged == null ? .4 : 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              width: 50,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: value ? kYellow : pal.switchOff, borderRadius: BorderRadius.circular(15)),
              child: AnimatedAlign(
                duration: Motion.bouncyDur,
                curve: Motion.bouncy,
                alignment: value ? Alignment.centerRight : Alignment.centerLeft,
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
          width: 48,
          height: 48,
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
                  child: SvgIcon('chev', size: 22, color: pal.sub),
                ),
              ),
            TextSpan(text: '\n${muted.toUpperCase()}'),
          ] else ...[
            if (muted != null) TextSpan(text: ' ${muted.toUpperCase()}', style: TextStyle(color: pal.sub)),
            if (onTitleTap != null)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: SvgIcon('chev', size: 22, color: pal.sub),
                ),
              ),
          ],
        ],
      ),
    );

    Widget heading = FittedBox(
      key: titleKey,
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: rich,
    );
    if (titleKey != null) {
      heading = AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.topLeft, children: [...prev, ?cur]),
        child: heading,
      );
    }
    if (onTitleTap != null) {
      heading = Semantics(
        button: true,
        label: titleLabel ?? title,
        excludeSemantics: true,
        child: Pressable(scale: .98, onTap: onTitleTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Align(alignment: Alignment.centerLeft, child: heading))),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 18, 0, 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            heading,
            if (sub != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(sub!, style: inter(12, FontWeight.w800, ls: .08, color: pal.sub)),
              ),
          ]),
        ),
        const SizedBox(width: 10),
        Row(mainAxisSize: MainAxisSize.min, children: [
          ?action,
          trailing,
        ]),
      ]),
    );
  }
}

/// Opens a bottom sheet with the web app's look.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final pal = Pal.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: pal.scrim,
    sheetAnimationStyle: AnimationStyle(
      duration: Motion.smoothDur,
      reverseDuration: const Duration(milliseconds: 280),
      curve: Motion.smooth,
    ),
    builder: (ctx) => PalScope(
      pal: pal,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .9),
          child: Container(
            decoration: BoxDecoration(color: pal.panel, borderRadius: const BorderRadius.vertical(top: Radius.circular(22))),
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
      child: Row(children: [
        Expanded(child: Text(title.toUpperCase(), style: cond(28, FontWeight.w800, color: pal.ink))),
        Semantics(
          button: true,
          label: 'Close',
          excludeSemantics: true,
          child: Pressable(
            scale: .85,
            onTap: () => Navigator.pop(context),
            child: SizedBox(
              width: 48,
              height: 48,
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
      ]),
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
            constraints: const BoxConstraints(minHeight: 48),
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
    ]);
  });
}

/// Option list sheet (stands in for the web app's <select>).
Future<T?> pickOption<T>(BuildContext context, String title, List<(T, String)> options, T current) {
  return showSheet<T>(context, (ctx) {
    final pal = Pal.of(ctx);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHead(title),
      for (final (v, label) in options)
        InkWell(
          onTap: tapped(() => Navigator.pop(ctx, v)),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.panelRule))),
            child: Row(children: [
              Expanded(child: Text(label, style: inter(16, FontWeight.w500, color: pal.ink))),
              if (v == current) Icon(Icons.check, color: pal.accentInk, size: 20),
            ]),
          ),
        ),
    ]);
  });
}

/// Date picker themed to match.
Future<DateTime?> pickDate(BuildContext context, DateTime initial) {
  final pal = Pal.of(context);
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    builder: (ctx, child) => Theme(data: pickerTheme(pal), child: child!),
  );
}

Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initial) {
  final pal = Pal.of(context);
  return showTimePicker(
    context: context,
    initialTime: initial,
    builder: (ctx, child) => Theme(data: pickerTheme(pal), child: child!),
  );
}

ThemeData pickerTheme(Pal pal) {
  final scheme = pal.light
      ? ColorScheme.light(primary: pal.onBg, onPrimary: kYellow, surface: pal.panel, onSurface: pal.ink)
      : ColorScheme.dark(primary: kYellow, onPrimary: pal.onAccent, surface: pal.panel, onSurface: pal.ink);
  return ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: 'Inter');
}
