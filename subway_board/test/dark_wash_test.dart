// 2.10.1: dark mode's header wash. The accent fades into black at the top,
// capped so the grey header text keeps 4.5 : 1, with a setting to turn it off.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/accent.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the peak', () {
    test('every accent keeps the grey header text at 4.5 : 1', () {
      for (final (c, name) in kAccentNamedSwatches) {
        final pal = Pal.dark.withAccent(Accent.of(c));
        final peak = darkWashPeak(pal.accent, bg: pal.bg, text: pal.sub);
        expect(peak, greaterThan(0), reason: name);
        expect(peak, lessThanOrEqualTo(.30), reason: name);
        final top = Color.lerp(pal.bg, pal.accent, peak)!;
        expect(contrastRatio(pal.sub, top), greaterThanOrEqualTo(4.5), reason: name);
        expect(contrastRatio(pal.text, top), greaterThanOrEqualTo(7), reason: '$name: white text');
      }
    });

    test('bright accents are capped; the rest get the full 30 %', () {
      double peakOf(Color c) => darkWashPeak(Accent.of(c).base);
      expect(peakOf(const Color(0xFFF7C400)), lessThan(.30), reason: 'yellow');
      expect(peakOf(const Color(0xFFBEF264)), lessThan(.30), reason: 'lime');
      expect(peakOf(const Color(0xFFC084FC)), .30, reason: 'violet');
      expect(peakOf(const Color(0xFF7C9CFF)), .30, reason: 'periwinkle');
    });
  });

  group('the setting', () {
    AppState fresh() => AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];

    test('on by default, saved only when off, and older files are on', () {
      final app = fresh();
      expect(app.darkWash, isTrue);
      expect(app.s.settings.extra.containsKey('darkWash'), isFalse);
      app.setDarkWash(false);
      expect(app.darkWash, isFalse);
      final json = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
      expect(normalize(json).settings.extra['darkWash'], false);
      app.setDarkWash(true);
      expect(app.s.settings.extra.containsKey('darkWash'), isFalse, reason: 'nothing new in the file');
      app.dispose();
    });

    test('the palette carries it, and changing it is a new palette', () {
      final on = Pal.dark.withAccent(Accent.subway);
      final off = on.withAccent(Accent.subway, darkWash: false);
      expect(on.darkWash, isTrue);
      expect(off.darkWash, isFalse);
      expect(off == on, isFalse);
      expect(off.withAccent(Accent.subway), same(off), reason: 'unchanged: the same palette');
      expect(off.darkTwin.darkWash, isFalse);
    });
  });

  group('painting', () {
    Future<RenderObject> paintWash(WidgetTester tester, Pal pal) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PalScope(
            pal: pal,
            child: const SizedBox(width: 400, height: 800, child: HeadWash()),
          ),
        ),
      );
      return tester.renderObject(find.byType(HeadWash));
    }

    /// Whether the wash is drawn with a gradient (black is also the default
    /// paint colour, so the colour alone can't tell).
    bool gradient(RenderObject ro) {
      var found = false;
      expect(
        ro,
        paints..everything((method, args) {
          if (method == #drawRect && (args[1] as Paint).shader != null) found = true;
          return true;
        }),
      );
      return found;
    }

    testWidgets('dark, on: a gradient, not flat black', (tester) async {
      final ro = await paintWash(tester, Pal.dark.withAccent(Accent.of(const Color(0xFFC084FC))));
      expect(gradient(ro), isTrue);
    });

    testWidgets('dark, off: plain black, as in 2.10.0', (tester) async {
      final ro = await paintWash(tester, Pal.dark.withAccent(Accent.subway, darkWash: false));
      expect(gradient(ro), isFalse);
      expect(ro, paints..rect(color: const Color(0xFF000000)));
    });

    testWidgets('light: always its wash, whatever the dark setting', (tester) async {
      final ro = await paintWash(tester, Pal.lightPal.withAccent(Accent.subway, darkWash: false));
      expect(gradient(ro), isTrue);
    });
  });
}
