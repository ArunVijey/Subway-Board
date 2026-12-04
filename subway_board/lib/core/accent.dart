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

/// Luminance of the cream (light) board, #F6F3EC.
const _creamLum = 0.8975;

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
    // Dark enough to read on the cream board (4.6:1 or better), whatever the hue.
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
double darkWashPeak(Color accent, {Color bg = const Color(0xFF000000), Color text = _kDim}) =>
    _washPeaks.putIfAbsent((accent.toARGB32(), bg.toARGB32(), text.toARGB32()), () {
      const peak = .30;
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
final _washPeaks = <(int, int, int), double>{};
