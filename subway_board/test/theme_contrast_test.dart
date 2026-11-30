import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/util.dart';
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
