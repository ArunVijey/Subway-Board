// A one-tap suggestion chip: "Log as spend · Food", "Make it a bill · Monthly",
// "Still going? · +30 min", "Tomorrow". It shows only when it clearly fits,
// one tap does the whole thing, and nothing changes until it's tapped.
import 'package:material_ui/material_ui.dart';

import '../services/health_store.dart';
import 'motion.dart';
import 'theme.dart';

class SuggestChip extends StatefulWidget {
  /// What it says, in the "Verb · detail" form.
  final String text;

  /// What tapping it does, for TalkBack.
  final String semantics;
  final IconData icon;
  final VoidCallback onTap;

  /// Shorter (36 dp drawn) for list rows; the tap area stays 48 dp.
  final bool dense;

  /// Its name in Stability → Usage (shown and tapped are counted when that's
  /// on), and what it's for ([countFor]: a task or event id, a sheet), so
  /// each is counted as shown once a day however often it's rebuilt.
  final String? count;
  final String countFor;
  const SuggestChip({
    super.key,
    required this.text,
    required this.semantics,
    required this.onTap,
    this.icon = Icons.swap_horiz_rounded,
    this.dense = false,
    this.count,
    this.countFor = '',
  });

  @override
  State<SuggestChip> createState() => _SuggestChipState();
}

class _SuggestChipState extends State<SuggestChip> {
  @override
  void initState() {
    super.initState();
    if (widget.count case final id?) health.chipShown(id, widget.countFor);
  }

  void _tap() {
    if (widget.count case final id?) health.chipTapped(id);
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final SuggestChip(:text, :semantics, :icon, :dense) = widget;
    final pal = Pal.of(context);
    // Never wider than the screen, so it can sit in a sideways list too.
    final maxW = MediaQuery.sizeOf(context).width - 32;
    final chip = Container(
      constraints: BoxConstraints(minHeight: dense ? 0 : kMinTap, maxWidth: maxW),
      padding: dense ? const EdgeInsets.fromLTRB(10, 7, 12, 7) : const EdgeInsets.fromLTRB(12, 8, 14, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: pal.accentInk, width: 1.4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: pal.accentInk),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Typo.meta(color: pal.ink).strong,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: _tap,
        child: dense
            ? ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kMinTap),
                child: Center(widthFactor: 1, heightFactor: 1, child: chip),
              )
            : chip,
      ),
    );
  }
}
