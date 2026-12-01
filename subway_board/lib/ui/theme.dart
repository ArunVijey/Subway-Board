// Colors and type, taken from the web app's CSS. Dark is the current web
// look; light uses warm paper surfaces with the cream board and beige "next" row.
import 'dart:math' as math;

import 'package:flutter/material.dart';

const kBlack = Color(0xFF000000);
// ---------- accent ----------
// The Subway yellow is the default accent; Settings → Display → Accent colour
// swaps it everywhere (and on the widget). Black text and marks sit on the
// accent all over, so any pick is lifted until black reads well on it.

const kDefaultAccent = Color(0xFFF7C400);

/// The accent (named for the original yellow; it's whatever is chosen).
Color kYellow = kDefaultAccent;

/// The bright end of the live row's breathing glow.
Color kYellowHi = const Color(0xFFFFDC3D);

/// The accent as text or a thin mark on the cream (light) board (>= 4.6:1).
Color kAccentInk = const Color(0xFF7D6200);

/// A deeper accent for filled marks on the cream board.
Color kAccentDeep = const Color(0xFFE0A800);

/// Lightest black text should need on the accent (contrast about 7:1).
const _minLum = .30;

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

/// Sets the accent everywhere; returns the color actually used.
Color setAccent(Color? c) {
  if (c == null || c.toARGB32() == kDefaultAccent.toARGB32()) {
    kYellow = kDefaultAccent;
    kYellowHi = const Color(0xFFFFDC3D);
    kAccentInk = const Color(0xFF7D6200);
    kAccentDeep = const Color(0xFFE0A800);
    return kYellow;
  }
  final base = readableAccent(c);
  final h = HSLColor.fromColor(base);
  kYellow = base;
  // Same steps the yellow takes: a lighter glow, a dark ink, a deeper fill.
  kYellowHi = h
      .withLightness((h.lightness + .11).clamp(0.0, .93))
      .withSaturation((h.saturation + .05).clamp(0.0, 1.0))
      .toColor();
  // Dark enough to read on the cream board (4.6:1 or better), whatever the hue.
  const cream = 0.8975; // luminance of #F6F3EC
  var ink = h.withLightness(.30);
  while ((cream + .05) / (ink.toColor().computeLuminance() + .05) < 4.6 && ink.lightness > .05) {
    ink = ink.withLightness(ink.lightness - .01);
  }
  kAccentInk = ink.toColor();
  kAccentDeep = h.withLightness((h.lightness - .07).clamp(.25, 1.0)).toColor();
  return base;
}

/// The accent saved in settings ('#rrggbb'), or null for the Subway yellow.
Color? accentFromHex(Object? v) {
  if (v is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return null;
  return Color(int.parse(v.substring(1), radix: 16) | 0xFF000000);
}

/// Rebuilds every widget so the new accent shows at once (sheets stay open).
void rebuildAll() {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
}

String accentHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// WCAG contrast ratio between two opaque colors.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Black or white text that achieves maximum contrast on [bg] (>= 4.58:1).
Color onColor(Color bg) => bg.computeLuminance() > 0.1791 ? Colors.black : Colors.white;

/// Semantic fallback constants (prefer [Pal.of(context)] inside UI).
const kDim = Color(0xFFA1A1AA);
const kTabIdle = Color(0xFF91919B);
const kRed = Color(0xFFF87171);
const kGreen = Color(0xFF157438);

class Pal {
  final bool light;
  // scaffold / chrome / board
  final Color bg, board, row, rowNext, rule, text, sub, progTrack;
  final Color? _nextNum;

  /// The next departure's countdown: the accent on the dark board, ink on light.
  Color get nextNum => _nextNum ?? kYellow;

  /// Accent readable as text/icon against [bg], [board] and [panel].
  Color get accentInk => light ? kAccentInk : kYellow;

  /// Text/icon on top of [kYellow] (guaranteed >= 7:1 by [readableAccent]).
  Color get onAccent => Colors.black;

  // form / settings / sheets / controls
  final Color panel, ink, panelRule, field, track, chipOffText, label, rowLabel, placeholder, btn;
  final Color btnCircle, btnCircleBorder, onBg, onFg, segThumbNeutral, switchOff, tabIdle, tabBarBorder;
  // status & semantic accents
  final Color red, redBtn, green, gainGreen, lossRed, amber, blue, prioBlue;
  final Color infoBg, infoFg, toastBg, toastFg, toastActionBg, scrim, shadow;
  final Color liveSub, liveProgTrack, liveProgFill;

  const Pal._({
    required this.light,
    required this.bg,
    required this.board,
    required this.row,
    required this.rowNext,
    required this.rule,
    required this.text,
    required this.sub,
    Color? nextNum,
    required this.progTrack,
    required this.panel,
    required this.ink,
    required this.panelRule,
    required this.field,
    required this.track,
    required this.chipOffText,
    required this.label,
    required this.rowLabel,
    required this.placeholder,
    required this.btn,
    required this.btnCircle,
    required this.btnCircleBorder,
    required this.onBg,
    required this.onFg,
    required this.segThumbNeutral,
    required this.switchOff,
    required this.tabIdle,
    required this.tabBarBorder,
    required this.red,
    required this.redBtn,
    required this.green,
    required this.gainGreen,
    required this.lossRed,
    required this.amber,
    required this.blue,
    required this.prioBlue,
    required this.infoBg,
    required this.infoFg,
    required this.toastBg,
    required this.toastFg,
    required this.toastActionBg,
    required this.scrim,
    required this.shadow,
    required this.liveSub,
    required this.liveProgTrack,
    required this.liveProgFill,
    // ignore: prefer_initializing_formals
  }) : _nextNum = nextNum;

  static const dark = Pal._(
    light: false,
    bg: Color(0xFF000000),
    board: Color(0xFF0B0B0D),
    row: Color(0xFF0B0B0D),
    rowNext: Color(0xFF18181C),
    rule: Color(0xFF232328),
    text: Colors.white,
    sub: Color(0xFFA1A1AA),
    progTrack: Color(0x1FFFFFFF),
    panel: Color(0xFF141416),
    ink: Colors.white,
    panelRule: Color(0xFF26262B),
    field: Color(0xFF232328),
    track: Color(0xFF1C1C20),
    chipOffText: Color(0xFFE4E4E7),
    label: Color(0xFFA1A1AA),
    rowLabel: Color(0xFFD4D4D8),
    placeholder: Color(0xFF91919B),
    btn: Color(0xFF26262B),
    btnCircle: Color(0xFF141416),
    btnCircleBorder: Color(0xFF3A3A40),
    onBg: Colors.white,
    onFg: Colors.black,
    segThumbNeutral: Color(0xFF52525B),
    switchOff: Color(0xFF3F3F46),
    tabIdle: Color(0xFF91919B),
    tabBarBorder: Color(0xFF1C1C20),
    red: Color(0xFFF87171),
    redBtn: Color(0xFFDC2626),
    green: Color(0xFF22C55E),
    gainGreen: Color(0xFF30D158),
    lossRed: Color(0xFFFF453A),
    amber: Color(0xFFFF9F1A),
    blue: Color(0xFF1D6CF2),
    prioBlue: Color(0xFF60A5FA),
    infoBg: Color(0xFF2A2108),
    infoFg: Color(0xFFFCD34D),
    toastBg: Colors.white,
    toastFg: Colors.black,
    toastActionBg: Color(0xFF111111),
    scrim: Color(0xB3000000),
    shadow: Color(0x66000000),
    liveSub: Color(0xFF1C1917),
    liveProgTrack: Color(0x21000000),
    liveProgFill: Color(0xFF111111),
  );

  static const lightPal = Pal._(
    light: true,
    bg: Color(0xFFFAF8F4),
    board: Color(0xFFF6F3EC),
    row: Color(0xFFF6F3EC),
    rowNext: Color(0xFFEBE3CF),
    rule: Color(0xFFDFD9CC),
    text: Color(0xFF111111),
    sub: Color(0xFF57534E),
    nextNum: Color(0xFF111111),
    progTrack: Color(0x14000000),
    panel: Color(0xFFF6F3EC),
    ink: Color(0xFF111111),
    panelRule: Color(0xFFDFD9CC),
    field: Color(0xFFE9E4D8),
    track: Color(0xFFE9E4D8),
    chipOffText: Color(0xFF292524),
    label: Color(0xFF57534E),
    rowLabel: Color(0xFF292524),
    placeholder: Color(0xFF635D56),
    btn: Color(0xFFE2DDD1),
    btnCircle: Color(0xFFEFEBE0),
    btnCircleBorder: Color(0xFFC9C2B3),
    onBg: Color(0xFF111111),
    onFg: Colors.white,
    segThumbNeutral: Colors.white,
    switchOff: Color(0xFFC5BFB2),
    tabIdle: Color(0xFF57534E),
    tabBarBorder: Color(0xFFDFD9CC),
    red: Color(0xFFB91C1C),
    redBtn: Color(0xFFDC2626),
    green: Color(0xFF157438),
    gainGreen: Color(0xFF157438),
    lossRed: Color(0xFFB91C1C),
    amber: Color(0xFFB45309),
    blue: Color(0xFF1D6CF2),
    prioBlue: Color(0xFF1D4ED8),
    infoBg: Color(0xFFF3E7B8),
    infoFg: Color(0xFF713F12),
    toastBg: Color(0xFF111111),
    toastFg: Colors.white,
    toastActionBg: Color(0xFF27272A),
    scrim: Color(0x73000000),
    shadow: Color(0x24000000),
    liveSub: Color(0xFF1C1917),
    liveProgTrack: Color(0x21000000),
    liveProgFill: Color(0xFF111111),
  );

  static Pal of(BuildContext context) => PalScope.of(context);
}

class PalScope extends InheritedWidget {
  final Pal pal;
  const PalScope({super.key, required this.pal, required super.child});
  static Pal of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PalScope>()?.pal ?? Pal.dark;
  @override
  bool updateShouldNotify(PalScope old) => old.pal != pal;
}

/// Barlow Condensed (display type). [ls] is letter-spacing in em, like the CSS.
/// Prefer a named style from [Typo]; this is for the few one-off sizes left.
///
/// Characters Barlow doesn't have (◆ → ✓ ✕) come from Inter at the same
/// weight, not Android's fallback font. Its ₹ is Inter's too, built into the
/// bundled files at 72% size (tool/fonts/add_rupee.py).
TextStyle cond(double size, FontWeight w, {double ls = 0, Color? color, double? height}) => TextStyle(
  fontFamily: 'BarlowCondensed',
  fontFamilyFallback: const ['Inter'],
  fontSize: size,
  fontWeight: w,
  fontVariations: [FontVariation.weight(w.value.toDouble())],
  letterSpacing: ls * size,
  color: color,
  height: height,
);

/// Inter (body type, variable font).
TextStyle inter(double size, FontWeight w, {double ls = 0, Color? color, double? height}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  fontWeight: w,
  fontVariations: [FontVariation.weight(w.value.toDouble())],
  letterSpacing: ls * size,
  color: color,
  height: height,
);

/// The type scale: every piece of text uses one of these (2.9 type pass;
/// docs/typography-2.9). Barlow Condensed is the board's voice, Inter is for
/// reading. Sizes are dp; letter spacing is in em. Line height is left to the
/// font unless a call site sets a height, as the layouts were built that way.
///
/// Modifiers instead of more styles: [TypeMods.num] (tabular figures; built
/// into [hero], [display] and [time]), [TypeMods.strong] (Inter 600),
/// [TypeMods.heavy] (Barlow 800) and [TypeMods.tight] (no letter spacing).
abstract final class Typo {
  /// Net worth, the live countdowns, amount entry. Barlow 56.
  static TextStyle hero({Color? color, double? height}) =>
      cond(56, FontWeight.w800, ls: -.015, color: color, height: height).num;

  /// Balances and goal / plan amounts on their pages. Barlow 48.
  static TextStyle display({Color? color, double? height}) =>
      cond(48, FontWeight.w800, ls: -.01, color: color, height: height).num;

  /// Page titles (TODAY DEC 1, SETTINGS, the lock screen). Barlow 48.
  static TextStyle title({Color? color, double? height}) =>
      cond(48, FontWeight.w800, ls: -.01, color: color, height: height);

  /// Sheet titles and secondary hero numbers (SPENT). Barlow 28.
  static TextStyle headline({Color? color, double? height}) => cond(28, FontWeight.w800, color: color, height: height);

  /// Departure and task titles, row amounts. Barlow 24.
  static TextStyle rowTitle({Color? color, double? height}) => cond(24, FontWeight.w700, color: color, height: height);

  /// Card and transaction titles, mid-size numbers. Barlow 20.
  static TextStyle heading({Color? color, double? height}) => cond(20, FontWeight.w700, color: color, height: height);

  /// Departure times. Barlow 16.
  static TextStyle time({Color? color, double? height}) =>
      cond(16, FontWeight.w700, ls: .02, color: color, height: height).num;

  /// Section heads, buttons, tabs and chips, usually upper case. Barlow 15.
  static TextStyle label({Color? color, double? height}) =>
      cond(15, FontWeight.w800, ls: .08, color: color, height: height);

  /// Tags, units and small capitals (LIVE, MIN LEFT, EVENT NAME). Barlow 12.
  static TextStyle tag({Color? color, double? height}) =>
      cond(12, FontWeight.w800, ls: .1, color: color, height: height);

  /// What's typed into a title field, and the search field. Inter 20.
  static TextStyle lead({Color? color, double? height}) => inter(20, FontWeight.w600, color: color, height: height);

  /// Fields, settings rows, locations and prose. Inter 15.
  static TextStyle body({Color? color, double? height}) => inter(15, FontWeight.w500, color: color, height: height);

  /// Row details and subtitles. Inter 13.
  static TextStyle meta({Color? color, double? height}) => inter(13, FontWeight.w500, color: color, height: height);

  /// Hints and help text. Inter 12.
  static TextStyle caption({Color? color, double? height}) => inter(12, FontWeight.w500, color: color, height: height);

  /// Material's 15 text roles mapped onto the scale, so whatever Material
  /// draws by itself (the date and time pickers, the copy/paste menu, any
  /// text left without a style) uses the board's type and not Material's.
  /// No colours: give it to `ThemeData(textTheme:)` or `TextTheme.merge`, and
  /// the theme's own colours stay.
  static TextTheme material() => TextTheme(
    displayLarge: hero(),
    displayMedium: display(),
    displaySmall: title(),
    headlineLarge: headline(),
    headlineMedium: headline(),
    headlineSmall: rowTitle(),
    titleLarge: heading(),
    titleMedium: lead(),
    titleSmall: label(),
    bodyLarge: body(),
    bodyMedium: body(),
    bodySmall: meta(),
    labelLarge: label(),
    labelMedium: tag(),
    labelSmall: caption(),
  );
}

/// An upper-case label as TalkBack should say it: "TO DO · 3" → "To do, 3".
/// Read as written, a short all-caps word can be spelled out letter by letter.
String spoken(String caps) {
  final s = caps.replaceAll(RegExp(r'\s+·\s+'), ', ').toLowerCase();
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// The scale's modifiers.
extension TypeMods on TextStyle {
  /// Tabular figures, so changing numbers don't jitter.
  TextStyle get num => copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Inter at 600, for a stronger line in the same size.
  TextStyle get strong => weight(FontWeight.w600);

  /// No letter spacing: single letters in badges, counts and chart numbers,
  /// which a spaced label style would push off centre or spread apart.
  TextStyle get tight => copyWith(letterSpacing: 0);

  /// Barlow at 800, for amounts set in a 700 style.
  TextStyle get heavy => weight(FontWeight.w800);

  /// The same style at [w] (variable Inter needs its axis set to match).
  TextStyle weight(FontWeight w) => copyWith(fontWeight: w, fontVariations: [FontVariation.weight(w.value.toDouble())]);
}

Color hexColor(String hex) => Color(int.parse(hex.substring(1), radix: 16) | 0xFF000000);

const kEase = Cubic(.22, 1, .36, 1);

/// Line height for running text (help lines, notes, empty-state messages).
const kProseHeight = 1.45;

/// The smallest touch target, in logical pixels (Android and Material guidance).
const kMinTap = 48.0;
