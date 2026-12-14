// 2.11 #10: first-use hints. One quiet line where a hidden gesture applies,
// until the gesture is used or the hint is closed; never again after that.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/first_hint.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Wed 25 Nov 2026, 10:00 local.
  final t0 = DateTime(2026, 11, 25, 10).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  AppState fresh({List<Task>? tasks}) => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = tasks ?? [Task(id: 'milk', title: 'Buy milk', cat: 'A', due: '2026-11-25')]
    ..sel = '2026-11-25';

  group('the store', () {
    test('seen once, saved, and reset', () {
      final app = fresh();
      expect(app.hintSeen('swipeTask'), isFalse);
      expect(app.s.settings.extra.containsKey('hints'), isFalse, reason: 'nothing in the file until used');
      app.seeHint('swipeTask');
      app.seeHint('swipeTask');
      expect(app.s.settings.extra['hints'], ['swipeTask'], reason: 'once');
      app.seeHint('swipeDay');
      final json = jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>;
      final back = normalize(json).settings.extra['hints']! as List;
      expect(back, ['swipeTask', 'swipeDay']);
      app.resetHints();
      expect(app.hintSeen('swipeTask'), isFalse);
      expect(app.s.settings.extra.containsKey('hints'), isFalse);
      app.dispose();
    });
  });

  group('on screen', () {
    Future<void> pump(WidgetTester tester, AppState app, Widget view) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: PalScope(
              pal: Pal.dark,
              child: Scaffold(body: view),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
    }

    Future<void> done(WidgetTester tester, AppState app) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    final swipeTip = find.text(Hint.swipeTask.text);

    testWidgets('Today: under the to-dos until closed, then never again', (tester) async {
      final app = fresh();
      await pump(tester, app, const TodayView());
      expect(swipeTip, findsOneWidget);
      await tester.tap(find.byTooltip('Close tip'));
      await tester.pump(const Duration(seconds: 1));
      expect(swipeTip, findsNothing);
      expect(app.hintSeen(Hint.swipeTask.id), isTrue);
      await done(tester, app);

      final again = fresh()..s.settings.extra['hints'] = ['swipeTask'];
      await pump(tester, again, const TodayView());
      expect(swipeTip, findsNothing, reason: 'seen in an earlier session');
      await done(tester, again);
    });

    testWidgets('no tasks, no task tip', (tester) async {
      final app = fresh(tasks: []);
      await pump(tester, app, const TodayView());
      expect(swipeTip, findsNothing);
      await done(tester, app);
    });

    testWidgets('swiping a task is using it: the tip goes', (tester) async {
      // The swipe waits for its haptic, which the test binding never answers.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      final app = fresh(
        tasks: [
          Task(id: 'milk', title: 'Buy milk', cat: 'A', due: '2026-11-25'),
          Task(id: 'hw', title: 'Submit HW', cat: 'A', due: '2026-11-25'),
        ],
      );
      await pump(tester, app, const TasksView());
      expect(swipeTip, findsOneWidget);
      await tester.drag(find.text('Buy milk'), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(app.hintSeen(Hint.swipeTask.id), isTrue);
      expect(swipeTip, findsNothing);
      await done(tester, app);
    });

    testWidgets('Today: swiping the day is using the day tip', (tester) async {
      final app = fresh();
      await pump(tester, app, const TodayView());
      await tester.flingFrom(const Offset(380, 900), const Offset(-250, 0), 1500);
      await tester.pumpAndSettle();
      expect(app.sel, '2026-11-26');
      expect(app.hintSeen(Hint.swipeDay.id), isTrue);
      await done(tester, app);
    });
  });
}
