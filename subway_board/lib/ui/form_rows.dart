// The rows the editor sheets are made of (task, event, transaction, category):
// a label with its control on the right, and the tappable value chip.
import 'package:material_ui/material_ui.dart';

import '../core/model.dart';
import 'haptics.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// A labelled row with a rule under it: the label (and an optional [hint]
/// under it) on the left, [control] on the right. With [controlFlex] the
/// control gets that share of the row; with null it takes only what it needs.
class FormRow extends StatelessWidget {
  final String label;
  final String? hint;
  final Widget control;
  final int? controlFlex;

  /// The hint runs the row's full width under the label and the control,
  /// not squeezed beside a wide control (one line even next to "7:00 AM
  /// tomorrow · 13 hr").
  final bool hintBelow;

  /// Makes the hint below a link (in the accent, 48 dp tall): the visible
  /// twin of a gesture on the control, like the Ends chip's long-press.
  final VoidCallback? onHint;
  const FormRow(
    this.label,
    this.control, {
    super.key,
    this.hint,
    this.controlFlex = 2,
    this.hintBelow = false,
    this.onHint,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final title = Text(label, style: Typo.body(color: pal.rowLabel));
    final link = onHint != null && hintBelow && hint != null;
    final hintText = hint == null
        ? null
        : Text(hint!, style: Typo.caption(height: 1.4, color: link ? pal.accentInk : pal.label));
    final row = _row(title, hintBelow ? null : hintText);
    // A switch is read with its row ("Leave out of budgets, switch, off")
    // and flipped by a double tap anywhere on it; alone it has no name.
    if (control is PillSwitch && !link) return MergeSemantics(child: _box(pal, link, hintBelow, hintText, row));
    return _box(pal, link, hintBelow, hintText, row);
  }

  Widget _box(Pal pal, bool link, bool hintBelow, Widget? hintText, Widget row) {
    return Container(
      // A link's 48 dp box takes the place of the bottom padding.
      padding: EdgeInsets.only(top: 12, bottom: link ? 0 : 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: hintBelow && hintText != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row,
                if (link) _link(hintText) else ...[const SizedBox(height: 2), hintText],
              ],
            )
          : row,
    );
  }

  Widget _link(Widget text) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tapped(onHint),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kMinTap),
        child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: text),
      ),
    ),
  );

  /// The label (with the hint under it, unless it goes below) and the control.
  Widget _row(Widget title, Widget? hintText) {
    final flex = controlFlex;
    return Row(
      children: [
        Expanded(
          child: hintText == null
              ? title
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, hintText]),
        ),
        const SizedBox(width: 10),
        if (flex == null)
          control
        else
          Flexible(
            flex: flex,
            child: Align(alignment: Alignment.centerRight, child: control),
          ),
      ],
    );
  }
}

/// A row's value as a tappable chip ("Mon, Dec 1", "Every week"). Faded when
/// [onTap] is null; [onClear] adds a ✕ after it; [fill] colours it in.
class FormChip extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final VoidCallback? onClear;
  final Widget? lead;
  final Color? fill;

  /// No cap of its own (55 % of the screen): the row's share limits it.
  final bool wide;
  const FormChip(this.text, this.onTap, {super.key, this.onClear, this.lead, this.fill, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final bg = fill;
    final clear = onClear;
    final chip = Pressable(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          constraints: BoxConstraints(
            minWidth: kMinTap,
            minHeight: kMinTap,
            maxWidth: wide ? double.infinity : MediaQuery.sizeOf(context).width * .55,
          ),
          decoration: BoxDecoration(color: bg ?? pal.field, borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (lead case final icon?) ...[icon, const SizedBox(width: 7)],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.body(color: bg == null ? pal.ink : onColor(bg)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (clear == null) return chip;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: chip),
        Semantics(
          button: true,
          label: 'Clear',
          excludeSemantics: true,
          child: Pressable(
            scale: .8,
            onTap: clear,
            child: SizedBox(
              width: kMinTap,
              height: kMinTap,
              child: Center(child: Icon(Icons.close, size: 18, color: pal.label)),
            ),
          ),
        ),
      ],
    );
  }
}

/// A small caption over a group of rows ("WHEN", "BILL").
class FormSectionHead extends StatelessWidget {
  final String text;
  const FormSectionHead(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 2),
    child: Text(text, style: Typo.tag(color: Pal.of(context).label)),
  );
}

/// A line as a row's value: its badge, its name and a chevron (tap to change).
class LineValue extends StatelessWidget {
  final Line line;
  const LineValue(this.line, {super.key});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LineBadge(line, size: 26, fontSize: 12),
        const SizedBox(width: 8),
        Text(line.name, style: Typo.body(color: pal.ink).strong),
        const SizedBox(width: 8),
        SvgIcon('chev', size: 14, color: pal.sub),
      ],
    );
  }
}
