// The end of the day on the board: once today's last departure has gone,
// "ALL DEPARTED" flips in letter by letter like a split-flap board, then
// "SEE YOU TOMORROW". It flips once a day; after that, and with reduced
// motion, it is simply there.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/util.dart';
import 'haptics.dart';
import 'theme.dart';

const kAllDeparted = 'ALL DEPARTED';

/// The letters a flap shows on its way to the right one.
const _kFlapGlyphs = 'ABCDEFGHIJKLMNOPRSTUVWXYZ0123456789';

/// When each letter starts turning, after the one before it.
const _kStagger = Duration(milliseconds: 55);

/// How long each letter turns before it lands.
const _kTurn = Duration(milliseconds: 420);

/// The day the flip last played, so it plays once a day.
String? _flippedOn;

@visibleForTesting
void forgetAllDepartedFlip() => _flippedOn = null;

class AllDeparted extends StatefulWidget {
  /// How many departures there were today.
  final int count;
  const AllDeparted({super.key, required this.count});

  @override
  State<AllDeparted> createState() => _AllDepartedState();
}

class _AllDepartedState extends State<AllDeparted> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _kStagger * (kAllDeparted.length - 1) + _kTurn,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final today = todayStr();
    if (MediaQuery.disableAnimationsOf(context) || _flippedOn == today) {
      _c.value = 1;
    } else {
      _flippedOn = today;
      _c.forward().then((_) {
        if (mounted) tick();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final n = widget.count;
    final sub = 'SEE YOU TOMORROW · $n ${n == 1 ? 'DEPARTURE' : 'DEPARTURES'} TODAY';
    return Semantics(
      container: true,
      label: 'All departed. See you tomorrow. $n ${n == 1 ? 'departure' : 'departures'} today.',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
        child: Column(
          children: [
            AnimatedBuilder(
              animation: _c,
              builder: (context, _) => FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < kAllDeparted.length; i++)
                      kAllDeparted[i] == ' ' ? const SizedBox(width: 12) : _flap(pal, i),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            FadeTransition(
              opacity: CurvedAnimation(
                parent: _c,
                curve: const Interval(.7, 1, curve: Curves.easeOut),
              ),
              child: Text(
                sub,
                textAlign: TextAlign.center,
                style: Typo.label(color: pal.sub),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Letter [i]: turning through other letters, then landed. Each change
  /// folds the top half down, as a flap does.
  Widget _flap(Pal pal, int i) {
    final total = _c.duration!.inMicroseconds;
    final start = _kStagger.inMicroseconds * i / total;
    final end = start + _kTurn.inMicroseconds / total;
    final t = ((_c.value - start) / (end - start)).clamp(0.0, 1.0);
    final landed = t >= 1;
    // Six letters on the way, then the right one.
    const steps = 6;
    final step = (t * steps).floor();
    final glyph = landed
        ? kAllDeparted[i]
        : t == 0
        ? ' '
        : _kFlapGlyphs[(i * 7 + step * 11) % _kFlapGlyphs.length];
    final fold = landed ? 0.0 : (t * steps) % 1; // 0 → 1 within each letter
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Container(
        width: 26,
        height: 40,
        decoration: BoxDecoration(
          color: pal.rowNext,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: pal.panelRule),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(1, landed ? 1 : math.max(.15, math.cos(fold * math.pi / 2)), 1),
              child: Text(glyph, style: Typo.headline(color: landed ? pal.accentInk : pal.text, height: 1)),
            ),
            // The split across the middle of the flap.
            Container(height: 1.2, color: pal.board.withValues(alpha: .85)),
          ],
        ),
      ),
    );
  }
}
