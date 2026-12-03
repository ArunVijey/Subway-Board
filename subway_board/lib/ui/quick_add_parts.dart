// The quick-add sheet's building blocks: the tool buttons and grid, labels,
// suggestion and step rows, and the layout that keeps every mode one height.
part of 'quick_add.dart';

Color _toolIconColor(Pal pal, {required bool on}) => on ? pal.onFg : pal.ink;

/// One button of the tool grid: fills its cell, icon and label centred. When
/// it holds a value and [onClear] is given, its right end is a ✕ that drops it.
class _Tool extends StatelessWidget {
  final String label;
  final Widget icon;
  final VoidCallback? onTap;
  final bool on;
  final VoidCallback? onClear;
  const _Tool(this.label, this.icon, this.onTap, {this.on = false, this.onClear});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final clear = onClear;
    final clearable = on && clear != null;
    final main = Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.snappyDur,
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: EdgeInsets.fromLTRB(8, 6, clearable ? 40 : 8, 6),
          decoration: BoxDecoration(color: on ? pal.onBg : pal.field, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              icon,
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1, style: Typo.meta(color: on ? pal.onFg : pal.ink).strong),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!clearable) return main;
    return Stack(
      children: [
        main,
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: kMinTap,
          child: Semantics(
            button: true,
            label: 'Clear $label',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                tick();
                clear();
              },
              child: Center(child: Icon(Icons.close_rounded, size: 16, color: pal.onFg.withValues(alpha: .7))),
            ),
          ),
        ),
      ],
    );
  }
}

/// The tools, three to a row; a shorter last row stretches across, so
/// there's never a hole (event mode, the widget's window without More).
class _ToolGrid extends StatelessWidget {
  final List<Widget> tools;
  const _ToolGrid(this.tools);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var r = 0; r < tools.length; r += 3)
        Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
          child: Row(
            children: [
              for (var c = r; c < math.min(r + 3, tools.length); c++) ...[
                if (c > r) const SizedBox(width: 8),
                Expanded(child: tools[c]),
              ],
            ],
          ),
        ),
    ],
  );
}

/// A small caption above a group of controls ("FROM ACCOUNT").
class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 4),
    child: Text(text, style: Typo.tag(color: Pal.of(context).label)),
  );
}

/// The round ✕ that closes the sheet.
class _CloseButton extends StatelessWidget {
  final VoidCallback onTap;
  const _CloseButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: 'Close',
      excludeSemantics: true,
      child: Pressable(
        scale: .85,
        onTap: onTap,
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
    );
  }
}

/// "ALL ›" by the spend / income switch: every category in a grid.
class _AllCategories extends StatelessWidget {
  final VoidCallback? onTap;
  const _AllCategories({required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'All categories',
    excludeSemantics: true,
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        child: Align(
          alignment: Alignment.centerRight,
          widthFactor: 1,
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text('ALL ›', style: Typo.label(color: Pal.of(context).accentInk)),
          ),
        ),
      ),
    ),
  );
}

/// Both accounts of a transfer, each balance before → after.
class _TransferPreview extends StatelessWidget {
  final Account? from, to;
  final int fromBalance, toBalance, amount;
  final String Function(int minor) cash;
  const _TransferPreview({
    required this.from,
    required this.to,
    required this.fromBalance,
    required this.toBalance,
    required this.amount,
    required this.cash,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    Widget side(Account? a, String fallback, int balance, int change, Color moved, CrossAxisAlignment align) => Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          a?.name.toUpperCase() ?? fallback,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Typo.tag(color: pal.label),
        ),
        Text(
          amount > 0 ? '${cash(balance)} → ${cash(balance + change)}' : cash(balance),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Typo.tag(color: amount > 0 ? moved : pal.ink).tight.num,
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(child: side(from, 'FROM', fromBalance, -amount, pal.red, CrossAxisAlignment.start)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Icon(Icons.arrow_forward_rounded, size: 16, color: pal.accentInk),
          ),
          Expanded(child: side(to, 'TO', toBalance, amount, pal.green, CrossAxisAlignment.end)),
        ],
      ),
    );
  }
}

/// Why the category is what it is. Always takes its line, so the sheet
/// doesn't move as you type.
class _CatReasonLine extends StatelessWidget {
  final String? text;
  final bool unsure;
  const _CatReasonLine({required this.text, required this.unsure});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Opacity(
            opacity: text == null ? 0 : 1,
            child: Icon(
              unsure ? Icons.help_outline_rounded : Icons.check_rounded,
              size: 14,
              color: unsure ? pal.accentInk : pal.label,
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              text ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Typo.caption(color: pal.label),
            ),
          ),
        ],
      ),
    );
  }
}

/// Past titles that start like the typed one, in a sideways row.
class _TitleSuggestions extends StatelessWidget {
  final List<String> titles;
  final ValueChanged<String> onPick;

  /// Shown first in the row (the amount read).
  final Widget? lead;
  const _TitleSuggestions({required this.titles, required this.onPick, this.lead});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(16) + 32,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          if (lead case final w?)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(child: w),
            ),
          for (final s in titles)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Pressable(
                scale: .92,
                onTap: () => onPick(s),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: kMinTap),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: pal.label.withValues(alpha: .45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.history_rounded, size: 15, color: pal.label),
                          const SizedBox(width: 5),
                          Text(s, style: Typo.meta(color: pal.ink).strong),
                        ],
                      ),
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

/// Says what switching mode did to a typed day ("fri" was next Friday, now last).
class _ModeDateNote extends StatelessWidget {
  final String text;
  const _ModeDateNote(this.text);

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(Icons.swap_horiz_rounded, size: 15, color: pal.accentInk),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: Typo.meta(color: pal.label).strong),
          ),
        ],
      ),
    );
  }
}

/// A task's steps as typed: one field each, ✕ to remove, Enter for the next.
class _StepsEditor extends StatelessWidget {
  final List<(TextEditingController, FocusNode)> steps;
  final Color color;
  final VoidCallback onNext;
  final ValueChanged<int> onRemove;
  const _StepsEditor({required this.steps, required this.color, required this.onNext, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      children: [
        for (final (i, (c, f)) in steps.indexed)
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 2),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: c,
                  focusNode: f,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => onNext(),
                  style: Typo.body(color: pal.ink),
                  cursorColor: pal.accent,
                  decoration: InputDecoration(
                    hintText: 'Step ${i + 1}',
                    hintStyle: Typo.body(color: pal.placeholder),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Remove step',
                excludeSemantics: true,
                child: Pressable(
                  scale: .8,
                  onTap: () => onRemove(i),
                  child: SizedBox(
                    width: kMinTap,
                    height: kMinTap,
                    child: Center(child: Icon(Icons.close, size: 17, color: pal.label)),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// "Log and add another": a square beside the Money button, ＋ with how many
/// this sheet has logged so far (faded until there's an amount to log).
class _LogAnother extends StatelessWidget {
  final int logged;
  final VoidCallback? onTap;
  const _LogAnother({required this.logged, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final ink = onTap != null ? pal.ink : pal.label;
    final label = [if (onTap != null) 'Log and add another', if (logged > 0) '$logged logged'].join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          scale: .94,
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.tint,
            constraints: const BoxConstraints(minWidth: 60, minHeight: kMinTap),
            // The same padding and label line as the button beside it, so
            // the two are one height without measuring (and the sheet with
            // them is as tall as with the button alone).
            padding: const EdgeInsets.all(14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: pal.btn, borderRadius: BorderRadius.circular(12)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgIcon('plus', size: 18, color: ink),
                if (logged > 0) const SizedBox(width: 6),
                Text(logged > 0 ? '$logged' : '', style: Typo.label(color: ink).num),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Example lines under the button while the field is empty.
class _ExampleHint extends StatelessWidget {
  final String text;
  const _ExampleHint(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: Typo.meta(height: kProseHeight, color: Pal.of(context).label),
    ),
  );
}

/// Lays out each of `ghosts` only to measure them (never painted, touched or
/// read out), then gives `child` at least the tallest one's height. A child
/// Column with MainAxisSize.min spreads its extra space by its own alignment.
class _MatchHeight extends MultiChildRenderObjectWidget {
  _MatchHeight({required List<Widget> ghosts, required Widget child})
    : super(
        children: [
          for (final g in ghosts) ExcludeFocus(child: TickerMode(enabled: false, child: g)),
          child,
        ],
      );
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMatchHeight();

  @override
  MultiChildRenderObjectElement createElement() => _MatchHeightElement(this);
}

/// The ghosts are offstage, like [Offstage]'s child: finders and inspectors skip them.
class _MatchHeightElement extends MultiChildRenderObjectElement {
  _MatchHeightElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if (children.isNotEmpty) visitor(children.last);
  }
}

class _MatchData extends ContainerBoxParentData<RenderBox> {}

class _RenderMatchHeight extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _MatchData>, RenderBoxContainerDefaultsMixin<RenderBox, _MatchData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MatchData) child.parentData = _MatchData();
  }

  RenderBox get _body => lastChild!;

  Iterable<RenderBox> get _ghosts sync* {
    var c = firstChild;
    while (c != null && c != lastChild) {
      yield c;
      c = childAfter(c);
    }
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    var min = 0.0;
    for (final g in _ghosts) {
      g.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
      if (g.size.height > min) min = g.size.height;
    }
    _body.layout(BoxConstraints(minWidth: w, maxWidth: w, minHeight: min), parentUsesSize: true);
    (_body.parentData! as _MatchData).offset = Offset.zero;
    size = constraints.constrain(Size(w, _body.size.height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = constraints.maxWidth;
    var min = 0.0;
    for (final g in _ghosts) {
      final h = g.getDryLayout(BoxConstraints.tightFor(width: w)).height;
      if (h > min) min = h;
    }
    final b = _body.getDryLayout(BoxConstraints(minWidth: w, maxWidth: w, minHeight: min));
    return constraints.constrain(Size(w, b.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => context.paintChild(_body, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset.zero,
    position: position,
    hitTest: (r, p) => _body.hitTest(r, position: p),
  );

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_body);
}

/// A slot as "6:00–7:30 PM" (the first AM/PM dropped when both share it),
/// "10:00 PM–2:00 AM", or "18:00–19:30".
String _spanText(int start, int len, {required bool use24h}) {
  final a = minLabel(start, use24h: use24h), b = minLabel((start + len) % (24 * 60), use24h: use24h);
  final cut = RegExp(r' ([AP]M)$');
  final sa = cut.firstMatch(a)?[1], sb = cut.firstMatch(b)?[1];
  return '${sa != null && sa == sb ? a.replaceFirst(cut, '') : a}–$b';
}

String _durText(int m) => m % 60 == 0 ? '${m ~/ 60} hr' : (m > 60 ? '${m ~/ 60} hr ${m % 60} min' : '$m min');

/// A small rounded chip that opens a picker (a bill's category or account).
/// One line of common start times for an event (scrolls if it must).
class _TimePresets extends StatelessWidget {
  static const times = [9 * 60, 12 * 60, 15 * 60, 18 * 60, 20 * 60];
  final int? value;
  final bool use24h;
  final ValueChanged<int> onPick;

  /// Opens the clock for a time that isn't one of [times].
  final VoidCallback onOther;
  const _TimePresets({required this.value, required this.use24h, required this.onPick, required this.onOther});

  /// "9 AM", "6 PM" (or "09:00" on the 24-hour clock): short enough for one line.
  String _short(int t) =>
      use24h ? minLabel(t, use24h: true) : '${(t ~/ 60 + 11) % 12 + 1} ${t < 12 * 60 ? 'AM' : 'PM'}';

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final v = value;
    final custom = v != null && !times.contains(v);
    Widget chip(String text, bool on, String label, VoidCallback onTap, {Widget? lead, Widget? tail}) => Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: () {
          tick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTap, minWidth: kMinTap),
          child: Center(
            child: AnimatedContainer(
              duration: Motion.snappyDur,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              decoration: BoxDecoration(color: on ? pal.onBg : pal.field, borderRadius: BorderRadius.circular(10)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ?lead,
                    Text(text, style: Typo.meta(color: on ? pal.onFg : pal.ink).strong),
                    ?tail,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final items = <Widget>[
      for (final t in times)
        chip(
          _short(t),
          v == t,
          v == t ? 'At ${minLabel(t, use24h: use24h)}, tap to clear' : 'At ${minLabel(t, use24h: use24h)}',
          () => onPick(t),
        ),
      // Any other time: shown here once picked, and tapping it clears it.
      custom
          ? chip(
              minLabel(v, use24h: use24h),
              true,
              'At ${minLabel(v, use24h: use24h)}, tap to clear',
              () => onPick(v),
              tail: Padding(
                padding: const EdgeInsets.only(left: 5),
                child: Icon(Icons.close_rounded, size: 14, color: pal.onFg),
              ),
            )
          : chip('Other…', false, 'Pick another time', onOther),
    ];
    // Six equal cells across the sheet: all visible, nothing to scroll.
    return Row(
      children: [
        for (final (i, w) in items.indexed) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: w)],
      ],
    );
  }
}

class _MiniChip extends StatelessWidget {
  final String text;
  final Color? color;
  final VoidCallback onTap;
  const _MiniChip({required this.text, required this.onTap, this.color});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final c = color;
    final fg = c == null ? pal.ink : onColor(c);
    return Pressable(
      scale: .92,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c ?? pal.field, borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: Typo.meta(color: fg).strong),
            const SizedBox(width: 3),
            Icon(Icons.expand_more_rounded, size: 16, color: c == null ? pal.label : fg.withValues(alpha: .72)),
          ],
        ),
      ),
    );
  }
}

/// "Log as spend · Food": a task line that reads like a past spend, one tap
/// from MONEY. Never switches by itself.
class _SpendSwitch extends StatelessWidget {
  final String cat;
  final VoidCallback onTap;
  const _SpendSwitch({required this.cat, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: 'Log as a spend under $cat instead',
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: pal.accentInk, width: 1.4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.swap_horiz_rounded, size: 16, color: pal.accentInk),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Log as spend · $cat',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.meta(color: pal.ink).strong,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An "Also" switch: outlined with a + when off, solid yellow with a tick when on.
class _AlsoChip extends StatelessWidget {
  final bool on;
  final String label, semantics;
  final VoidCallback onTap;
  const _AlsoChip({super.key, required this.on, required this.label, required this.semantics, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fg = on ? pal.onAccent : pal.ink;
    return Semantics(
      button: true,
      toggled: on,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : Motion.snappyDur,
          curve: Motion.snappy,
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          decoration: BoxDecoration(
            color: on ? pal.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: on ? pal.accent : pal.label.withValues(alpha: .55), width: 1.4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: reduce ? Duration.zero : Motion.snappyDur,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: on
                    ? SvgIcon('check', key: const ValueKey('on'), size: 14, color: fg)
                    : Icon(Icons.add, key: const ValueKey('off'), size: 16, color: fg),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1, style: Typo.meta(color: fg).strong),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ParsedChip extends StatelessWidget {
  final String label;
  final VoidCallback onClear;
  const _ParsedChip({super.key, required this.label, required this.onClear});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final chip = Semantics(
      button: true,
      label: '$label, tap to remove',
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: onClear,
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          decoration: BoxDecoration(
            color: pal.accent.withValues(alpha: pal.light ? .35 : .16),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: pal.accent.withValues(alpha: .7), width: 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: Typo.meta(color: pal.ink).strong),
              const SizedBox(width: 4),
              Icon(Icons.close, size: 14, color: pal.label),
            ],
          ),
        ),
      ),
    );
    if (reduce) return chip;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.bouncyDur,
      curve: Motion.bouncy,
      builder: (_, v, child) => Transform.scale(
        scale: .7 + .3 * v,
        child: Opacity(opacity: v.clamp(0.0, 1.0), child: child),
      ),
      child: chip,
    );
  }
}
