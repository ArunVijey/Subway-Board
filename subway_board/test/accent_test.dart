// Accent colour: any pick stays readable under black text, resets cleanly,
// is saved with the settings and travels to the home-screen widget.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/main.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/widget_bridge.dart';
import 'package:subwayboard/ui/lock_screen.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  double contrastWithBlack(Color c) => (c.computeLuminance() + .05) / .05;

  test('dark picks are lifted until black text reads (7:1 or better), hue kept', () {
    for (final c in const [Color(0xFF0A1A5C), Color(0xFF5B21B6), Color(0xFF7F1D1D), Color(0xFF064E3B)]) {
      final a = Accent.of(c);
      final used = a.base;
      expect(contrastWithBlack(used), greaterThanOrEqualTo(7));
      expect(HSLColor.fromColor(used).hue, closeTo(HSLColor.fromColor(c).hue, 2));
      expect(a.hi.computeLuminance(), greaterThan(used.computeLuminance()));
      // Ink on the cream board reads too.
      final cream = const Color(0xFFF6F3EC).computeLuminance();
      expect((cream + .05) / (a.ink.computeLuminance() + .05), greaterThanOrEqualTo(4.5));
    }
  });

  test('bright picks stay as they are; reset brings the yellow back', () {
    expect(Accent.of(const Color(0xFF38BDF8)).base, const Color(0xFF38BDF8));
    expect(Accent.of(null), Accent.subway);
    expect(Accent.of(null).base, kDefaultAccent);
    expect(Accent.of(null).hi, const Color(0xFFFFDC3D));
    expect(Accent.of(kDefaultAccent), Accent.subway);
  });

  test('saved in settings, and the widget gets it', () {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    app.setAccentColor(const Color(0xFF38BDF8));
    expect(app.s.settings.extra['accent'], '#38bdf8');
    expect(app.accentPick, const Color(0xFF38BDF8));
    final back = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>);
    expect(back.settings.extra['accent'], '#38bdf8');
    final snap = jsonDecode(WidgetBridge.snapshot(app.s)) as Map<String, dynamic>;
    expect(snap['accent'], '#38bdf8');
    expect(snap['accentHi'], isNot('#38bdf8'));
    expect(snap['accentInk'], accentHex(Accent.of(const Color(0xFF38BDF8)).ink));
    app.setAccentColor(null);
    expect(app.s.settings.extra.containsKey('accent'), isFalse);
    expect((jsonDecode(WidgetBridge.snapshot(app.s)) as Map)['accent'], '#f7c400');
    app.dispose();
  });

  test('the widget gets dark mode’s header wash, capped like the app’s, and pure black when it’s off', () {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    num wash() => (jsonDecode(WidgetBridge.snapshot(app.s)) as Map)['darkWash'] as num;
    // Yellow: capped below 30 % so the grey header text keeps 4.5 : 1.
    expect(wash(), darkWashPeak(const Color(0xFFF7C400)));
    expect(wash(), lessThan(.30));
    expect(
      // The widget's board is pure black (Pal.bg takes a little accent in the app).
      contrastRatio(Pal.dark.sub, Color.lerp(const Color(0xFF000000), const Color(0xFFF7C400), wash().toDouble())!),
      greaterThanOrEqualTo(4.5),
    );
    app.setAccentColor(const Color(0xFF8B5CF6)); // violet: the full 30 %
    expect(wash(), closeTo(.30, 1e-9));
    app.setDarkWash(false);
    expect(wash(), 0);
    app.dispose();
  });

  test('bad saved values fall back to the yellow', () {
    expect(accentFromHex('#12'), isNull);
    expect(accentFromHex(42), isNull);
    expect(accentFromHex('#38BDF8'), const Color(0xFF38BDF8));
  });

  test('the accent comes from the saved pick, and a restore brings its own', () {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    expect(app.accent, Accent.subway);
    app.setAccentColor(const Color(0xFF0A1A5C)); // lifted when saved
    final lifted = Accent.of(const Color(0xFF0A1A5C));
    expect(app.accent, lifted);
    expect(app.s.settings.extra['accent'], accentHex(lifted.base));
    // Saved already lifted, so reading it back gives the same accent.
    expect(Accent.saved(app.s.settings.extra['accent']), lifted);

    final backup = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
    app.setAccentColor(null);
    expect(app.accent, Accent.subway);
    app.restoreBackup(backup);
    expect(app.accent, lifted);
    app.dispose();
  });

  testWidgets('a new accent reaches the theme and the screen without a full rebuild', (tester) async {
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.settings.notify = false
      ..s.settings.theme = 'dark'; // where Material's primary is the accent
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const SubwayApp()));
    await tester.pump(const Duration(seconds: 2));

    Pal pal() => tester.widget<PalScope>(find.byType(PalScope)).pal;
    bool painted(Color c) => find
        .byWidgetPredicate((w) {
          final d = switch (w) {
            Container(:final decoration) => decoration,
            DecoratedBox(:final decoration) => decoration,
            _ => null,
          };
          return d is BoxDecoration && d.color == c;
        })
        .evaluate()
        .isNotEmpty;

    expect(pal().accent, kDefaultAccent);
    expect(painted(kDefaultAccent), isTrue);

    const sky = Color(0xFF38BDF8);
    app.setAccentColor(sky);
    await tester.pump();
    expect(pal().accent, sky);
    expect(painted(sky), isTrue);
    await tester.pump(const Duration(milliseconds: 300)); // Material's theme fade
    expect(Theme.of(tester.element(find.byType(PalScope))).colorScheme.primary, sky);
    expect(painted(kDefaultAccent), isFalse);

    app.setAccentColor(null);
    await tester.pump();
    expect(pal().accent, kDefaultAccent);
    expect(painted(sky), isFalse);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('the lock screen is dark, in the accent that was picked', (tester) async {
    const sky = Color(0xFF38BDF8);
    final light = Pal.lightPal.withAccent(Accent.of(sky));
    await tester.pumpWidget(
      MaterialApp(
        home: PalScope(
          pal: light,
          child: LockScreen(authenticating: false, onUnlock: () {}),
        ),
      ),
    );
    final inner = tester.widgetList<PalScope>(find.byType(PalScope)).last.pal;
    expect(inner.light, isFalse);
    expect(inner.accent, sky);
    expect(light.darkTwin, Pal.dark.withAccent(Accent.of(sky)));
    expect(Pal.dark.darkTwin, Pal.dark);
  });
}
