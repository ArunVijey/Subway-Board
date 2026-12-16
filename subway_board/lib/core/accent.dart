// The accent colour, worked out from the saved pick. Plain values with no
// widgets: the UI reads it through Pal, the home-screen widget's snapshot
// straight from the settings.
//
// The Subway yellow is the default; Settings → Display → Accent colour swaps
// it everywhere (and on the widget). Black text and marks sit on the accent
// all over, so any pick is lifted until black reads well on it.
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

const kDefaultAccent = Color(0xFFF7C400);

/// Lightest black text should need on the accent (contrast about 7:1).
const _minLum = .30;

/// Luminance of the darkest light surface text sits on (the next row,
/// #EBE3CF; fields are #E9E4D8), so the ink reads on all of them.
const _creamLum = 0.771;

/// [c] lifted (lighter, same hue) until black text reads well on it.
Color readableAccent(Color c) {
  var h = HSLColor.fromColor(c.withValues(alpha: 1));
  var out = h.toColor();
  for (var i = 0; i < 60 && out.computeLuminance() < _minLum; i++) {
    h = h.withLightness((h.lightness + .01).clamp(0.0, 1.0));
    out = h.toColor();
  }
  return out;
}

/// The accent saved in settings ('#rrggbb'), or null for the Subway yellow.
Color? accentFromHex(Object? v) {
  if (v is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return null;
  return Color(int.parse(v.substring(1), radix: 16) | 0xFF000000);
}

/// [c] as '#rrggbb', the form it is saved and sent to the widget in.
String accentHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// The accent and the three shades made from it.
@immutable
class Accent {
  const Accent._(this.base, this.hi, this.ink, this.deep);

  /// The accent itself: fills, marks and the live row (black reads on it).
  final Color base;

  /// The bright end of the live row's breathing glow.
  final Color hi;

  /// The accent as text or a thin mark on the cream (light) board (>= 4.6:1).
  final Color ink;

  /// A deeper accent for filled marks on the cream board.
  final Color deep;

  /// The Subway yellow.
  static const subway = Accent._(kDefaultAccent, Color(0xFFFFDC3D), Color(0xFF7D6200), Color(0xFFE0A800));

  /// The accent for a pick (null = the Subway yellow). The pick is lifted
  /// first if black text wouldn't read on it; [base] is what is actually used.
  factory Accent.of(Color? pick) {
    if (pick == null || pick.toARGB32() == kDefaultAccent.toARGB32()) return subway;
    final base = readableAccent(pick);
    final h = HSLColor.fromColor(base);
    // Same steps the yellow takes: a lighter glow, a dark ink, a deeper fill.
    final hi = h
        .withLightness((h.lightness + .11).clamp(0.0, .93))
        .withSaturation((h.saturation + .05).clamp(0.0, 1.0))
        .toColor();
    // Dark enough to read on every light surface (4.6:1 or better), whatever the hue.
    var ink = h.withLightness(.30);
    while ((_creamLum + .05) / (ink.toColor().computeLuminance() + .05) < 4.6 && ink.lightness > .05) {
      ink = ink.withLightness(ink.lightness - .01);
    }
    final deep = h.withLightness((h.lightness - .07).clamp(.25, 1.0)).toColor();
    return Accent._(base, hi, ink.toColor(), deep);
  }

  /// The accent for a saved value (see [accentFromHex]).
  factory Accent.saved(Object? hex) => Accent.of(accentFromHex(hex));

  @override
  bool operator ==(Object other) =>
      other is Accent && other.base == base && other.hi == hi && other.ink == ink && other.deep == deep;

  @override
  int get hashCode => Object.hash(base, hi, ink, deep);
}

/// Dark mode's grey header text (Pal.sub).
const _kDim = Color(0xFFA1A1AA);

/// WCAG contrast ratio between two opaque colors.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Dark mode's header wash: how much of the accent mixes into black at the
/// top of the screen. 30 %, or less for an accent that would leave the grey
/// header text (Pal.sub) under 4.5 : 1 on it (yellow and lime).
/// [peak] is the most it may take (Pal scales it with Accent strength →
/// Backgrounds); the same 4.5 : 1 cap holds whatever it is.
double darkWashPeak(Color accent, {Color bg = const Color(0xFF000000), Color text = _kDim, double peak = .30}) =>
    _washPeaks.putIfAbsent((accent.toARGB32(), bg.toARGB32(), text.toARGB32(), peak), () {
      if (peak <= 0) return 0.0;
      if (contrastRatio(text, Color.lerp(bg, accent, peak)!) >= 4.5) return peak;
      var lo = 0.0, hi = peak;
      for (var i = 0; i < 20; i++) {
        final m = (lo + hi) / 2;
        if (contrastRatio(text, Color.lerp(bg, accent, m)!) >= 4.5) {
          lo = m;
        } else {
          hi = m;
        }
      }
      return lo;
    });
final _washPeaks = <(int, int, int, double), double>{};

/// How much accent the header wash starts with at the top, for Accent
/// strength → Backgrounds [k] (1 = as designed): light .46 into the paper,
/// dark up to 30 % into black (capped so [text] keeps 4.5 : 1 on [bg]). A
/// stronger setting is held at the same 4.5 : 1 but never below the usual
/// amount. Pal.headWashPeak and the home-screen widget both use this.
double headWashPeakFor({
  required bool light,
  required Color accent,
  required Color bg,
  required Color text,
  double k = 1,
}) {
  if (!light) {
    final usual = darkWashPeak(accent, bg: bg, text: text);
    return k <= 1
        ? darkWashPeak(accent, bg: bg, text: text, peak: .30 * k)
        : math.max(usual, darkWashPeak(accent, bg: bg, text: text, peak: .30 * k));
  }
  const base = .46;
  if (k <= 1) return base * k;
  return math.max(base, darkWashPeak(accent, bg: bg, text: text, peak: base * k));
}

/// How much of the accent the app's neutrals take, per group (Settings →
/// Look & feel → Accent strength). Each is a multiplier on the built-in tint:
/// 1 is the look as designed, 0 leaves that group neutral, 2 doubles it.
/// Saved in settings `extra` under [key] only when moved off the default.
@immutable
class AccentStrength {
  const AccentStrength({this.backgrounds = 1, this.surfaces = 1, this.highlights = 1});

  /// The screen behind everything, the board and its rows, the bottom bar and
  /// the header wash.
  final double backgrounds;

  /// Cards, sheets, fields, tracks and the rules between them.
  final double surfaces;

  /// Buttons, switches, the selected tab and pills, and the coloured labels.
  final double highlights;

  static const key = 'accentStrength';
  static const normal = AccentStrength();
  static const min = 0.0, max = 2.0;

  bool get isNormal => backgrounds == 1 && surfaces == 1 && highlights == 1;

  static double _read(Object? v) => v is num && v.isFinite ? v.toDouble().clamp(min, max) : 1.0;

  /// The saved value (bad or missing parts fall back to 1).
  factory AccentStrength.saved(Object? v) {
    if (v is! Map) return normal;
    final s = AccentStrength(
      backgrounds: _read(v['bg']),
      surfaces: _read(v['surfaces']),
      highlights: _read(v['highlights']),
    );
    return s.isNormal ? normal : s;
  }

  Map<String, Object?> toJson() => {'bg': backgrounds, 'surfaces': surfaces, 'highlights': highlights};

  AccentStrength copyWith({double? backgrounds, double? surfaces, double? highlights}) => AccentStrength(
    backgrounds: (backgrounds ?? this.backgrounds).clamp(min, max),
    surfaces: (surfaces ?? this.surfaces).clamp(min, max),
    highlights: (highlights ?? this.highlights).clamp(min, max),
  );

  @override
  bool operator ==(Object other) =>
      other is AccentStrength &&
      other.backgrounds == backgrounds &&
      other.surfaces == surfaces &&
      other.highlights == highlights;

  @override
  int get hashCode => Object.hash(backgrounds, surfaces, highlights);
}
