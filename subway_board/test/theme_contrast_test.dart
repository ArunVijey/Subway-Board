import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/main.dart' show overlayStyleFor;
import 'package:subwayboard/ui/accent.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/motion.dart';
import 'package:subwayboard/ui/theme.dart';

// Every surface and grey takes some of the accent (Pal's tint), so the pairs
// are checked for every swatch and a sweep of hues, in both themes, with the
// dark wash on and off, and at the Accent strength sliders' extremes (all
// weakest, all strongest and mixed) as well as the usual middle.
final _accents = [
  Accent.subway,
  for (final c in kAccentSwatches) Accent.of(c),
  for (var h = 0; h < 360; h += 20) Accent.of(HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()),
  for (var h = 0; h < 360; h += 40) Accent.of(HSVColor.fromAHSV(1, h.toDouble(), .4, .5).toColor()),
];
const _strengths = [
  AccentStrength.normal,
  AccentStrength(backgrounds: AccentStrength.min, surfaces: AccentStrength.min, highlights: AccentStrength.min),
  AccentStrength(backgrounds: AccentStrength.max, surfaces: AccentStrength.max, highlights: AccentStrength.max),
  AccentStrength(backgrounds: AccentStrength.min, surfaces: AccentStrength.max, highlights: AccentStrength.min),
  AccentStrength(backgrounds: AccentStrength.max, surfaces: AccentStrength.min, highlights: AccentStrength.max),
];
final _pals = [
  for (final a in _accents)
    for (final p in [Pal.dark, Pal.lightPal])
      for (final wash in [true, false])
        for (final st in _strengths) p.withAccent(a, darkWash: wash, strength: st),
];

void main() {
  test('Pal dark and light key pairs meet WCAG AA contrast', () {
    for (final pal in _pals) {
      final tag = '${pal.light ? 'light' : 'dark'} ${pal.accent} ${pal.strength.toJson()}';

      // Primary & secondary text on scaffold, board, panel, field, rowNext.
      expect(contrastRatio(pal.text, pal.bg), greaterThanOrEqualTo(4.5), reason: '$tag text/bg');
      expect(contrastRatio(pal.sub, pal.bg), greaterThanOrEqualTo(4.5), reason: '$tag sub/bg');
      expect(contrastRatio(pal.text, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag text/board');
      expect(contrastRatio(pal.sub, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag sub/board');
      expect(contrastRatio(pal.text, pal.rowNext), greaterThanOrEqualTo(4.5), reason: '$tag text/rowNext');
      expect(contrastRatio(pal.ink, pal.panel), greaterThanOrEqualTo(4.5), reason: '$tag ink/panel');
      expect(contrastRatio(pal.label, pal.panel), greaterThanOrEqualTo(4.5), reason: '$tag label/panel');
      expect(contrastRatio(pal.rowLabel, pal.panel), greaterThanOrEqualTo(4.5), reason: '$tag rowLabel/panel');
      expect(contrastRatio(pal.placeholder, pal.field), greaterThanOrEqualTo(4.5), reason: '$tag placeholder/field');
      expect(contrastRatio(pal.placeholder, pal.panel), greaterThanOrEqualTo(4.5), reason: '$tag placeholder/panel');
      expect(contrastRatio(pal.tabIdle, pal.bg), greaterThanOrEqualTo(4.5), reason: '$tag tabIdle/bg');
      expect(contrastRatio(pal.onFg, pal.onBg), greaterThanOrEqualTo(4.5), reason: '$tag onFg/onBg');
      expect(contrastRatio(pal.chipOffText, pal.track), greaterThanOrEqualTo(4.5), reason: '$tag chipOffText/track');
      // The bottom bar: idle tab names, and the active one on its accent pill.
      expect(contrastRatio(pal.tabIdle, pal.navBar), greaterThanOrEqualTo(4.5), reason: '$tag tabIdle/navBar');
      expect(contrastRatio(pal.accentInk, pal.navBar), greaterThanOrEqualTo(4.5), reason: '$tag accentInk/navBar');
      expect(contrastRatio(pal.accentInk, pal.accentSoft), greaterThanOrEqualTo(3), reason: '$tag tab icon/pill');
      expect(contrastRatio(pal.ink, pal.accentSoft), greaterThanOrEqualTo(4.5), reason: '$tag ink/accentSoft');
      expect(contrastRatio(pal.label, pal.bg), greaterThanOrEqualTo(4.5), reason: '$tag label/bg');
      // Section heads and field labels on the cards and fields they sit on.
      expect(contrastRatio(pal.label, pal.field), greaterThanOrEqualTo(4.5), reason: '$tag label/field');
      expect(contrastRatio(pal.tabIdle, pal.panel), greaterThanOrEqualTo(4.5), reason: '$tag tabIdle/panel');
      // The header wash at its peak: the grey header text keeps 4.5 : 1 on
      // dark always; on light a stronger setting never reads worse than the
      // usual one (light's usual .46 is as designed, not capped).
      Color top(Pal p) => Color.lerp(p.bg, p.accent, p.headWashPeak)!;
      if (!pal.light) {
        expect(contrastRatio(pal.sub, top(pal)), greaterThanOrEqualTo(4.5), reason: '$tag sub/header wash');
      } else if (pal.strength.backgrounds > 1) {
        final usual = Pal.lightPal.withAccent(Accent.of(pal.accent));
        expect(
          contrastRatio(pal.sub, top(pal)),
          greaterThanOrEqualTo(math.min(4.5, contrastRatio(pal.sub, top(usual))) - .01),
          reason: '$tag sub/header wash',
        );
      }
      expect(contrastRatio(pal.text, top(pal)), greaterThanOrEqualTo(4.5), reason: '$tag text/header wash');

      // Status & semantic inks on board & bg.
      expect(contrastRatio(pal.red, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag red/board');
      expect(contrastRatio(pal.green, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag green/board');
      expect(contrastRatio(pal.gainGreen, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag gainGreen/board');
      expect(contrastRatio(pal.lossRed, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag lossRed/board');
      expect(contrastRatio(pal.amber, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag amber/board');
      expect(contrastRatio(pal.accentInk, pal.board), greaterThanOrEqualTo(4.5), reason: '$tag accentInk/board');
      expect(contrastRatio(pal.accentInk, pal.bg), greaterThanOrEqualTo(4.5), reason: '$tag accentInk/bg');
      expect(contrastRatio(pal.infoFg, pal.infoBg), greaterThanOrEqualTo(4.5), reason: '$tag infoFg/infoBg');
      expect(contrastRatio(pal.toastFg, pal.toastBg), greaterThanOrEqualTo(4.5), reason: '$tag toastFg/toastBg');
      expect(contrastRatio(Colors.white, kGreen), greaterThanOrEqualTo(4.5), reason: 'white/kGreen');
      expect(contrastRatio(Colors.white, pal.redBtn), greaterThanOrEqualTo(4.5), reason: 'white/redBtn');
    }
  });

  group('Accent strength', () {
    const weakest = AccentStrength(backgrounds: 0, surfaces: 0, highlights: 0);
    const strongest = AccentStrength(backgrounds: 2, surfaces: 2, highlights: 2);
    List<Color> swatch(Pal p) => [
      p.bg, p.board, p.row, p.rowNext, p.rule, p.panel, p.panelRule, p.field, p.track, p.btn, p.btnCircle, //
      p.btnCircleBorder, p.segThumbNeutral, p.switchOff, p.tabBarBorder, p.label, p.placeholder, p.tabIdle,
      p.navBar, p.accentSoft,
    ];

    test('the default is exactly the look without the setting', () {
      for (final a in _accents) {
        for (final p in [Pal.dark, Pal.lightPal]) {
          for (final wash in [true, false]) {
            final plain = p.withAccent(a, darkWash: wash);
            final usual = p.withAccent(a, darkWash: wash, strength: AccentStrength.normal);
            expect(usual, plain);
            expect(swatch(usual), swatch(plain));
            expect(usual.headWashPeak, plain.headWashPeak);
          }
        }
      }
      // Dark's header wash is the same as before the setting.
      final dark = Pal.dark.withAccent(Accent.subway);
      expect(dark.headWashPeak, darkWashPeak(dark.accent, bg: dark.bg, text: dark.sub));
      expect(Pal.lightPal.headWashPeak, .46);
    });

    test('weakest is neutral, strongest takes more of the accent', () {
      for (final p in [Pal.dark, Pal.lightPal]) {
        final a = Accent.of(const Color(0xFF38BDF8)); // sky: far from the neutrals' warm grey
        final usual = p.withAccent(a);
        final weak = p.withAccent(a, strength: weakest);
        final strong = p.withAccent(a, strength: strongest);
        final neutral = p.withAccent(Accent.subway, strength: weakest);
        // At the weakest end no surface or grey takes any accent at all.
        expect(weak.bg, neutral.bg);
        expect(weak.panel, neutral.panel);
        expect(weak.label, neutral.label);
        expect(weak.btn, neutral.btn);
        expect(weak.navBar, weak.bg);
        expect(weak.headWashPeak, 0);
        // Hue distance from the accent: weaker < usual < stronger.
        double hueOff(Color c) {
          final d = (HSLColor.fromColor(c).hue - HSLColor.fromColor(a.base).hue).abs() % 360;
          return HSLColor.fromColor(c).saturation * (1 - (d > 180 ? 360 - d : d) / 180);
        }

        for (final pick in <Color Function(Pal)>[(x) => x.board, (x) => x.panel, (x) => x.field, (x) => x.btn]) {
          expect(hueOff(pick(strong)), greaterThan(hueOff(pick(usual))), reason: '${p.light}');
          expect(hueOff(pick(usual)), greaterThan(hueOff(pick(weak))), reason: '${p.light}');
        }
        // The wash: more on light; on dark the 4.5 : 1 cap (measured on the
        // stronger, more coloured black) can hold it a touch under the usual.
        expect(strong.headWashPeak, greaterThanOrEqualTo(usual.headWashPeak * .9));
        expect(strong.accentSoft, isNot(usual.accentSoft));
      }
    });

    test('dark mode with "Colour in dark mode" off stays pure black at any strength', () {
      for (final st in _strengths) {
        for (final a in _accents) {
          final p = Pal.dark.withAccent(a, darkWash: false, strength: st);
          expect(p.bg, const Color(0xFF000000));
          expect(p.headWashPeak, 0);
          // The bottom tab bar and Android's nav bar too (audit finding).
          expect(p.navBar, const Color(0xFF000000));
          expect(overlayStyleFor(p).systemNavigationBarColor, const Color(0xFF000000));
          // Light ignores the dark setting; dark with it on keeps its tint.
          final light = Pal.lightPal.withAccent(a, strength: st);
          expect(Pal.lightPal.withAccent(a, darkWash: false, strength: st).navBar, light.navBar);
        }
      }
      // Setting on: the bar still takes the accent, as before.
      final on = Pal.dark.withAccent(Accent.of(const Color(0xFF38BDF8)));
      expect(on.navBar, isNot(const Color(0xFF000000)));
    });

    test('saved values are read safely', () {
      expect(AccentStrength.saved(null), AccentStrength.normal);
      expect(AccentStrength.saved('x'), AccentStrength.normal);
      expect(
        AccentStrength.saved(const {'bg': 9, 'surfaces': -3, 'highlights': 'no'}),
        const AccentStrength(backgrounds: 2, surfaces: 0),
      );
      expect(AccentStrength.saved(const {'bg': .5}), const AccentStrength(backgrounds: .5));
      expect(AccentStrength.saved(strongest.toJson()), strongest);
    });
  });

  test('darkTextOn and onColor guarantee >= 4.5:1 for all line and money palette colors', () {
    for (final hex in [...kPalette, ...kPaletteMoney]) {
      final c = hexColor(hex);
      final fg = darkTextOn(hex) ? Colors.black : Colors.white;
      expect(contrastRatio(fg, c), greaterThanOrEqualTo(4.5), reason: 'darkTextOn($hex)');
      expect(contrastRatio(onColor(c), c), greaterThanOrEqualTo(4.5), reason: 'onColor($hex)');
    }
  });

  // The 2.9 type pass (docs/typography-2.9). Every Typo style is under WCAG's
  // "large text" size (24 px, or 18.66 px bold) except hero, display, title,
  // headline, rowTitle and heading, so the small styles need 4.5:1. Each text
  // ink is checked on every surface text can sit on, at 4.5:1, which covers
  // the large styles' 3:1 too. Translucent text is blended onto its surface.
  double on(Color fg, Color bg) => contrastRatio(Color.alphaBlend(fg, bg), bg);

  test('every text ink is AA on every surface (type scale)', () {
    for (final pal in _pals) {
      final tag = '${pal.light ? 'light' : 'dark'} ${pal.accent} ${pal.strength.toJson()}';
      final inks = {
        'text': pal.text, 'sub': pal.sub, 'ink': pal.ink, 'label': pal.label, //
        'rowLabel': pal.rowLabel, 'placeholder': pal.placeholder, 'accentInk': pal.accentInk,
        'red': pal.red, 'green': pal.green, 'amber': pal.amber,
      };
      final surfaces = {
        'bg': pal.bg, 'board': pal.board, 'row': pal.row, 'rowNext': pal.rowNext, //
        'panel': pal.panel, 'field': pal.field,
      };
      for (final i in inks.entries) {
        for (final s in surfaces.entries) {
          // Amber text is only money's "OVER PACE" (on bg and the panel); priority 2
          // is a flag icon or a filled chip. It's never on the next-departure
          // row or a field, where light amber would be 3.9:1.
          if (i.key == 'amber' && (s.key == 'rowNext' || s.key == 'field')) continue;
          expect(on(i.value, s.value), greaterThanOrEqualTo(4.5), reason: '$tag ${i.key} on ${s.key}');
        }
      }
      // The priority picker's chosen chip: its label on the priority colour.
      for (final c in [pal.onBg, pal.red, pal.amber, pal.prioBlue]) {
        expect(on(onColor(c), c), greaterThanOrEqualTo(4.5), reason: '$tag priority chip $c');
      }
      // The toast's action ("UNDO") is caption-size yellow on its own chip.
      expect(on(pal.accent, pal.toastActionBg), greaterThanOrEqualTo(4.5), reason: '$tag UNDO');
      // Swipe labels on a task row (DONE, TOMORROW): label-size white.
      expect(on(Colors.white, kGreen), greaterThanOrEqualTo(4.5), reason: 'DONE swipe');
      expect(on(Colors.white, pal.blue), greaterThanOrEqualTo(4.5), reason: '$tag TOMORROW swipe');
    }
  });

  test('agenda cards are AA for every line colour', () {
    for (final pal in [Pal.dark, Pal.lightPal]) {
      final tag = pal.light ? 'light' : 'dark';
      for (final hex in kPalette) {
        final c = hexColor(hex);
        final onC = darkTextOn(hex) ? Colors.black : Colors.white;
        // A timed card: title and the meta line in onC on the line colour.
        expect(on(onC, c), greaterThanOrEqualTo(4.5), reason: '$tag timed card $hex');
        // Its line badge: a tag-size letter on a shade of the card.
        final badge = Color.alphaBlend(agendaBadgeShade(onC), c);
        expect(on(onC, badge), greaterThanOrEqualTo(4.5), reason: '$tag badge on $hex');
        // An all-day card: pal.text on a tint of the line colour.
        final tint = Color.alphaBlend(c.withValues(alpha: pal.light ? .14 : .16), pal.bg);
        expect(on(pal.text, tint), greaterThanOrEqualTo(4.5), reason: '$tag all-day card $hex');
      }
      // The live card: black on yellow.
      expect(on(Colors.black, pal.accent), greaterThanOrEqualTo(4.5), reason: 'live card');
    }
  });

  // An ended departure is faded (kFadedOpacity, raised where it must be):
  // its text keeps 3:1 against what's behind it, in both themes, every line.
  double faded(Color fg, Color bg, Color under, double a) =>
      contrastRatio(Color.alphaBlend(fg.withValues(alpha: a), under), Color.alphaBlend(bg.withValues(alpha: a), under));

  test('ended agenda cards and board rows keep 3:1 for every line colour', () {
    for (final pal in [Pal.dark, Pal.lightPal]) {
      final tag = pal.light ? 'light' : 'dark';
      for (final hex in kPalette) {
        final c = hexColor(hex);
        final onC = darkTextOn(hex) ? Colors.black : Colors.white;
        final a = endedOpacity(c, onC, pal);
        expect(a, inInclusiveRange(kFadedOpacity, .9), reason: '$tag $hex still looks ended');
        expect(faded(onC, c, pal.bg, a), greaterThanOrEqualTo(3), reason: '$tag ended card $hex');
        final badge = Color.alphaBlend(agendaBadgeShade(onC), c);
        expect(faded(onC, badge, pal.bg, a), greaterThanOrEqualTo(3), reason: '$tag ended badge $hex');
      }
      final rows = doneRowsOpacity(pal, kPalette);
      expect(rows, inInclusiveRange(kFadedOpacity, .9), reason: '$tag done rows still look done');
      expect(faded(pal.text, pal.row, pal.board, rows), greaterThanOrEqualTo(3), reason: '$tag done row title');
      expect(faded(pal.sub, pal.row, pal.board, rows), greaterThanOrEqualTo(3), reason: '$tag done row time');
      for (final hex in kPalette) {
        final onC = darkTextOn(hex) ? Colors.black : Colors.white;
        expect(faded(onC, hexColor(hex), pal.board, rows), greaterThanOrEqualTo(3), reason: '$tag done badge $hex');
      }
    }
  });

  test('date formatting helpers produce consistent strings', () {
    final nov30 = DateTime(2026, 11, 30, 14).millisecondsSinceEpoch;
    final dec6 = DateTime(2026, 12, 6, 14).millisecondsSinceEpoch;
    final nov21 = DateTime(2026, 11, 21, 14).millisecondsSinceEpoch;
    expect(shortDate(nov30), 'Nov 30');
    expect(shortDate(nov30, year: true), 'Nov 30, 2026');
    expect(dayHeading(nov30), 'Mon, Nov 30');
    expect(dayHeading(nov30, long: true), 'Monday, Nov 30');
    expect(monthYearLabel(nov30), 'November 2026');
    expect(rangeLabel(nov21, nov30), 'Nov 21 – 30');
    expect(rangeLabel(nov30, dec6), 'Nov 30 – Dec 6');
  });
}
