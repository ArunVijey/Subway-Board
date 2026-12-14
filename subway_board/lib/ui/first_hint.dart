// First-use hints: one quiet line where a hidden gesture applies, until the
// gesture is used or the hint is closed. Settings → Tips lists them all.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import 'haptics.dart';
import 'theme.dart';

/// The hints, by id: shared wherever the same gesture applies (a task swiped
/// on Today is done with on the Tasks tab too).
enum Hint {
  swipeTask('swipeTask', Icons.swipe_rounded, 'Swipe a task right to finish it, or left to move it to tomorrow.'),
  swipeDay('swipeDay', Icons.swipe_rounded, 'Swipe sideways for the next or previous day.'),
  swipeMonth('swipeMonth', Icons.swipe_rounded, 'Swipe sideways for the next or previous month.');

  final String id;
  final IconData icon;
  final String text;
  const Hint(this.id, this.icon, this.text);
}

class FirstHint extends StatelessWidget {
  final Hint hint;
  const FirstHint(this.hint, {super.key});

  @override
  Widget build(BuildContext context) {
    final seen = context.select<AppState, bool>((a) => a.hintSeen(hint.id));
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: seen
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: ValueKey('hint-${hint.id}'),
              padding: const EdgeInsets.fromLTRB(20, 6, 4, 6),
              child: Row(
                children: [
                  ExcludeSemantics(child: Icon(hint.icon, size: 18, color: pal.sub)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(hint.text, style: Typo.meta(color: pal.sub)),
                  ),
                  IconButton(
                    tooltip: 'Close tip',
                    onPressed: tapped(() => context.read<AppState>().seeHint(hint.id)),
                    icon: Icon(Icons.close_rounded, size: 18, color: pal.sub),
                  ),
                ],
              ),
            ),
    );
  }
}
