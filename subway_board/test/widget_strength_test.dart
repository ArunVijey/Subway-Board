// Accent strength on the home-screen widget: the one accent-tinted part the
// widget shares with the app is the header wash, so Backgrounds scales it
// (light and dark) through the same headWashPeakFor the app's Pal uses. The
// usual strength sends exactly what the widget had before; "Colour in dark
// mode" off stays pure black; the header text reads at the extremes.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/widget_bridge.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState fresh() => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = []
    ..s.settings.notify = false;

  Map<String, dynamic> snap(AppState app) => jsonDecode(WidgetBridge.snapshot(app.s)) as Map<String, dynamic>;
  double dark(AppState app) => (snap(app)['darkWash'] as num).toDouble();
  double light(AppState app) => (snap(app)['lightWash'] as num).toDouble();

  // The widget's own page and grey header text (WidgetData.kt Pal).
  const paper = Color(0xFFFAF8F4), black = Color(0xFF000000);
  const lightSub = Color(0xFF57534E), darkSub = Color(0xFFA1A1AA);
  const accents = [null, Color(0xFF38BDF8), Color(0xFF8B5CF6), Color(0xFF84CC16), Color(0xFFEF4444)];

  test('the usual strength sends what the widget had before', () {
    final app = fresh();
    for (final c in accents) {
      app.setAccentColor(c);
      final a = Accent.of(c).base;
      expect(dark(app), darkWashPeak(a), reason: '$c dark');
      expect(light(app), .46, reason: '$c light');
    }
    app.dispose();
  });

  test('Backgrounds scales the wash both ways, and the header text stays readable', () {
    final app = fresh();
    for (final c in accents) {
      app.setAccentColor(c);
      final a = Accent.of(c).base;
      app.setAccentStrength(const AccentStrength(backgrounds: 0));
      expect(dark(app), 0, reason: '$c weakest dark');
      expect(light(app), 0, reason: '$c weakest light');

      app.setAccentStrength(const AccentStrength(backgrounds: .5));
      expect(light(app), closeTo(.23, 1e-9));
      expect(dark(app), lessThanOrEqualTo(darkWashPeak(a)));

      app.setAccentStrength(const AccentStrength(backgrounds: 2));
      expect(dark(app), greaterThanOrEqualTo(darkWashPeak(a)), reason: '$c strongest dark');
      expect(light(app), greaterThanOrEqualTo(.46), reason: '$c strongest light');
      expect(contrastRatio(darkSub, Color.lerp(black, a, dark(app))!), greaterThanOrEqualTo(4.5));
      // Light: the grey reads at least as well as at the usual .46 (held to
      // 4.5 : 1 above it), and the black title and icons stay AAA.
      final usual = contrastRatio(lightSub, Color.lerp(paper, a, .46)!);
      final top = Color.lerp(paper, a, light(app))!;
      expect(contrastRatio(lightSub, top), greaterThanOrEqualTo(math.min(4.5, usual) - 1e-9), reason: '$c');
      expect(contrastRatio(const Color(0xFF111111), top), greaterThanOrEqualTo(7), reason: '$c');
      expect(dark(app), lessThanOrEqualTo(1));
      expect(light(app), lessThanOrEqualTo(1));
    }
    app.dispose();
  });

  test('"Colour in dark mode" off stays pure black at any strength', () {
    final app = fresh()..setDarkWash(false);
    for (final k in const [0.0, 1.0, 2.0]) {
      app.setAccentStrength(AccentStrength(backgrounds: k));
      expect(dark(app), 0);
    }
    app.dispose();
  });

  test('Cards & surfaces and Buttons & highlights leave the widget as it is', () {
    final app = fresh();
    final before = WidgetBridge.snapshot(app.s);
    app.setAccentStrength(const AccentStrength(surfaces: 0, highlights: 2));
    expect(WidgetBridge.snapshot(app.s), before);
    app.dispose();
  });

  test('a restored backup carries its strength to the widget', () {
    final from = fresh()..setAccentStrength(const AccentStrength(backgrounds: .5));
    final parsed = from.readBackup(from.backupJson());
    final app = fresh();
    expect(light(app), .46);
    app.restoreBackup(parsed!.$1);
    expect(light(app), closeTo(.23, 1e-9));
    from.dispose();
    app.dispose();
  });
}
