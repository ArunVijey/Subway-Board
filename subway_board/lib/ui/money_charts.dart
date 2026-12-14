// Charts for the Money tab, drawn by hand so they look like the rest of the
// board: thin rules, yellow ink, condensed labels. Each one draws itself in on
// first show (skipped with reduce-motion).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/ledger.dart';
import '../core/money.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'motion.dart';
import 'theme.dart';

/// Runs [builder] with a 0→1 value that animates in once.
class DrawIn extends StatelessWidget {
  final Widget Function(double t) builder;
  final Object? token;
  const DrawIn({super.key, required this.builder, this.token});
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return builder(1);
    return TweenAnimationBuilder<double>(
      key: ValueKey(token),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Motion.smooth,
      builder: (_, t, _) => builder(t),
    );
  }
}

/// Chart labels, laid out once and reused. Charts repaint every frame while
/// they draw in or are scrubbed, and laying the same labels out again each
/// time was most of a Money tab switch on the phone. Least recently used
/// labels are dropped past [_kLabelCache].
final _labels = <(String, TextStyle), TextPainter>{};
const _kLabelCache = 96;

TextPainter _label(String s, TextStyle style) {
  final key = (s, style);
  final hit = _labels.remove(key);
  if (hit != null) return _labels[key] = hit; // now the most recent
  if (_labels.length >= _kLabelCache) _labels.remove(_labels.keys.first)!.dispose();
  return _labels[key] = TextPainter(
    text: TextSpan(text: s, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
}

// ---------------------------------------------------------------------------
// Spending pace: this month's running total against an even line to the budget.

class PaceChart extends StatelessWidget {
  final List<int> cum, lastCum;
  final int budget;

  /// Index of today (0-based day of cycle), or -1 for a past cycle (draws all days).
  final int today;
  final int? fromMs;
  final int startDay;
  final String Function(int) money;
  const PaceChart({
    super.key,
    required this.cum,
    required this.lastCum,
    required this.budget,
    required this.today,
    required this.money,
    this.fromMs,
    this.startDay = 1,
  });

  /// Ahead of an even pace to the budget by the [shown]-th day: spending
  /// faster than the budget allows.
  static bool aheadOf(List<int> cum, int budget, int shown) =>
      budget > 0 && shown > 0 && cum[shown - 1] > budget * (shown / cum.length);

  /// This month's line: amber when ahead of pace, else the accent.
  static Color inkFor(Pal pal, {required bool ahead}) => ahead ? pal.amber : (pal.light ? pal.accentDeep : pal.accent);

  /// The colour this month's line ends up (the legend's key matches it).
  Color ink(Pal pal) => inkFor(pal, ahead: aheadOf(cum, budget, today < 0 ? cum.length : today + 1));

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return SizedBox(
      height: 168,
      child: DrawIn(
        token: '${cum.length}-$budget-${cum.lastOrNull}-$fromMs-$startDay',
        builder: (t) => CustomPaint(painter: _PacePainter(this, pal, t), size: Size.infinite),
      ),
    );
  }
}

class _PacePainter extends CustomPainter {
  final PaceChart c;
  final Pal pal;
  final double t;
  Color get accent => pal.accent;
  _PacePainter(this.c, this.pal, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final n = c.cum.length;
    if (n == 0) return;
    const top = 18.0, bottom = 22.0;
    final h = size.height - top - bottom, w = size.width;
    final shown = c.today < 0 ? n : c.today + 1;
    final peak = [c.budget, ...c.cum.take(shown), ...c.lastCum].fold(1, math.max).toDouble() * 1.08;
    double x(int i) => n <= 1 ? 0 : w * i / (n - 1);
    double y(num v) => top + h - h * (v / peak);

    final rule = Paint()
      ..color = pal.rule
      ..strokeWidth = 1;
    for (var k = 0; k <= 2; k++) {
      final yy = top + h * k / 2;
      canvas.drawLine(Offset(0, yy), Offset(w, yy), rule);
    }

    final small = Typo.tag(color: pal.sub);
    if (c.budget > 0) _budgetLine(canvas, small, y: y, w: w);
    if (c.lastCum.isNotEmpty) _lastMonth(canvas, size, y: y, w: w);
    _thisMonth(canvas, shown: shown, x: x, y: y, top: top, h: h, w: w);

    // Day labels along the bottom.
    for (final i in [0, (n - 1) ~/ 2, n - 1]) {
      final text = c.startDay > 1 && c.fromMs != null ? monthDay(addDays(c.fromMs!, i)) : '${i + 1}';
      final lab = _label(text, small);
      final lx = (x(i) - lab.width / 2).clamp(0.0, w - lab.width);
      lab.paint(canvas, Offset(lx, size.height - lab.height));
    }
  }

  /// Even pace: straight from nothing on the 1st to the whole budget on the last day.
  void _budgetLine(Canvas canvas, TextStyle small, {required double Function(num) y, required double w}) {
    final p = Paint()
      ..color = pal.sub.withValues(alpha: .55)
      ..strokeWidth = 1.5;
    final a = Offset(0, y(0)), b = Offset(w, y(c.budget));
    const dash = 5.0, gap = 5.0;
    final len = (b - a).distance, dir = (b - a) / len;
    for (var d = 0.0; d < len * t; d += dash + gap) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + dash, len * t), p);
    }
    final lab = _label('BUDGET ${c.money(c.budget)}', small);
    lab.paint(canvas, Offset(w - lab.width, y(c.budget) - lab.height - 3 < 0 ? 0 : y(c.budget) - lab.height - 3));
  }

  /// Last month, for comparison.
  void _lastMonth(Canvas canvas, Size size, {required double Function(num) y, required double w}) {
    final p = Paint()
      ..color = pal.sub.withValues(alpha: .35)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(0, y(0));
    final m = c.lastCum.length;
    for (var i = 0; i < m; i++) {
      path.lineTo(w * i / math.max(1, m - 1), y(c.lastCum[i]));
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w * t, size.height));
    canvas.drawPath(path, p);
    canvas.restore();
  }

  /// This month so far: the line, a fade under it, and today's dot. Amber
  /// when spending is ahead of the even pace.
  void _thisMonth(
    Canvas canvas, {
    required int shown,
    required double Function(int) x,
    required double Function(num) y,
    required double top,
    required double h,
    required double w,
  }) {
    final upto = math.max(1, (shown * t).ceil());
    final line = Path()..moveTo(0, y(0));
    final area = Path()..moveTo(0, top + h);
    area.lineTo(0, y(0));
    for (var i = 0; i < upto; i++) {
      line.lineTo(x(i), y(c.cum[i]));
      area.lineTo(x(i), y(c.cum[i]));
    }
    area
      ..lineTo(x(upto - 1), top + h)
      ..close();
    final ink = PaceChart.inkFor(pal, ahead: PaceChart.aheadOf(c.cum, c.budget, upto));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ink.withValues(alpha: .28), ink.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, top, w, h)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = ink
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    if (c.today >= 0 && t >= 1) {
      final o = Offset(x(c.today), y(c.cum[c.today]));
      canvas.drawCircle(o, 6, Paint()..color = pal.board);
      canvas.drawCircle(o, 4.5, Paint()..color = ink);
    }
  }

  @override
  bool shouldRepaint(_PacePainter o) => o.t != t || o.c != c || o.pal != pal || o.accent != accent;
}

// ---------------------------------------------------------------------------
// Income vs spending: paired bars per month. Tap a month to open it.

class FlowChart extends StatelessWidget {
  final List<FlowMonth> months;
  final int selected;
  final ValueChanged<int>? onTap;
  final String Function(int) money;
  const FlowChart({super.key, required this.months, required this.selected, this.onTap, required this.money});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final peak = months.fold(1, (a, m) => math.max(a, math.max(m.income, m.spent))).toDouble();
    final scale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
    return SizedBox(
      height: 176 + (scale - 1) * 28,
      child: DrawIn(
        token: '${months.length}-${months.lastOrNull?.month0}-$peak',
        builder: (t) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final m in months)
              Expanded(
                child: Semantics(
                  button: onTap != null,
                  label: '${monthLong(m.month0)}: in ${money(m.income)}, out ${money(m.spent)}',
                  excludeSemantics: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap == null ? null : () => onTap!(m.month0),
                    child: Column(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: _Bar(frac: t * m.income / peak, color: pal.green),
                                ),
                                const SizedBox(width: 3),
                                Expanded(
                                  child: _Bar(
                                    frac: t * m.spent / peak,
                                    color: m.month0 == selected ? pal.accent : pal.text.withValues(alpha: .82),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          monthShort(m.month0).toUpperCase(),
                          style: Typo.tag(color: m.month0 == selected ? pal.accentInk : pal.sub),
                        ),
                        Text(
                          m.net == 0 ? '—' : money(m.net),
                          maxLines: 1,
                          style: Typo.tag(color: m.net >= 0 ? pal.green : pal.red).tight,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  final double frac;
  final Color color;
  const _Bar({required this.frac, required this.color});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        height: math.max(frac > 0 ? 2.0 : 0.0, box.maxHeight * frac.clamp(0.0, 1.0)),
        decoration: BoxDecoration(
          color: color,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Share of spending: one stacked bar, biggest categories first.

class ShareBar extends StatelessWidget {
  final List<(Color, int)> parts;
  const ShareBar({super.key, required this.parts});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final total = parts.fold(0, (a, p) => a + p.$2);
    return DrawIn(
      token: total,
      builder: (t) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 16,
          child: Stack(
            children: [
              Positioned.fill(child: ColoredBox(color: pal.progTrack)),
              FractionallySizedBox(
                widthFactor: t,
                child: Row(
                  children: [
                    for (final (color, v) in parts)
                      if (v > 0)
                        Expanded(
                          flex: math.max(1, (v * 1000 / math.max(1, total)).round()),
                          child: Container(margin: const EdgeInsets.only(right: 2), color: color),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Daily moons: each day of the month as a moon, fuller the more was spent.

class MoonGrid extends StatelessWidget {
  final List<int> daily;
  final int month0;
  final int? startMs;
  final int startDay;

  /// First day of the week (ISO weekday), from the Calendar setting.
  final int weekStart;

  /// Index of today, or -1 when the whole cycle is in the past (or `future` = true for all).
  final int today;
  final void Function(int day)? onTap;
  const MoonGrid({
    super.key,
    required this.daily,
    required this.month0,
    required this.today,
    this.onTap,
    this.startMs,
    this.startDay = 1,
    this.weekStart = DateTime.monday,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final peak = daily.fold(0, math.max);
    final origin = startMs ?? month0;
    final lead = (DateTime.fromMillisecondsSinceEpoch(origin).weekday - weekStart + 7) % 7;
    final cells = lead + daily.length;
    final rows = (cells / 7).ceil();
    final head = Typo.tag(color: pal.sub);
    return DrawIn(
      token: '$origin-$peak-$startDay-$weekStart',
      builder: (t) => Column(
        children: [
          Row(
            children: [
              for (final d in weekdayInitials(weekStart))
                Expanded(
                  child: Center(child: Text(d, style: head)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < rows; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  for (var c = 0; c < 7; c++)
                    Expanded(child: _moonCell(context, pal, r * 7 + c - lead, peak, t, origin)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _moonCell(BuildContext context, Pal pal, int i, int peak, double t, int origin) {
    if (i < 0 || i >= daily.length) return const SizedBox(height: 46);
    final future = today >= 0 && i > today;
    final f = future || peak <= 0 ? 0.0 : daily[i] / peak;
    final isToday = i == today;
    final dayMs = addDays(origin, i);
    final dayNum = startDay > 1 ? DateTime.fromMillisecondsSinceEpoch(dayMs).day : i + 1;
    final tap = onTap == null || future ? null : () => onTap!(i);
    return Semantics(
      button: tap != null,
      label: startDay > 1 ? monthDay(dayMs) : 'Day ${i + 1}',
      excludeSemantics: true, // the number under the moon would repeat it
      onTap: tap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: SizedBox(
          height: math.max(kMinTap, 32 + MediaQuery.textScalerOf(context).scale(12) * 1.4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CustomPaint(
                  painter: _MoonPainter(f * t, pal, future: future, today: isToday),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$dayNum',
                style: Typo.tag(color: isToday ? pal.accentInk : (future ? pal.placeholder : pal.sub)).tight,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoonPainter extends CustomPainter {
  final double f;
  final Pal pal;
  final bool future, today;
  Color get accent => pal.accent;
  _MoonPainter(this.f, this.pal, {required this.future, required this.today});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 1.5;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, r, Paint()..color = future ? Colors.transparent : pal.progTrack);
    if (future) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..color = pal.rule
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
    final lit = f.clamp(0.0, 1.0);
    if (lit > 0.001) {
      final ink = pal.accentInk;
      if (lit >= .999) {
        canvas.drawCircle(c, r, Paint()..color = ink);
      } else {
        // Lit on the right, the terminator an ellipse that sweeps across as the moon fills.
        final rx = r * (1 - 2 * lit).abs();
        final path = Path()
          ..moveTo(c.dx, c.dy - r)
          ..arcToPoint(Offset(c.dx, c.dy + r), radius: Radius.circular(r));
        if (rx < .5) {
          path.lineTo(c.dx, c.dy - r);
        } else {
          path.arcToPoint(Offset(c.dx, c.dy - r), radius: Radius.elliptical(rx, r), clockwise: lit > .5);
        }
        path.close();
        canvas.drawPath(path, Paint()..color = ink);
      }
    }
    if (today) {
      canvas.drawCircle(
        c,
        r + 1,
        Paint()
          ..color = pal.light ? pal.text : Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(_MoonPainter o) =>
      o.f != f || o.pal != pal || o.future != future || o.today != today || o.accent != accent;
}

// ---------------------------------------------------------------------------
// Net worth, the way the Budget app draws it: the figure and its change for
// the range, a smooth day-by-day line (red when it fell, green when it rose)
// with a fading fill, a glowing dot on today, the scale on the right, dates
// along the bottom, and 1M / 3M / 6M / 1Y / All. Drag along the line to read
// any day.

const _kRanges = [
  // Rolling windows (30 / 90 / 180 / 365 days), named so they don't read
  // like the hero's calendar-month "THIS MONTH".
  ('1M', 1, 'LAST 30 DAYS'),
  ('3M', 3, 'LAST 90 DAYS'),
  ('6M', 6, 'LAST 6 MONTHS'),
  ('1Y', 12, 'LAST 12 MONTHS'),
  ('ALL', 0, 'ALL TIME'),
];

/// The range picked last, kept while the app is open.
int _nwRange = 0;

class NetWorthCard extends StatefulWidget {
  final Money m;
  final String Function(int v, {bool sign, bool compact}) money;
  final bool showTotal;
  const NetWorthCard({super.key, required this.m, required this.money, this.showTotal = true});
  @override
  State<NetWorthCard> createState() => _NetWorthCardState();
}

class _NetWorthCardState extends State<NetWorthCard> {
  int? _scrub;

  List<(int, int)> _series(int now) {
    final m = widget.m;
    final months = _kRanges[_nwRange].$2;
    final start = historyStart(m) ?? sod(now);
    // Like the Budget app: the last 30 / 90 / 180 / 365 days, today included.
    final days = const {1: 30, 3: 90, 6: 180, 12: 365}[months];
    var from = days == null ? start : addDays(sod(now), -(days - 1));
    // Nothing before the history starts (the line would just be flat).
    if (from < start && months != 0) from = math.max(from, addDays(start, -1));
    final s = netWorthDaily(m, from, now);
    return s.length >= 2 ? s : [(addDays(sod(now), -1), s.isEmpty ? 0 : s.first.$2), ...s];
  }

  int _indexAt(double dx, double width, int n) => (dx / (width - _NetPainter.axisW) * (n - 1)).round().clamp(0, n - 1);

  /// A day as TalkBack reads it: "Tue, Nov 24, ₹12,400".
  String _read(List<(int, int)> s, int i) {
    final (day, v) = s[i.clamp(0, s.length - 1)];
    return '${_dayLabel(day)}, ${widget.money(v)}';
  }

  /// TalkBack's step: from the last day back, or on from the one shown.
  void _step(int by, int n) => setState(() => _scrub = ((_scrub ?? n - 1) + by).clamp(0, n - 1));

  void _scrubAt(double dx, double width, int n) {
    final i = _indexAt(dx, width, n);
    if (i != _scrub) {
      tick();
      setState(() => _scrub = i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final now = nowMs();
    final s = _series(now);
    final first = s.first.$2, last = s.last.$2;
    final up = last >= first;
    final ink = up ? pal.gainGreen : pal.lossRed;
    final i = _scrub?.clamp(0, s.length - 1);
    final shown = i == null ? last : s[i].$2;
    final change = shown - first;
    final pct = first == 0 ? null : (change * 100 / first.abs());
    int whole(int v) => (v / 100).round() * 100;
    final label = (i == null ? _kRanges[_nwRange].$3 : _dayLabel(s[i].$1)).toUpperCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showTotal || i != null) ...[
          Text(widget.money(whole(shown)), style: Typo.display(height: 1, color: pal.text)),
          const SizedBox(height: 6),
        ],
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text:
                    '${widget.money(whole(change), sign: true)}${pct == null ? '' : ' (${change >= 0 ? '+' : '−'}${pct.abs() >= 100 ? pct.abs().ceil() : pct.abs().toStringAsFixed(1)}%)'}',
                style: TextStyle(color: change >= 0 ? pal.gainGreen : pal.lossRed),
              ),
              TextSpan(
                text: '  $label',
                style: TextStyle(color: pal.sub),
              ),
            ],
          ),
          style: Typo.label().num,
        ),
        const SizedBox(height: 14),
        _chart(pal, s, ink, scrub: i, last: last),
        const SizedBox(height: 16),
        Segmented<int>(
          options: [for (var k = 0; k < _kRanges.length; k++) (k, _kRanges[k].$1)],
          value: _nwRange,
          onChanged: (k) => setState(() {
            _nwRange = k;
            _scrub = null;
          }),
          expand: true,
        ),
      ],
    );
  }

  /// The chart: tap a day to read it (tap it again to let go), or drag (or
  /// long-press) along it. TalkBack steps day by day (swipe up / down).
  Widget _chart(Pal pal, List<(int, int)> s, Color ink, {required int? scrub, required int last}) => LayoutBuilder(
    builder: (context, box) => Semantics(
      label: 'Net worth chart, ${_kRanges[_nwRange].$3.toLowerCase()}. Tap or drag to read a day.',
      value: _read(s, scrub ?? s.length - 1),
      increasedValue: _read(s, (scrub ?? s.length - 1) + 1),
      decreasedValue: _read(s, (scrub ?? s.length - 1) - 1),
      onIncrease: () => _step(1, s.length),
      onDecrease: () => _step(-1, s.length),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final i = _indexAt(d.localPosition.dx, box.maxWidth, s.length);
          if (i == scrub) {
            setState(() => _scrub = null);
          } else {
            _scrubAt(d.localPosition.dx, box.maxWidth, s.length);
          }
        },
        onHorizontalDragStart: (d) => _scrubAt(d.localPosition.dx, box.maxWidth, s.length),
        onHorizontalDragUpdate: (d) => _scrubAt(d.localPosition.dx, box.maxWidth, s.length),
        onHorizontalDragEnd: (_) => setState(() => _scrub = null),
        onHorizontalDragCancel: () => setState(() => _scrub = null),
        onLongPressStart: (d) => _scrubAt(d.localPosition.dx, box.maxWidth, s.length),
        onLongPressMoveUpdate: (d) => _scrubAt(d.localPosition.dx, box.maxWidth, s.length),
        onLongPressEnd: (_) => setState(() => _scrub = null),
        child: SizedBox(
          height: 190,
          child: DrawIn(
            token: '$_nwRange-${s.length}-$last',
            builder: (t) => CustomPaint(
              painter: _NetPainter(
                s,
                pal,
                t,
                ink,
                scrub,
                (v) => widget.money(v, compact: true),
                months: _kRanges[_nwRange].$2,
              ),
              size: Size.infinite,
            ),
          ),
        ),
      ),
    ),
  );
}

String _dayLabel(int ms) => dayHeading(ms, year: DateTime.fromMillisecondsSinceEpoch(ms).year != DateTime.now().year);

class _NetPainter extends CustomPainter {
  static const axisW = 64.0;
  final List<(int, int)> s;
  final Pal pal;
  final double t;
  final Color ink;
  final int? scrub;
  final String Function(int) money;
  final int months;
  _NetPainter(this.s, this.pal, this.t, this.ink, this.scrub, this.money, {required this.months});

  @override
  void paint(Canvas canvas, Size size) {
    const top = 8.0, bottom = 26.0;
    final w = size.width - axisW, h = size.height - top - bottom;
    final (yMin, yMax, ticks) = _scale();
    double x(int i) => s.length == 1 ? 0 : w * i / (s.length - 1);
    double y(num v) => top + h * (1 - (v - yMin) / (yMax - yMin));

    // Scale: round values (steps of 1, 2 or 5 × 10ⁿ) inside the plotted
    // range, labels on the right; each label is exactly its line's value.
    final rule = Paint()
      ..color = pal.rule
      ..strokeWidth = 1;
    final small = Typo.caption(color: pal.sub).strong;
    for (final v in ticks) {
      final yy = y(v);
      canvas.drawLine(Offset(0, yy), Offset(w, yy), rule);
      // Not upper-cased: compact amounts read ₹28.2k / ₹1.5L everywhere.
      final lab = _label(money(v.round()), small);
      lab.paint(canvas, Offset(w + 8, (yy - lab.height / 2).clamp(0.0, size.height - bottom - lab.height)));
    }

    final pts = [for (var i = 0; i < s.length; i++) Offset(x(i), y(s[i].$2))];
    _curve(canvas, size, pts, top: top, h: h, w: w);
    if (t >= 1) _dot(canvas, pts, top: top, h: h);

    // Four dates along the bottom.
    final n = s.length;
    for (var k = 0; k < 4; k++) {
      final i = ((n - 1) * k / 3).round();
      final d = DateTime.fromMillisecondsSinceEpoch(s[i].$1);
      final text = months == 0 || months >= 12
          ? "${monthShort(s[i].$1)} '${(d.year % 100).toString().padLeft(2, '0')}"
          : monthDay(s[i].$1);
      final lab = _label(text, small);
      lab.paint(canvas, Offset((x(i) - lab.width / 2).clamp(0.0, w - lab.width), size.height - lab.height));
    }
  }

  /// The plotted range (a little past the values) and its round tick values.
  (double, double, List<double>) _scale() {
    final values = s.map((p) => p.$2);
    var lo = values.reduce(math.min), hi = values.reduce(math.max);
    if (hi == lo) {
      hi += 100;
      lo -= 100;
    }
    final pad = (hi - lo) * .06;
    var yMax = hi + pad, yMin = lo - pad;
    // Labels are compact (₹1.3L, ₹28.2k): a step finer than their last
    // digit would print two lines with the same label.
    final mag = math.max(hi.abs(), lo.abs());
    final minStep = mag >= 1e7 ? 1e6 : (mag >= 1e6 ? 1e4 : 100.0);
    final step = math.max(_niceStep((yMax - yMin) / 3), minStep);
    var ticks = [for (var v = (yMin / step).ceil() * step; v <= yMax; v += step) v];
    if (ticks.length < 2) {
      // A flat stretch: widen to the round values around it.
      yMin = math.min(yMin, (lo / step).floor() * step);
      yMax = math.max(yMax, (hi / step).ceil() * step);
      if (yMax - yMin < step) yMax = yMin + step;
      ticks = [for (var v = (yMin / step).ceil() * step; v <= yMax + 1e-6; v += step) v];
    }
    return (yMin.toDouble(), yMax.toDouble(), [for (final v in ticks) v.toDouble()]);
  }

  /// Smooth line through the days (monotone, so it never overshoots a real
  /// value), a fade under it, drawn in from the left as [t] goes to 1.
  void _curve(Canvas canvas, Size size, List<Offset> pts, {required double top, required double h, required double w}) {
    final line = _monotone(pts);
    final area = Path.from(line)
      ..lineTo(pts.last.dx, top + h)
      ..lineTo(pts.first.dx, top + h)
      ..close();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-4, 0, (w + 8) * t, size.height));
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ink.withValues(alpha: pal.light ? .22 : .32),
            ink.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTWH(0, top, w, h)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = ink
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  /// The day being read (with a dashed guide), or today: a dot with a soft halo.
  void _dot(Canvas canvas, List<Offset> pts, {required double top, required double h}) {
    final p = pts[scrub ?? s.length - 1];
    if (scrub != null) {
      final guide = Paint()
        ..color = pal.sub.withValues(alpha: .6)
        ..strokeWidth = 1.2;
      for (var yy = top; yy < top + h; yy += 8) {
        canvas.drawLine(Offset(p.dx, yy), Offset(p.dx, math.min(yy + 4, top + h)), guide);
      }
    }
    canvas.drawCircle(p, 11, Paint()..color = ink.withValues(alpha: .28));
    canvas.drawCircle(p, 6.5, Paint()..color = ink);
    canvas.drawCircle(
      p,
      6.5,
      Paint()
        ..color = pal.board
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_NetPainter o) => o.t != t || o.s != s || o.pal != pal || o.scrub != scrub || o.ink != ink;
}

/// A smooth path through [p] that keeps each segment monotone (Fritsch–Carlson).
Path _monotone(List<Offset> p) {
  final path = Path()..moveTo(p.first.dx, p.first.dy);
  final n = p.length;
  if (n < 3) {
    for (final q in p.skip(1)) {
      path.lineTo(q.dx, q.dy);
    }
    return path;
  }
  final dx = [for (var i = 0; i < n - 1; i++) p[i + 1].dx - p[i].dx];
  final m = [for (var i = 0; i < n - 1; i++) dx[i] == 0 ? 0.0 : (p[i + 1].dy - p[i].dy) / dx[i]];
  final tan = List<double>.filled(n, 0);
  tan[0] = m[0];
  tan[n - 1] = m[n - 2];
  for (var i = 1; i < n - 1; i++) {
    tan[i] = m[i - 1] * m[i] <= 0 ? 0 : (m[i - 1] + m[i]) / 2;
  }
  for (var i = 0; i < n - 1; i++) {
    if (m[i] == 0) {
      tan[i] = 0;
      tan[i + 1] = 0;
      continue;
    }
    final a = tan[i] / m[i], b = tan[i + 1] / m[i];
    final r = a * a + b * b;
    if (r > 9) {
      final k = 3 / math.sqrt(r);
      tan[i] = k * a * m[i];
      tan[i + 1] = k * b * m[i];
    }
  }
  for (var i = 0; i < n - 1; i++) {
    final h = dx[i] / 3;
    path.cubicTo(
      p[i].dx + h,
      p[i].dy + tan[i] * h,
      p[i + 1].dx - h,
      p[i + 1].dy - tan[i + 1] * h,
      p[i + 1].dx,
      p[i + 1].dy,
    );
  }
  return path;
}

/// Thin progress bar in the board's style.
class MoneyBar extends StatelessWidget {
  final double frac;
  final Color color;
  final double height;

  /// Optional marker (0–1), e.g. where today falls in the period.
  final double? mark;
  const MoneyBar({super.key, required this.frac, required this.color, this.height = 6, this.mark});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: pal.progTrack)),
            TweenAnimationBuilder<double>(
              tween: Tween(end: frac.clamp(0.0, 1.0)),
              duration: reduce ? Duration.zero : Motion.smoothDur,
              curve: Motion.smooth,
              builder: (_, v, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: v,
                heightFactor: 1,
                child: ColoredBox(color: color),
              ),
            ),
            if (mark != null)
              Align(
                alignment: Alignment(-1 + 2 * mark!.clamp(0.0, 1.0), 0),
                child: Container(width: 2, color: pal.text.withValues(alpha: .7)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The round step (1, 2 or 5 × 10ⁿ) nearest above [raw].
double _niceStep(double raw) {
  if (raw <= 0) return 1;
  final e = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / e;
  return (f <= 1
          ? 1
          : f <= 2
          ? 2
          : f <= 5
          ? 5
          : 10) *
      e;
}
