// 2.14 #27: what TalkBack and Switch Access need, checked on every main
// sheet and page with Flutter's own guidelines: each tappable thing is at
// least 48 x 48 dp and has a name to read out. (The hands-on run with
// TalkBack on the emulator is in docs/2.14/A11Y-CHECKLIST.md.)
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/form.dart';
import 'package:subwayboard/ui/form_rows.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/search.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/widgets.dart';

void main() {
  late AppState app;
  setUp(() {
    clearQuickDraft();
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = []
      ..s.settings.notify = false;
  });

  Future<void> host(WidgetTester tester, void Function(BuildContext) open, {Widget? body}) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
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
    if (body == null) await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
  }

  Future<void> check(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  }

  Future<void> done(WidgetTester tester) async {
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  for (final mode in QMode.values) {
    testWidgets('quick add: ${mode.name}', (tester) async {
      final h = tester.ensureSemantics();
      await host(tester, (c) => openQuickAdd(c, mode: mode));
      await check(tester);
      h.dispose();
      await done(tester);
    });
  }

  testWidgets('a money entry', (tester) async {
    final h = tester.ensureSemantics();
    await host(tester, (c) => openTxnSheet(c, null));
    await check(tester);
    h.dispose();
    await done(tester);
  });

  testWidgets('a task', (tester) async {
    final h = tester.ensureSemantics();
    final t = Task(id: 't1', title: 'Pay rent', cat: app.s.lines.first.id, due: '2026-12-10');
    app.s.tasks = [t];
    await host(tester, (c) => openTaskSheet(c, t));
    await check(tester);
    h.dispose();
    await done(tester);
  });

  testWidgets('the event form', (tester) async {
    final h = tester.ensureSemantics();
    await host(tester, (_) {}, body: const EventForm());
    await check(tester);
    h.dispose();
    await done(tester);
  });

  testWidgets('search', (tester) async {
    final h = tester.ensureSemantics();
    await host(tester, openSearch);
    await check(tester);
    h.dispose();
    await done(tester);
  });

  testWidgets('settings', (tester) async {
    final h = tester.ensureSemantics();
    await host(tester, openSettings);
    await check(tester);
    h.dispose();
    await done(tester);
  });

  testWidgets('a switch in a form row is read with its row and flips from there', (tester) async {
    final h = tester.ensureSemantics();
    var on = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Scaffold(
            body: StatefulBuilder(
              builder: (context, set) => FormRow(
                'Leave out of budgets',
                PillSwitch(value: on, onChanged: (v) => set(() => on = v)),
                controlFlex: null,
              ),
            ),
          ),
        ),
      ),
    );
    final node = tester.getSemantics(find.byType(FormRow));
    expect(node.label, 'Leave out of budgets');
    expect(node.flagsCollection.isToggled.toBoolOrNull(), isFalse);
    tester.semantics.tap(find.semantics.byLabel('Leave out of budgets'));
    await tester.pump();
    expect(on, isTrue);
    h.dispose();
  });
}
