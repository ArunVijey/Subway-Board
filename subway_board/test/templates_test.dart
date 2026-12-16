// Quick add templates: reading typed lines, saving a day, dropping a template
// on today, a future or a past day (and past midnight), one UNDO for all of
// it, deleted lines, categories and accounts, rename and delete, saving and
// backups, bad saved data, and the sheets in light and dark.
// Times are local (the tests run in India time, as CI does).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/quick.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/templates.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/theme.dart';

int at(int y, int m, int d, [int h = 0, int min = 0]) => DateTime(y, m, d, h, min).millisecondsSinceEpoch;

/// Wed 16 Dec 2026, 10:00.
final now = at(2026, 12, 16, 10);
const today = '2026-12-16';

const gym = TplItem(kind: TplKind.event, title: 'Gym', time: 18 * 60, dur: 60, line: 'E', lineName: 'Health');
const lunch = TplItem(kind: TplKind.task, title: 'Pack lunch', time: 8 * 60, line: 'D', lineName: 'Personal');
const protein = TplItem(kind: TplKind.spend, title: 'Protein', amount: 12000, mcat: 'food', acct: 'sbi');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late int Function() origNow;
  late AppState app;

  setUp(() {
    origNow = nowMs;
    nowMs = () => now;
    clearQuickDraft();
    app = AppState(Alerts(), GoogleAuth())
      ..s.events = []
      ..s.tasks = [];
    app.s.money
      ..currency = '₹'
      ..accounts = [
        Account(id: 'sbi', name: 'SBI', color: '#1d6cf2'),
        Account(id: 'cash', name: 'Cash', type: 'cash', color: '#22c55e'),
      ]
      ..defaultAcct = 'cash'
      ..txns.clear();
  });
  tearDown(() => nowMs = origNow);

  group('typed lines', () {
    TplItem? read(String line) => templateLine(line, app.s);

    test('a time makes an event, with its length', () {
      final i = read('Gym 6-7pm')!;
      expect(i.kind, TplKind.event);
      expect(i.title, 'Gym');
      expect(i.time, 18 * 60);
      expect(i.dur, 60);
      expect(i.line, 'E');
      expect(i.lineName, 'Health');
    });

    test('a range past midnight keeps its length', () {
      final i = read('Night shift 10pm-2am')!;
      expect(i.time, 22 * 60);
      expect(i.dur, 240);
    });

    test('all day', () {
      final i = read('Trek all day')!;
      expect(i.kind, TplKind.event);
      expect(i.allDay, isTrue);
      expect(i.title, 'Trek');
    });

    test('an amount makes a spend, with a named account', () {
      final i = read('Protein 120 cash')!;
      expect(i.kind, TplKind.spend);
      expect(i.title, 'Protein');
      expect(i.amount, 12000);
      expect(i.acct, 'cash');
    });

    test('neither makes a task', () {
      final i = read('Pack towel')!;
      expect(i.kind, TplKind.task);
      expect(i.title, 'Pack towel');
    });

    test('an event with an amount carries a to-do', () {
      final i = read('Dinner 8pm ₹1200')!;
      expect(i.kind, TplKind.event);
      expect(i.todo, isTrue);
      expect(i.amount, 120000);
    });

    test('prefixes choose the kind', () {
      expect(read('task: Call home 6pm')!.kind, TplKind.task);
      expect(read('task: Call home 6pm')!.time, 18 * 60);
      expect(read('event: Errands')!.kind, TplKind.event);
      expect(read('spend: Metro ₹40')!.kind, TplKind.spend);
    });

    test('nothing to add', () {
      expect(read(''), isNull);
      expect(read('   '), isNull);
      expect(read('spend: Protein'), isNull);
      expect(read('task:'), isNull);
    });
  });

  group('saving a day', () {
    test('events, a linked to-do as one item, tasks and spends', () {
      final start = at(2026, 12, 16, 18);
      app.s.events = [
        Event(id: 'g', title: 'Gym', cat: 'E', start: start, end: start + kHour),
        Event(id: 'd', title: 'Dinner', cat: 'F', start: start + 2 * kHour, end: start + 3 * kHour, task: 'td'),
        Event(id: 'other', title: 'Tomorrow', cat: 'A', start: start + kDay, end: start + kDay + kHour),
        Event(id: 'ad', title: 'Trek', cat: 'D', start: at(2026, 12, 16), end: at(2026, 12, 17), allDay: true),
      ];
      app.s.tasks = [
        Task(id: 'td', title: 'Dinner', cat: 'F', due: today, time: 20 * 60, amount: 120000, mcat: 'food', acct: 'sbi'),
        Task(id: 't', title: 'Pack lunch', cat: 'D', due: today),
        Task(id: 'x', title: 'Someday', cat: 'D'),
      ];
      app.s.money.txns.addAll([
        Txn(id: 'p', title: 'Protein', cat: 'food', at: now, amount: 12000, acct: 'sbi'),
        Txn(id: 'bill', title: 'Rent', cat: 'bills', at: now, amount: 999, task: 'zz'),
        Txn(id: 'pay', title: 'Salary', cat: 'salary', at: now, amount: 999, income: true),
      ]);
      final items = templateItemsOf(app.s, today);
      expect(items.map((i) => (i.kind, i.title)), [
        (TplKind.event, 'Trek'),
        (TplKind.event, 'Gym'),
        (TplKind.event, 'Dinner'),
        (TplKind.task, 'Pack lunch'),
        (TplKind.spend, 'Protein'),
      ]);
      expect(items[0].allDay, isTrue);
      expect(items[1].dur, 60);
      expect(items[2].todo, isTrue);
      expect(items[2].amount, 120000);
      expect(items[4].acct, 'sbi');
    });

    test('a spend left out of budgets stays left out: saved, stored, backed up, applied', () {
      app.s.money.txns.addAll([
        Txn(id: 'out', title: 'Work trip', cat: 'food', at: now, amount: 5000, acct: 'sbi', excluded: true),
        Txn(id: 'in', title: 'Protein', cat: 'food', at: now, amount: 12000, acct: 'sbi'),
      ]);
      app.addTemplate('Day', templateItemsOf(app.s, today));
      app.s = normalize((jsonDecode(app.backupJson()) as Map)['state'] as Map<String, Object?>);
      app.s.money.txns.clear();
      app.applyTemplateItems('Day', app.templates.single.items, '2026-12-17');
      expect({for (final x in app.s.money.txns) x.title: x.excluded}, {'Work trip': true, 'Protein': false});
      // Stored before the flag existed: counts, as it always did.
      expect(TplItem.fromJson({'kind': 'spend', 'title': 'Old', 'amount': 100})!.excluded, isFalse);
    });

    test('a repeating event counts on a day it lands on', () {
      final start = at(2026, 12, 2, 7);
      app.s.events = [
        Event(id: 'r', title: 'Run', cat: 'E', start: start, end: start + kHour, repeat: Repeat('weekly')),
      ];
      expect(templateItemsOf(app.s, today).single.time, 7 * 60);
      expect(templateItemsOf(app.s, '2026-12-17'), isEmpty);
    });
  });

  group('using one', () {
    test('today: an event, a task and a spend logged now', () {
      app.applyTemplateItems('Gym day', [gym, lunch, protein], today);
      final ev = app.s.events.single;
      expect(ev.start, at(2026, 12, 16, 18));
      expect(ev.end, at(2026, 12, 16, 19));
      expect(ev.cat, 'E');
      final t = app.s.tasks.single;
      expect(t.due, today);
      expect(t.time, 8 * 60);
      final x = app.s.money.txns.single;
      expect(x.at, now);
      expect(x.amount, 12000);
      expect(x.cat, 'food');
      expect(x.acct, 'sbi');
    });

    test('a future day and a past day', () {
      app.applyTemplateItems('Gym day', [gym, protein], '2027-01-05');
      expect(app.s.events.single.start, at(2027, 1, 5, 18));
      expect(app.s.money.txns.single.at, at(2027, 1, 5, 13));
      app.applyTemplateItems('Gym day', [lunch], '2026-12-01');
      expect(app.s.tasks.single.due, '2026-12-01');
    });

    test('an event across midnight ends the next day', () {
      const night = TplItem(kind: TplKind.event, title: 'Night shift', time: 22 * 60, dur: 240, line: 'A');
      app.applyTemplateItems('Shift', [night], '2026-12-31');
      expect(app.s.events.single.start, at(2026, 12, 31, 22));
      expect(app.s.events.single.end, at(2027, 1, 1, 2));
    });

    test('an all-day event covers whole days', () {
      const trek = TplItem(kind: TplKind.event, title: 'Trek', days: 2, line: 'D');
      app.applyTemplateItems('Trek', [trek], today);
      final e = app.s.events.single;
      expect(e.allDay, isTrue);
      expect(e.start, at(2026, 12, 16));
      expect(e.end, at(2026, 12, 18));
    });

    test('a to-do comes linked to its event, with its bill', () {
      const dinner = TplItem(kind: TplKind.event, title: 'Dinner', time: 20 * 60, todo: true, amount: 120000);
      app.applyTemplateItems('Out', [dinner], today);
      final t = app.s.tasks.single;
      expect(app.s.events.single.task, t.id);
      expect(t.amount, 120000);
      expect(app.s.money.txns, isEmpty);
    });

    test('one UNDO takes all of it off, and nothing else', () {
      app.s.tasks = [Task(id: 'mine', title: 'Already here', cat: 'A')];
      app.applyTemplateItems('Gym day', [gym, lunch, protein], today);
      expect(app.toast?.action?.label, 'UNDO');
      app.runToastAction();
      expect(app.s.events, isEmpty);
      expect(app.s.tasks.map((t) => t.id), ['mine']);
      expect(app.s.money.txns, isEmpty);
    });

    test('nothing chosen: nothing happens', () {
      app.applyTemplateItems('Gym day', const [], today);
      expect(app.toast, isNull);
    });
  });

  group('fallbacks', () {
    test('a deleted line: the one with its name, else the default', () {
      app.s.lines = [
        Line(id: 'A', name: 'Work', color: '#1d6cf2', kw: ''),
        Line(id: 'G', name: 'Health', color: '#1d6cf2', kw: ''),
      ];
      expect(templateLineId(gym, app.s), 'G');
      expect(templateLineId(lunch, app.s), 'A');
    });

    test('a reused letter goes to the line with the saved name', () {
      app.s.lines = [
        Line(id: 'E', name: 'Travel', color: '#1d6cf2', kw: ''),
        Line(id: 'G', name: 'Health', color: '#1d6cf2', kw: ''),
      ];
      expect(templateLineId(gym, app.s), 'G');
    });

    test('a deleted account: a live one', () {
      app.s.money.accounts.removeWhere((a) => a.id == 'sbi');
      app.applyTemplateItems('x', [protein], today);
      expect(app.s.money.txns.single.acct, 'cash');
    });

    test('an archived account is not used', () {
      app.s.money.accounts.first.archived = true;
      app.applyTemplateItems('x', [protein], today);
      expect(app.s.money.txns.single.acct, isNot('sbi'));
    });

    test('a deleted category: one that exists', () {
      const odd = TplItem(kind: TplKind.spend, title: 'Zzz', amount: 500, mcat: 'gone');
      app.applyTemplateItems('x', [odd], today);
      final cat = app.s.money.txns.single.cat;
      expect(app.s.money.cats.any((c) => c.id == cat && !c.income), isTrue);
    });

    test('a bill’s deleted account is left to the default', () {
      const bill = TplItem(kind: TplKind.task, title: 'Fee', amount: 500, mcat: 'gone', acct: 'gone');
      app.applyTemplateItems('x', [bill], today);
      expect(app.s.tasks.single.acct, '');
      expect(app.s.money.cats.any((c) => c.id == app.s.tasks.single.mcat), isTrue);
    });
  });

  group('managing and saving', () {
    test('rename, and delete with UNDO back in the same place', () {
      expect(app.addTemplate('  Gym   day ', [gym]), isTrue);
      expect(app.addTemplate('Office', [lunch]), isTrue);
      final id = app.templates.first.id;
      expect(app.templates.first.name, 'Gym day');
      app.renameTemplate(id, 'Leg day');
      expect(app.templates.first.name, 'Leg day');
      app.renameTemplate(id, '   ');
      expect(app.templates.first.name, 'Leg day');
      app.deleteTemplate(id);
      expect(app.templates.map((t) => t.name), ['Office']);
      app.runToastAction();
      expect(app.templates.map((t) => t.name), ['Leg day', 'Office']);
    });

    test('no name or no items: not saved', () {
      expect(app.addTemplate(' ', [gym]), isFalse);
      expect(app.addTemplate('Empty', const []), isFalse);
      expect(app.s.settings.extra.containsKey(kTemplatesKey), isFalse);
    });

    test('bounded: templates and items', () {
      expect(app.addTemplate('Big', List.filled(kMaxTemplateItems + 5, gym)), isTrue);
      expect(app.templates.single.items, hasLength(kMaxTemplateItems));
      for (var i = 1; i < kMaxTemplates; i++) {
        expect(app.addTemplate('T$i', [gym]), isTrue);
      }
      expect(app.addTemplate('One more', [gym]), isFalse);
      expect(app.templates, hasLength(kMaxTemplates));
    });

    test('deleting the last one removes the key', () {
      app.addTemplate('Gym day', [gym]);
      app.deleteTemplate(app.templates.single.id);
      expect(app.s.settings.extra.containsKey(kTemplatesKey), isFalse);
    });

    test('persists through the saved data', () {
      app.addTemplate('Gym day', [gym, lunch, protein]);
      final back = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, Object?>);
      final t = templatesFrom(back.settings.extra[kTemplatesKey]).single;
      expect(t.name, 'Gym day');
      expect(t.items.map((i) => i.toJson()), [gym, lunch, protein].map((i) => i.toJson()));
    });

    test('a backup carries them', () {
      app.addTemplate('Gym day', [gym, protein]);
      final (state, _) = app.readBackup(app.backupJson())!;
      final back = normalize(state);
      expect(templatesFrom(back.settings.extra[kTemplatesKey]).single.items, hasLength(2));
    });
  });

  group('bad saved data', () {
    for (final raw in <Object?>[null, 'text', 7, <String, Object?>{}, true]) {
      test('not a list: $raw', () => expect(templatesFrom(raw), isEmpty));
    }

    test('bad templates and items are left out, good ones kept', () {
      final list = templatesFrom([
        null,
        'x',
        {'id': 'a', 'name': 'No items'},
        {'id': 'b', 'name': 5, 'items': <Object?>[]},
        {
          'id': 'c',
          'name': 'Mixed',
          'items': [
            null,
            {'kind': 'nope', 'title': 'x'},
            {'kind': 'task'},
            {'kind': 'spend', 'title': 'no amount'},
            {'kind': 'event', 'title': 'Odd', 'time': 99999, 'dur': -4, 'days': 'x', 'line': 3},
            {'kind': 'spend', 'title': 'NaN', 'amount': double.nan},
            {'kind': 'task', 'title': 'Fine'},
          ],
        },
        {
          'id': 'c',
          'name': 'Same id',
          'items': [
            {'kind': 'task', 'title': 'x'},
          ],
        },
      ]);
      expect(list.single.name, 'Mixed');
      expect(list.single.items.map((i) => i.title), ['Odd', 'Fine']);
      final odd = list.single.items.first;
      expect((odd.time, odd.dur, odd.days, odd.line), (null, 1, 1, ''));
    });

    test('the store reads a broken key as no templates', () {
      app.s.settings.extra[kTemplatesKey] = {'oops': 1};
      expect(app.templates, isEmpty);
      expect(app.addTemplate('Gym day', [gym]), isTrue);
      expect(app.templates, hasLength(1));
    });
  });

  group('sheets', () {
    Future<void> pump(WidgetTester tester, Pal pal, {double scale = 1, bool reduce = false}) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(412, 915);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale), disableAnimations: reduce),
              child: PalScope(pal: pal, child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => unawaited(openQuickAdd(context, mode: QMode.task)),
                    child: const Text('+'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('+'));
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> list(WidgetTester tester) => tap(tester, find.text('Templates'));

    for (final (name, pal) in [('light', Pal.lightPal), ('dark', Pal.dark)]) {
      testWidgets('use one today: preview, untick one, add, UNDO ($name)', (tester) async {
        app.addTemplate('Gym day', [gym, lunch, protein]);
        await pump(tester, pal);
        await list(tester);
        expect(find.text('3 items'), findsOneWidget);
        await tap(tester, find.text('Gym day'));
        expect(find.text('ADD 3 ITEMS'), findsOneWidget);
        expect(find.text('Spend · ₹120 · Food · SBI'), findsOneWidget);
        await tap(tester, find.text('Pack lunch'));
        await tap(tester, find.text('ADD 2 ITEMS'));
        expect(app.s.events.single.title, 'Gym');
        expect(app.s.tasks, isEmpty);
        expect(app.s.money.txns, hasLength(1));
        app.runToastAction();
        expect(app.s.events, isEmpty);
        expect(app.s.money.txns, isEmpty);
        await done(tester);
      });

      testWidgets('a future day starts with spends unticked ($name)', (tester) async {
        app.addTemplate('Gym day', [gym, protein]);
        await pump(tester, pal);
        await list(tester);
        await tap(tester, find.text('Gym day'));
        await tap(tester, find.text('Tomorrow'));
        expect(find.textContaining('spends start unticked'), findsOneWidget);
        expect(find.text('ADD 1 ITEM'), findsOneWidget);
        await tap(tester, find.text('Protein'));
        expect(find.text('ADD 2 ITEMS'), findsOneWidget);
        await tap(tester, find.text('Today'));
        expect(find.textContaining('spends start unticked'), findsNothing);
        await done(tester);
      });
    }

    testWidgets('the chip leaves once something is typed', (tester) async {
      await pump(tester, Pal.dark);
      expect(find.text('Templates'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Lunch');
      await tester.pumpAndSettle();
      expect(find.text('Templates'), findsNothing);
      await done(tester);
    });

    testWidgets('type a new one: each line shows how it was read', (tester) async {
      await pump(tester, Pal.lightPal);
      await list(tester);
      await tap(tester, find.text('TYPE A NEW TEMPLATE'));
      await tester.enterText(find.byType(TextField).at(0), 'Gym day');
      await tester.enterText(find.byType(TextField).at(1), 'Gym 6-7pm\nProtein 120\nPack towel\nspend: nothing');
      await tester.pumpAndSettle();
      expect(find.text('Can’t read this line · it’s left out'), findsOneWidget);
      await tap(tester, find.text('SAVE TEMPLATE'));
      final t = app.templates.single;
      expect(t.name, 'Gym day');
      expect(t.items.map((i) => i.kind), [TplKind.event, TplKind.spend, TplKind.task]);
      await done(tester);
    });

    testWidgets('save a day: pick which items', (tester) async {
      app.s.tasks = [
        Task(id: 'a', title: 'Pack lunch', cat: 'D', due: today),
        Task(id: 'b', title: 'Call bank', cat: 'D', due: today),
      ];
      await pump(tester, Pal.dark);
      await list(tester);
      await tap(tester, find.text('SAVE A DAY AS A TEMPLATE'));
      await tester.enterText(find.byType(TextField).first, 'Office');
      await tap(tester, find.text('Call bank'));
      await tap(tester, find.text('SAVE TEMPLATE'));
      expect(app.templates.single.items.map((i) => i.title), ['Pack lunch']);
      await done(tester);
    });

    testWidgets('rename, then delete with UNDO', (tester) async {
      app.addTemplate('Gym day', [gym]);
      await pump(tester, Pal.lightPal);
      await list(tester);
      await tap(tester, find.byIcon(Icons.more_vert_rounded));
      await tap(tester, find.text('Rename'));
      await tester.enterText(find.byType(TextField).last, 'Leg day');
      await tap(tester, find.text('SAVE'));
      expect(app.templates.single.name, 'Leg day');
      expect(find.text('Leg day'), findsOneWidget);
      await tap(tester, find.byIcon(Icons.more_vert_rounded));
      await tap(tester, find.text('Delete'));
      expect(app.templates, isEmpty);
      app.runToastAction();
      expect(app.templates.single.name, 'Leg day');
      await done(tester);
    });

    testWidgets('amounts hide with net worth', (tester) async {
      app.addTemplate('Gym day', [protein]);
      app.s.settings.hideNet = true;
      await pump(tester, Pal.dark);
      await list(tester);
      await tap(tester, find.text('Gym day'));
      expect(find.textContaining('₹120'), findsNothing);
      expect(find.textContaining('••••••'), findsOneWidget);
      await done(tester);
    });

    testWidgets('TalkBack: an item is one checkbox saying what it is', (tester) async {
      final handle = tester.ensureSemantics();
      app.addTemplate('Gym day', [protein]);
      await pump(tester, Pal.lightPal);
      await list(tester);
      expect(find.bySemanticsLabel('Use Gym day, 1 item'), findsOneWidget);
      await tap(tester, find.text('Gym day'));
      final node = tester.getSemantics(find.bySemanticsLabel('Protein, Spend · ₹120 · Food · SBI'));
      expect(node, isSemantics(hasCheckedState: true, isChecked: true, hasTapAction: true));
      handle.dispose();
      await done(tester);
    });

    testWidgets('large text and reduced motion lay out', (tester) async {
      app.addTemplate('Gym day', [gym, lunch, protein]);
      await pump(tester, Pal.dark, scale: 2, reduce: true);
      await list(tester);
      await tap(tester, find.text('Gym day'));
      expect(find.text('ADD 3 ITEMS'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await done(tester);
    });
  });
}
