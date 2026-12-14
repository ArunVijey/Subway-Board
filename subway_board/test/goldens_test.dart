// Screenshot (golden) tests for the pieces seen most: suggestion chips,
// board rows, task rows and quick add, in light and dark, with the app's
// own fonts (2.10 audit #29). A change that moves a pixel fails here; when
// it's on purpose, update them:
//   flutter test --update-goldens test/goldens_test.dart
// and look at the new pictures in test/goldens/ before committing.
//
// Windows only: text is drawn a little differently on the Linux CI runner,
// so the pictures from this PC wouldn't match there.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/suggest_chip.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';

final _skip = !Platform.isWindows;

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(rootBundle.load(f));
    }
    await l.load();
  }

  await load('BarlowCondensed', [
    'assets/fonts/BarlowCondensed-Bold.ttf',
    'assets/fonts/BarlowCondensed-ExtraBold.ttf',
  ]);
  await load('Inter', ['assets/fonts/Inter.ttf']);
  await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
}

void main() {
  setUpAll(_loadFonts);

  // Wed 2 Dec 2026, 10:20.
  final t0 = DateTime(2026, 12, 2, 10, 20).millisecondsSinceEpoch;
  late int Function() realNow;
  late AppState app;
  setUp(() {
    clearQuickDraft();
    realNow = nowMs;
    nowMs = () => t0;
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..s.settings.notify = false;
  });
  tearDown(() => nowMs = realNow);

  Future<void> done(WidgetTester tester) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  /// [child] on the page colour of [pal], [size] logical pixels, reduced
  /// motion so nothing is caught mid-animation.
  Future<void> scene(WidgetTester tester, Pal pal, Size size, Widget child) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, w) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: PalScope(pal: pal, child: w!),
          ),
          home: Scaffold(
            backgroundColor: pal.board,
            body: RepaintBoundary(
              key: const ValueKey('shot'),
              // The page colour inside the picture, or it's transparent there.
              child: ColoredBox(color: pal.board, child: child),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Event ev(String id, String title, int h, int m, int mins, String cat) {
    final s = DateTime(2026, 12, 2, h, m).millisecondsSinceEpoch;
    return Event(id: id, title: title, cat: cat, start: s, end: s + mins * 60000, loc: 'Lab 3');
  }

  for (final (name, pal) in [('light', Pal.lightPal), ('dark', Pal.dark)]) {
    testWidgets('chips, $name', skip: _skip, (tester) async {
      await scene(
        tester,
        pal,
        const Size(412, 200),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SuggestChip(text: 'Log as spend · ₹180', semantics: 'Log as spend', onTap: () {}),
              SuggestChip(text: 'Make it a bill', semantics: 'Make it a bill', icon: Icons.receipt_long, onTap: () {}),
              SuggestChip(text: 'Tomorrow', semantics: 'Tomorrow', dense: true, onTap: () {}),
            ],
          ),
        ),
      );
      await expectLater(find.byKey(const ValueKey('shot')), matchesGoldenFile('goldens/chips-$name.png'));
      await done(tester);
    });

    testWidgets('board rows, $name', skip: _skip, (tester) async {
      final lines = app.s.lines;
      final day0 = DateTime(2026, 12, 2).millisecondsSinceEpoch;
      final live = ev('1', 'Wind tunnel slot', 10, 0, 60, lines[0].id);
      final next = ev('2', 'Structures lecture', 11, 30, 90, lines[1].id);
      final gone = ev('3', 'Gym', 7, 0, 45, lines[2].id);
      app.s.events = [live, next, gone];
      await scene(
        tester,
        pal,
        const Size(412, 400),
        Column(
          children: [
            BoardRow(ev: live, day0: day0, isToday: true, primaryLive: true, next: false, onTap: () {}),
            BoardRow(ev: next, day0: day0, isToday: true, primaryLive: false, next: true, onTap: () {}),
            BoardRow(ev: gone, day0: day0, isToday: true, done: true, primaryLive: false, next: false, onTap: () {}),
          ],
        ),
      );
      await expectLater(find.byKey(const ValueKey('shot')), matchesGoldenFile('goldens/board-rows-$name.png'));
      await done(tester);
    });

    testWidgets('task rows, $name', skip: _skip, (tester) async {
      final cat = app.s.lines.first.id;
      final tasks = [
        Task(id: 'a', title: 'Submit HW', cat: cat, due: '2026-12-02', time: 17 * 60),
        Task(id: 'b', title: 'Pay rent', cat: cat, due: '2026-12-01', amount: 1500000, repeat: 'monthly', star: true),
        Task(id: 'c', title: 'Read NACA report', cat: app.s.lines[1].id, due: '2026-12-04', prio: 2),
      ];
      app.s.tasks = tasks;
      await scene(tester, pal, const Size(412, 260), Column(children: [for (final t in tasks) TaskRow(task: t)]));
      await expectLater(find.byKey(const ValueKey('shot')), matchesGoldenFile('goldens/task-rows-$name.png'));
      await done(tester);
    });

    testWidgets('quick add, $name', skip: _skip, (tester) async {
      await scene(
        tester,
        pal,
        const Size(412, 915),
        Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => openQuickAdd(context, mode: QMode.task),
              child: const Text('+'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('+'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Laptop service fri 3pm 3700');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/quick-add-$name.png'));
      await done(tester);
    });
  }
}
