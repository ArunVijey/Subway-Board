import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/motion.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  test('Pal dark and light key pairs meet WCAG AA contrast', () {
    for (final pal in [Pal.dark, Pal.lightPal]) {
      final tag = pal.light ? 'light' : 'dark';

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
    for (final pal in [Pal.dark, Pal.lightPal]) {
      final tag = pal.light ? 'light' : 'dark';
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
