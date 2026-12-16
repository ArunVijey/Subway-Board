// The month-end forecast under the spending pace chart: "At this pace you'll
// finish ₹2,300 over". Tap for the working (see [SpendForecast]).
import 'package:material_ui/material_ui.dart';

import '../core/forecast.dart';
import 'motion.dart';
import 'theme.dart';

class ForecastLine extends StatefulWidget {
  final SpendForecast forecast;
  final String currency;
  const ForecastLine(this.forecast, this.currency, {super.key});
  @override
  State<ForecastLine> createState() => _ForecastLineState();
}

class _ForecastLineState extends State<ForecastLine> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final f = widget.forecast;
    final over = f.diff > 0 && !f.even;
    final head = forecastHeadline(f, widget.currency);
    final working = forecastWorking(f, widget.currency);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final below = Padding(
      padding: EdgeInsets.only(top: _open ? 6 : 2, left: 28),
      child: _open
          ? Text(
              working,
              style: Typo.meta(height: kProseHeight, color: pal.sub),
            )
          : Text('Day-to-day pace plus bills still due · tap for the working', style: Typo.caption(color: pal.sub)),
    );
    return Semantics(
      button: true,
      expanded: _open,
      label: _open ? '$head. ${working.replaceAll('\n', ' ')}' : head,
      hint: _open ? 'Hide the working' : 'Show how it’s worked out',
      excludeSemantics: true,
      child: Pressable(
        scale: .985,
        onTap: () => setState(() => _open = !_open),
        child: ConstrainedBox(
          key: const ValueKey('forecast'),
          constraints: const BoxConstraints(minHeight: kMinTap, minWidth: double.infinity),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        over ? Icons.trending_up_rounded : Icons.trending_flat_rounded,
                        size: 20,
                        color: over ? pal.amber : pal.sub,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(head, style: Typo.body(color: over ? pal.amber : pal.text).strong),
                    ),
                    const SizedBox(width: 8),
                    Icon(_open ? Icons.expand_less_rounded : Icons.info_outline_rounded, size: 20, color: pal.sub),
                  ],
                ),
                // Reduce motion: the working just appears (no size animation).
                if (reduce)
                  below
                else
                  AnimatedSize(
                    duration: Motion.swap,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topLeft,
                    child: below,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
