// Colors and type, taken from the web app's CSS. Dark is the current web
// look; light uses warm paper surfaces with the cream board and beige "next" row.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/accent.dart';

export '../core/accent.dart';

const kBlack = Color(0xFF000000);
// The accent lives on [Pal] (see core/accent.dart for how it is worked out).

/// Black or white text that achieves maximum contrast on [bg] (>= 4.58:1).
Color onColor(Color bg) => bg.computeLuminance() > 0.1791 ? Colors.black : Colors.white;

/// Semantic fallback constants (prefer [Pal.of(context)] inside UI).
const kDim = Color(0xFFA1A1AA);
const kTabIdle = Color(0xFF91919B);
const kRed = Color(0xFFF87171);
const kGreen = Color(0xFF157438);

/// How much of the accent goes into each neutral, as (dark, light). The
/// surfaces, rules and controls all take a little of the accent, so a picked
/// colour shows on every page and not only on the live row. Text greys are
/// pulled towards the accent (dark) or its ink (light), which keeps them AA on
/// the tinted surfaces (test/theme_contrast_test.dart checks every swatch).
///
/// Accent strength (Settings → Look & feel) scales these in three groups:
/// Backgrounds (bg, board, rowNext, the bottom bar, the header wash), Cards &
/// surfaces (panel, panelRule, rule, field, track, tabBarBorder) and Buttons &
/// highlights (btn*, switchOff, segThumb, accentSoft and the text greys).
abstract final class _Tint {
  static const bg = (.03, .05);
  static const board = (.05, .07);
  static const rowNext = (.13, .20);
  static const rule = (.16, .24);
  static const panel = (.07, .08);
  static const panelRule = (.22, .28);
  static const field = (.09, .15);
  static const track = (.10, .15);
  static const btn = (.15, .20);
  static const btnCircle = (.09, .12);
  static const btnCircleBorder = (.38, .42);
  static const switchOff = (.24, .32);
  static const segThumb = (.22, 0.0);
  static const tabBarBorder = (.40, .45);
  static const label = (.40, .45);
  static const placeholder = (.30, .25);
  static const tabIdle = (.25, .35);
}

class Pal {
  final bool light;
  // scaffold / chrome / board (the neutrals as drawn, before the accent tint)
  final Color _bg, _board, _row, _rowNext, _rule;
  final Color text, sub, progTrack;
  final Color? _nextNum;
  final Accent _accent;

  /// Dark mode's header wash is on (Settings → General → "Colour in dark
  /// mode"); off: plain black, as before 2.10.1. Light mode always has its wash.
  final bool darkWash;

  /// How strongly each group of neutrals takes the accent (1 = as designed).
  final AccentStrength strength;

  /// The accent (the Subway yellow unless another is picked): fills, marks
  /// and the live row. Black reads on it.
  Color get accent => _accent.base;

  /// The bright end of the live row's breathing glow.
  Color get accentHi => _accent.hi;

  /// A deeper accent for filled marks on the cream (light) board.
  Color get accentDeep => _accent.deep;

  /// The next departure's countdown: the accent on the dark board, ink on light.
  Color get nextNum => _nextNum ?? accent;

  /// Accent readable as text/icon against [bg], [board] and [panel].
  Color get accentInk => light ? _accent.ink : accent;

  /// Text/icon on top of [accent] (guaranteed >= 7:1 by [readableAccent]).
  Color get onAccent => Colors.black;

  // form / settings / sheets / controls
  final Color _panel, ink, _panelRule, _field, _track, chipOffText, _label, rowLabel, _placeholder, _btn;
  final Color _btnCircle, _btnCircleBorder, onBg, onFg, _segThumbNeutral, _switchOff, _tabIdle, _tabBarBorder;

  /// [c] with [t] (dark, light) of the accent mixed in. A surface takes the
  /// accent's hue but not its lightness: it never gets darker on light or
  /// lighter on dark, so every ink keeps its contrast on it.
  /// [k] is the group's Accent strength (1 = as designed). On dark the slack
  /// shrinks with a weaker setting but never grows past the usual, so a
  /// stronger one adds hue, not lightness, and the inks keep their contrast.
  Color _tint(Color c, (double, double) t, double k) =>
      _mix(c, accent, _amount(t, k), up: light, slack: light ? 0 : .005 * math.min(k, 1));

  /// [c] (a text grey) pulled towards the accent on dark, its ink on light;
  /// never lighter on light or darker on dark, so it reads as well as before.
  Color _tintInk(Color c, (double, double) t) =>
      _mix(c, light ? _accent.ink : accent, _amount(t, strength.highlights), up: !light);

  /// This theme's share of [t], scaled by [k] (never more than all of it).
  double _amount((double, double) t, double k) => ((light ? t.$2 : t.$1) * k).clamp(0.0, 1.0);

  /// [c] lerped [t] of the way to [to], then its lightness moved back (up or
  /// down) until it is at least as far from the other end as [c] was.
  /// On dark a surface may go [slack] lighter in luminance (pure black can't
  /// take a hue otherwise); the dark inks keep 4.5 : 1 on it.
  static Color _mix(Color c, Color to, double t, {required bool up, double slack = 0}) {
    if (t == 0) return c;
    return _mixes.putIfAbsent((c.toARGB32(), to.toARGB32(), t, up, slack), () {
      final want = c.computeLuminance() + slack;
      var h = HSLColor.fromColor(Color.lerp(c, to, t)!);
      bool ok(Color x) => up ? x.computeLuminance() >= want : x.computeLuminance() <= want;
      for (var i = 0; i < 500 && !ok(h.toColor()); i++) {
        h = h.withLightness((h.lightness + (up ? .002 : -.002)).clamp(0.0, 1.0));
      }
      return h.toColor();
    });
  }

  static final _mixes = <(int, int, double, bool, double), Color>{};

  /// The screen behind everything. Dark stays pure black with the wash off.
  Color get bg => light || darkWash ? _tint(_bg, _Tint.bg, strength.backgrounds) : _bg;
  Color get board => _tint(_board, _Tint.board, strength.backgrounds);
  Color get row => _tint(_row, _Tint.board, strength.backgrounds);
  Color get rowNext => _tint(_rowNext, _Tint.rowNext, strength.backgrounds);
  Color get rule => _tint(_rule, _Tint.rule, strength.surfaces);
  Color get panel => _tint(_panel, _Tint.panel, strength.surfaces);
  Color get panelRule => _tint(_panelRule, _Tint.panelRule, strength.surfaces);
  Color get field => _tint(_field, _Tint.field, strength.surfaces);
  Color get track => _tint(_track, _Tint.track, strength.surfaces);
  Color get btn => _tint(_btn, _Tint.btn, strength.highlights);
  Color get btnCircle => _tint(_btnCircle, _Tint.btnCircle, strength.highlights);
  Color get btnCircleBorder => _tint(_btnCircleBorder, _Tint.btnCircleBorder, strength.highlights);
  Color get segThumbNeutral => _tint(_segThumbNeutral, _Tint.segThumb, strength.highlights);
  Color get switchOff => _tint(_switchOff, _Tint.switchOff, strength.highlights);
  Color get tabBarBorder => _tint(_tabBarBorder, _Tint.tabBarBorder, strength.surfaces);

  /// Section heads and field labels: carry the accent's hue.
  Color get label => _tintInk(_label, _Tint.label);
  Color get placeholder => _tintInk(_placeholder, _Tint.placeholder);
  Color get tabIdle => _tintInk(_tabIdle, _Tint.tabIdle);

  /// The bottom bar: a step towards the accent from the screen behind it.
  /// Dark with "Colour in dark mode" off: pure black, like [bg].
  Color get navBar => !light && !darkWash
      ? _bg
      : _mix(
          bg,
          accent,
          _amount((.10, .16), strength.backgrounds),
          up: light,
          slack: light ? 0 : .006 * math.min(strength.backgrounds, 1),
        );

  /// A soft accent fill (selected pills, the active tab's indicator, chips
  /// that are on but not filled). Text on it is [ink] / [accentInk].
  /// Accent strength → Highlights moves it between half and one and a half
  /// times its usual alpha (never gone: it marks what's selected), held back
  /// above the usual so [ink] keeps 4.5 : 1 and [accentInk] 3 : 1 on it.
  Color get accentSoft {
    final base = light ? .32 : .20;
    final want = base * (.5 + .5 * strength.highlights);
    Color soft(double a) => Color.alphaBlend(accent.withValues(alpha: a), panel);
    if (want <= base) return soft(want);
    return _softs.putIfAbsent((accent.toARGB32(), panel.toARGB32(), light, want), () {
      bool ok(Color c) => contrastRatio(ink, c) >= 4.5 && contrastRatio(accentInk, c) >= 3;
      var a = want;
      while (a > base && !ok(soft(a))) {
        a = math.max(base, a - .01);
      }
      return soft(a);
    });
  }

  static final _softs = <(int, int, bool, double), Color>{};

  /// How much accent the header wash (HeadWash) starts with at the top of
  /// the screen: light .46 into the paper; dark capped so the grey header
  /// text keeps 4.5 : 1, and none with "Colour in dark mode" off. Scaled by
  /// Accent strength → Backgrounds; a stronger setting is held at the same
  /// 4.5 : 1 for [sub] but never below the usual amount.
  double get headWashPeak {
    final k = strength.backgrounds;
    if (!light) {
      if (!darkWash) return 0.0;
      final usual = darkWashPeak(accent, bg: bg, text: sub);
      return k <= 1
          ? darkWashPeak(accent, bg: bg, text: sub, peak: .30 * k)
          : math.max(usual, darkWashPeak(accent, bg: bg, text: sub, peak: .30 * k));
    }
    const base = .46;
    if (k <= 1) return base * k;
    return math.max(base, darkWashPeak(accent, bg: bg, text: sub, peak: base * k));
  }

  // status & semantic accents
  final Color red, redBtn, green, gainGreen, lossRed, amber, blue, prioBlue;
  final Color infoBg, infoFg, toastBg, toastFg, toastActionBg, scrim, shadow;
  final Color liveSub, liveProgTrack, liveProgFill;

  const Pal._({
    required this.light,
    required this._bg,
    required this._board,
    required this._row,
    required this._rowNext,
    required this._rule,
    required this.text,
    required this.sub,
    Color? nextNum,
    required this.progTrack,
    required this._panel,
    required this.ink,
    required this._panelRule,
    required this._field,
    required this._track,
    required this.chipOffText,
    required this._label,
    required this.rowLabel,
    required this._placeholder,
    required this._btn,
    required this._btnCircle,
    required this._btnCircleBorder,
    required this.onBg,
    required this.onFg,
    required this._segThumbNeutral,
    required this._switchOff,
    required this._tabIdle,
    required this._tabBarBorder,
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
    Accent accent = Accent.subway,
    this.darkWash = true,
    this.strength = AccentStrength.normal,
    // The neutrals (private formals) are kept as given; their getters add the
    // accent tint. Accent and nextNum are assigned here.
    // ignore: prefer_initializing_formals
  }) : _nextNum = nextNum,
       // ignore: prefer_initializing_formals
       _accent = accent;

  /// The dark palette with this one's accent (the lock screen is always dark).
  Pal get darkTwin => light ? Pal.dark.withAccent(_accent, darkWash: darkWash, strength: strength) : this;

  /// This palette with the accent [a] and, when given, the dark wash on or off
  /// and the accent strength (the same palette when nothing changes).
  Pal withAccent(Accent a, {bool? darkWash, AccentStrength? strength}) =>
      a == _accent && (darkWash ?? this.darkWash) == this.darkWash && (strength ?? this.strength) == this.strength
      ? this
      : Pal._(
          light: light,
          // The untinted neutrals: the new accent tints them afresh.
          bg: _bg,
          board: _board,
          row: _row,
          rowNext: _rowNext,
          rule: _rule,
          text: text,
          sub: sub,
          progTrack: progTrack,
          panel: _panel,
          ink: ink,
          panelRule: _panelRule,
          field: _field,
          track: _track,
          chipOffText: chipOffText,
          label: _label,
          rowLabel: rowLabel,
          placeholder: _placeholder,
          btn: _btn,
          btnCircle: _btnCircle,
          btnCircleBorder: _btnCircleBorder,
          onBg: onBg,
          onFg: onFg,
          segThumbNeutral: _segThumbNeutral,
          switchOff: _switchOff,
          tabIdle: _tabIdle,
          tabBarBorder: _tabBarBorder,
          red: red,
          redBtn: redBtn,
          green: green,
          gainGreen: gainGreen,
          lossRed: lossRed,
          amber: amber,
          blue: blue,
          prioBlue: prioBlue,
          infoBg: infoBg,
          infoFg: infoFg,
          toastBg: toastBg,
          toastFg: toastFg,
          toastActionBg: toastActionBg,
          scrim: scrim,
          shadow: shadow,
          liveSub: liveSub,
          liveProgTrack: liveProgTrack,
          liveProgFill: liveProgFill,
          nextNum: _nextNum,
          accent: a,
          darkWash: darkWash ?? this.darkWash,
          strength: strength ?? this.strength,
        );

  @override
  bool operator ==(Object other) =>
      other is Pal &&
      other.light == light &&
      other._accent == _accent &&
      other.darkWash == darkWash &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(light, _accent, darkWash, strength);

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
