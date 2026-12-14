// 2.14 #24: nothing lost when Android closes the app. Each form keeps what
// was typed when the app goes to the background, and the next launch opens
// it again as it was. (On the emulator: Developer options → Don't keep
// activities.)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/resume.dart';
import 'package:subwayboard/ui/form.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/shell.dart' show reopenLeftForm;
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  late Directory dir;
  File file() => File('${dir.path}/resume.json');
  setUp(() {
    clearQuickDraft();
    dir = Directory.systemTemp.createTempSync('resume');
    resume.use(dir);
  });
  tearDown(() {
    resume.reset();
    dir.deleteSync(recursive: true);
  });

  AppState fresh() => AppState(Alerts(), GoogleAuth())
    ..s.events = []
    ..s.tasks = []
    ..s.settings.notify = false;

  group('ResumeStore', () {
    test('takes what was kept once, and only while fresh', () {
      resume.save('task', {'a': 1});
      final r = resume.take()!;
      expect(r.kind, 'task');
      expect(r.data, {'a': 1});
      expect(resume.take(), isNull, reason: 'read once');
      final now = DateTime.now().millisecondsSinceEpoch;
      resume
        ..clock = (() => now - const Duration(hours: 25).inMilliseconds)
        ..save('task', {'a': 1})
        ..clock = (() => now);
      expect(resume.take(), isNull, reason: 'a day old: not brought back');
    });

    test('a form closing clears only its own kind', () {
      resume.save('txn', {'a': 1});
      resume.clear('task');
      expect(file().existsSync(), isTrue);
      resume.clear('txn');
      expect(file().existsSync(), isFalse);
    });

    test('a broken file is dropped', () {
      file().writeAsStringSync('{not json');
      expect(resume.take(), isNull);
      expect(file().existsSync(), isFalse);
    });
  });

  /// A screen with a button; [open] puts up a form from it.
  Future<void> host(WidgetTester tester, AppState app, void Function(BuildContext) open, {Widget? body}) async {
    await tester.binding.setSurfaceSize(const Size(412, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          builder: (context, w) => PalScope(pal: Pal.dark, child: w!),
          home: Builder(
            builder: (context) => Scaffold(
              body:
                  body ??
                  Center(
                    child: TextButton(onPressed: () => open(context), child: const Text('OPEN')),
                  ),
            ),
          ),
        ),
      ),
    );
    if (body == null) {
      await tester.tap(find.text('OPEN'));
    }
    await tester.pumpAndSettle();
  }

  /// The app goes to the background, then Android closes it: what was kept
  /// on disk is all that's left (no widget is disposed on the way out).
  Future<String> backgroundAndClose(WidgetTester tester, AppState app) async {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(file().existsSync(), isTrue, reason: 'kept as the app went to the background');
    final kept = file().readAsStringSync();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
    file().writeAsStringSync(kept);
    return kept;
  }

  Future<void> done(WidgetTester tester, AppState app) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('the event form comes back with its name, place and line', (tester) async {
    final app = fresh();
    await host(tester, app, (_) {}, body: const EventForm());
    await tester.enterText(find.byType(TextField).first, 'Wind tunnel slot');
    await tester.pump();
    final kept = await backgroundAndClose(tester, app);
    expect((jsonDecode(kept) as Map)['kind'], 'event');

    final app2 = fresh();
    await host(tester, app2, reopenLeftForm);
    expect(app2.tab, 'add');
    expect(app2.toast?.text, 'Picked up where you left off');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app2,
        child: const MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(body: EventForm()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Wind tunnel slot'), findsOneWidget);
    expect(file().existsSync(), isFalse, reason: 'read once');
    await done(tester, app2);
  });

  testWidgets('an empty new event leaves nothing behind', (tester) async {
    final app = fresh();
    await host(tester, app, (_) {}, body: const EventForm());
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(file().existsSync(), isFalse);
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await done(tester, app);
  });

  testWidgets('a task being edited comes back with the edits', (tester) async {
    final app = fresh();
    final t = Task(id: 't1', title: 'Pay rent', cat: app.s.lines.first.id, due: '2026-12-10');
    app.s.tasks = [t];
    await host(tester, app, (c) => openTaskSheet(c, t));
    await tester.enterText(find.widgetWithText(TextField, 'Pay rent'), 'Pay rent and water');
    await tester.pump();
    final kept = await backgroundAndClose(tester, app);
    expect((jsonDecode(kept) as Map)['kind'], 'task');

    final app2 = fresh()..s.tasks = [t.copy()];
    await host(tester, app2, reopenLeftForm);
    expect(find.text('Pay rent and water'), findsOneWidget);
    expect(app2.s.tasks.single.title, 'Pay rent', reason: 'not saved until Save');
    await done(tester, app2);
  });

  testWidgets('closing the task editor forgets the draft', (tester) async {
    final app = fresh();
    await host(tester, app, (c) => openTaskSheet(c, null));
    await tester.enterText(find.byType(TextField).first, 'Call the lab');
    await tester.pump();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(file().existsSync(), isTrue);
    Navigator.of(tester.element(find.text('Call the lab'))).pop();
    await tester.pumpAndSettle();
    expect(file().existsSync(), isFalse, reason: 'closed on purpose: nothing to bring back');
    await done(tester, app);
  });

  testWidgets('a new money entry comes back with its amount and title', (tester) async {
    final app = fresh();
    await host(tester, app, (c) => openTxnSheet(c, null));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '450');
    await tester.enterText(fields.at(1), 'Lab coat');
    await tester.pump();
    final kept = await backgroundAndClose(tester, app);
    expect((jsonDecode(kept) as Map)['kind'], 'txn');

    final app2 = fresh();
    await host(tester, app2, reopenLeftForm);
    expect(find.text('450'), findsOneWidget);
    expect(find.text('Lab coat'), findsOneWidget);
    await done(tester, app2);
  });

  testWidgets('quick add comes back with the line typed', (tester) async {
    final app = fresh();
    await host(tester, app, (c) => openQuickAdd(c, mode: QMode.task));
    await tester.enterText(find.byType(TextField).first, 'submit report fri');
    await tester.pump();
    final kept = await backgroundAndClose(tester, app);
    expect((jsonDecode(kept) as Map)['data'], containsPair('mode', 'task'));

    final app2 = fresh();
    await host(tester, app2, reopenLeftForm);
    expect(find.text('submit report fri'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse, reason: 'brought back with the keyboard down');
    expect(app2.toast, isNull, reason: 'the sheet itself shows it came back');
    await done(tester, app2);
  });

  testWidgets('an edit whose item was deleted is dropped quietly', (tester) async {
    resume.save('txn', {'isNew': false, 'txn': Txn(id: 'gone', title: 'x', cat: 'food', at: 0, amount: 100).toJson()});
    final app = fresh();
    await host(tester, app, reopenLeftForm);
    expect(app.toast, isNull);
    expect(find.text('OPEN'), findsOneWidget);
    await done(tester, app);
  });
}
