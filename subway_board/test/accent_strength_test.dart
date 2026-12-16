// Accent strength (Settings → Look & feel): three sliders, weak to strong,
// for how much accent the backgrounds, the cards and surfaces, and the
// buttons and highlights take. The middle is the usual look and isn't saved;
// anything else is kept in settings `extra`, so it survives a restart and
// travels with backups and exports like the accent. Contrast at the sliders'
// extremes is checked in theme_contrast_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/main.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';
import 'package:subwayboard/ui/settings_look.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState fresh() => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = []
    ..s.settings.notify = false;

  const custom = AccentStrength(backgrounds: .5, surfaces: 1.75, highlights: 0);

  test('the default is the usual look and nothing is saved for it', () {
    final app = fresh();
    expect(app.accentStrength, AccentStrength.normal);
    expect(app.accentStrength.isNormal, isTrue);
    expect(app.s.settings.extra.containsKey(AccentStrength.key), isFalse);
    expect(Pal.dark.strength, AccentStrength.normal);
    expect(Pal.lightPal.strength, AccentStrength.normal);
    // Setting the usual values (e.g. every slider dragged back to the middle) saves nothing.
    app.setAccentStrength(custom);
    app.setAccentStrength(custom.copyWith(backgrounds: 1, surfaces: 1, highlights: 1));
    expect(app.s.settings.extra.containsKey(AccentStrength.key), isFalse);
    app.dispose();
  });

  test('saved in settings, in backups and exports, and a restore brings its own', () {
    final app = fresh();
    app.setAccentStrength(custom);
    expect(app.accentStrength, custom);
    expect(app.s.settings.extra[AccentStrength.key], {'bg': .5, 'surfaces': 1.75, 'highlights': 0.0});

    // The saved file and the backup file both carry it.
    final back = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>);
    expect(AccentStrength.saved(back.settings.extra[AccentStrength.key]), custom);
    final file = jsonDecode(backupText(app.s, 'now')) as Map<String, dynamic>;
    final state = file['state'] as Map<String, dynamic>;
    expect(AccentStrength.saved((state['settings'] as Map)[AccentStrength.key]), custom);

    // Reset, then restore the backup: the strength comes back with it.
    app.setAccentStrength(AccentStrength.normal);
    expect(app.s.settings.extra.containsKey(AccentStrength.key), isFalse);
    app.restoreBackup(state);
    expect(app.accentStrength, custom);
    app.dispose();
  });

  test('a drag only changes the screen; letting go saves', () {
    final app = fresh();
    final rev = app.dataRev;
    app.setAccentStrength(custom, persist: false);
    expect(app.accentStrength, custom, reason: 'applied live');
    expect(app.dataRev, rev, reason: 'not saved mid-drag');
    app.setAccentStrength(custom);
    expect(app.dataRev, greaterThan(rev));
    app.dispose();
  });

  test('kept across a restart', () async {
    final dir = await AppPlatform.docsDir();
    final f = File('${dir.path}/subway3.json');
    final prev = f.existsSync() ? await f.readAsString() : null;
    addTearDown(() async {
      if (prev != null) {
        await f.writeAsString(prev);
      } else if (f.existsSync()) {
        await f.delete();
      }
    });

    final before = fresh()..setAccentStrength(custom);
    await f.writeAsString(jsonEncode(before.s.toJson()));
    before.dispose();

    final after = AppState(Alerts(), GoogleAuth());
    await after.load(headless: true);
    expect(after.accentStrength, custom);
    after.dispose();
  });

  testWidgets('the sliders and reset on Look & feel apply at once, in the app palette', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = fresh()..s.settings.theme = 'light';
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const SubwayApp()));
    await tester.pump(const Duration(seconds: 2));
    Pal pal() => tester.widget<PalScope>(find.byType(PalScope).first).pal;
    final usual = pal();
    expect(usual.strength, AccentStrength.normal);

    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(builder: (_) => const LookSettingsPage()));
    await tester.pumpAndSettle();

    for (final t in [
      'ACCENT STRENGTH',
      'Backgrounds',
      'Cards & surfaces',
      'Buttons & highlights',
      'Reset to default',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.byType(Slider), findsNWidgets(3));
    expect(find.text('Usual'), findsNWidgets(3));

    // Drag Backgrounds all the way to Strong.
    final bgSlider = find.descendant(of: find.byKey(const ValueKey('strength-bg')), matching: find.byType(Slider));
    await tester.drag(bgSlider, const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(app.accentStrength.backgrounds, AccentStrength.max);
    expect(app.s.settings.extra[AccentStrength.key], isNotNull, reason: 'saved when let go');
    expect(find.text('200%'), findsOneWidget);
    expect(pal().strength.backgrounds, AccentStrength.max);
    expect(pal().bg, isNot(usual.bg));
    expect(pal().panel, usual.panel, reason: 'the other groups are untouched');

    // And Buttons & highlights to Weak.
    final hlSlider = find.descendant(
      of: find.byKey(const ValueKey('strength-highlights')),
      matching: find.byType(Slider),
    );
    await tester.drag(hlSlider, const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(app.accentStrength.highlights, AccentStrength.min);
    expect(find.text('0%'), findsOneWidget);

    await tester.tap(find.text('Reset to default'));
    await tester.pumpAndSettle();
    expect(app.accentStrength, AccentStrength.normal);
    expect(app.s.settings.extra.containsKey(AccentStrength.key), isFalse);
    expect(find.text('Usual'), findsNWidgets(3));
    expect(pal(), usual);
    expect(pal().bg, usual.bg);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
    await tester.pump(const Duration(minutes: 1));
  });
}
