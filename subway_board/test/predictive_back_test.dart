// 2.14 #25: Android's predictive back gesture runs each page's own
// transition backwards under the finger; letting go commits or cancels.
// Every page route the app pushes is covered.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/lines.dart';
import 'package:subwayboard/ui/money_pages.dart';
import 'package:subwayboard/ui/search.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/settings_look.dart';
import 'package:subwayboard/ui/theme.dart';

Future<void> _gesture(WidgetTester tester, String method, [Map<String, Object?>? args]) async {
  final msg = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/backgesture', msg, (_) {});
}

Future<void> _start(WidgetTester tester) => _gesture(tester, 'startBackGesture', {
  'touchOffset': [5.0, 300.0],
  'progress': 0.0,
  'swipeEdge': 0,
});

Future<void> _drag(WidgetTester tester, double progress) => _gesture(tester, 'updateBackGestureProgress', {
  'x': 5 + 300 * progress,
  'y': 300.0,
  'progress': progress,
  'swipeEdge': 0,
});

void main() {
  late AppState app;
  setUp(() {
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..s.settings.notify = false;
  });

  Future<void> host(WidgetTester tester, void Function(BuildContext) open) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: Pal.dark, child: w!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(onPressed: () => open(context), child: const Text('HOME')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('HOME'));
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  /// The page is up; a drag halfway shows home under it, letting go cancels
  /// (page stays), and a second drag that's let go commits (page gone).
  /// [slide]: the way the page slides in (null: it fades). Halfway through the
  /// gesture it has moved half the screen: it follows the finger one to one,
  /// not along its ease-out curve.
  Future<void> scrub(WidgetTester tester, Finder page, {Offset? slide = const Offset(1, 0)}) async {
    expect(page, findsWidgets);
    final rest = tester.getTopLeft(page.first);
    expect(find.text('HOME'), findsNothing, reason: 'the page covers home');

    await _start(tester);
    await _drag(tester, .5);
    await tester.pump();
    expect(find.text('HOME'), findsOneWidget, reason: 'home shows through mid-gesture');
    final route = ModalRoute.of(tester.element(page.first))!;
    expect(route.animation!.value, closeTo(.5, .01), reason: 'the transition follows the finger');
    if (slide != null) {
      final moved = tester.getTopLeft(page.first) - rest;
      expect(moved.dx, closeTo(slide.dx * 412 / 2, 4), reason: 'halfway across');
      expect(moved.dy, closeTo(slide.dy * 915 / 2, 4), reason: 'halfway down');
    }

    await _gesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(page, findsWidgets, reason: 'cancelled: the page stays');
    expect(find.text('HOME'), findsNothing);

    await _start(tester);
    await _drag(tester, .6);
    await tester.pump();
    await _gesture(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(page, findsNothing, reason: 'committed: the page is gone');
    expect(find.text('HOME'), findsOneWidget);
  }

  testWidgets('Settings', (tester) async {
    await host(tester, openSettings);
    await scrub(tester, find.byType(SettingsPage), slide: const Offset(0, 1));
    await done(tester);
  });

  testWidgets('a Settings page', (tester) async {
    await host(tester, openLookSettings);
    await scrub(tester, find.byType(LookSettingsPage));
    await done(tester);
  });

  testWidgets('Search', (tester) async {
    await host(tester, openSearch);
    await scrub(tester, find.byType(SearchPage), slide: null);
    await done(tester);
  });

  testWidgets('Lines', (tester) async {
    await host(tester, openLinesPage);
    await scrub(tester, find.byType(LinesView));
    await done(tester);
  });

  testWidgets('a Money page', (tester) async {
    await host(tester, openSectionsPage);
    await scrub(tester, find.byType(SectionsPage), slide: const Offset(0, 1));
    await done(tester);
  });

  testWidgets('a back button press still just goes back', (tester) async {
    await host(tester, openLookSettings);
    await _gesture(tester, 'startBackGesture', {'touchOffset': null, 'progress': 0.0, 'swipeEdge': 0});
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LookSettingsPage), findsNothing);
    await done(tester);
  });
}
