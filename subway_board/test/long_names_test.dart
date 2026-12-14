// Truncation check for the 2.9 type pass: long English and Tamil names on a
// small phone (360 dp, normal text size) in both themes. Nothing may overflow,
// and where something has to give, it's the name that's cut, never an amount
// or a time.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/money.dart';
import 'package:subwayboard/core/tasks.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/money.dart';
import 'package:subwayboard/ui/quick_add.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';
import 'package:subwayboard/ui/today.dart';

const _en = 'Quarterly Infrastructure Planning Review with the Extended Platform and Reliability Teams';
const _ta = 'காலாண்டு உள்கட்டமைப்பு திட்டமிடல் மதிப்பாய்வு கூட்டம் விரிவாக்கப்பட்ட குழுவுடன்';
const _place = 'Conference Room 4B, Seventh Floor, North Tower, Olympia Tech Park, Guindy, Chennai';

void main() {
  setUp(clearQuickDraft);
  TestWidgetsFlutterBinding.ensureInitialized();

  AppState seed() {
    final now = nowMs();
    final app = AppState(Alerts(), GoogleAuth())
      ..s.events = [
        Event(id: 'live', title: _en, loc: _place, cat: 'A', start: now - 10 * kMin, end: now + 35 * kMin),
        Event(id: 'next', title: _ta, loc: _place, cat: 'B', start: now + 2 * kHour, end: now + 3 * kHour),
        Event(id: 'day', title: _en, cat: 'C', start: sod(now), end: sod(now) + kDay - 1, allDay: true),
      ]
      ..s.tasks = [
        Task(id: 't1', title: _en, cat: 'A', due: todayStr(), star: true, prio: 1),
        Task(id: 't2', title: _ta, cat: 'B', due: todayStr(), amount: 12345600),
      ];
    final m = app.s.money;
    m.accounts.addAll([
      Account(
        id: 'bank',
        name: 'State Bank of India Savings Account (Salary)',
        type: 'bank',
        color: '#38bdf8',
        opening: 98765432,
      ),
      Account(
        id: 'card',
        name: 'கடன் அட்டை — பிரீமியம் பயண வெகுமதிகள்',
        type: 'credit',
        color: '#f87171',
        opening: -1234567,
      ),
    ]);
    m.cats.add(
      MCat(id: 'long', name: 'Restaurants, Cafés and Late-Night Food Deliveries', emoji: '🍔', color: '#ff8a00'),
    );
    m.cats.add(MCat(id: 'ta', name: 'வீட்டு மளிகை மற்றும் காய்கறிகள்', emoji: '🥬', color: '#22c55e'));
    m.txns.addAll([
      Txn(id: 'x1', title: _en, cat: 'long', at: now - kHour, amount: 4567800, acct: 'bank'),
      Txn(id: 'x2', title: _ta, cat: 'ta', at: now - 2 * kHour, amount: 98700, acct: 'card'),
    ]);
    m.budget = 3000000;
    m.defaultAcct = 'bank';
    return app;
  }

  Widget wrap(AppState app, Pal pal, Widget child) => ChangeNotifierProvider.value(
    value: app,
    child: MaterialApp(
      theme: ThemeData(
        brightness: pal.light ? Brightness.light : Brightness.dark,
        scaffoldBackgroundColor: pal.bg,
        fontFamily: 'Inter',
        textTheme: Typo.material(),
      ),
      builder: (context, w) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 800), textScaler: TextScaler.noScaling),
        child: PalScope(pal: pal, child: w!),
      ),
      home: Scaffold(backgroundColor: pal.bg, body: child),
    ),
  );

  // Amounts (₹) and clock times must never be the text that's cut.
  final mustFit = RegExp(r'₹|\b\d{1,2}:\d{2}\b');

  for (final pal in [Pal.dark, Pal.lightPal]) {
    final theme = pal.light ? 'light' : 'dark';
    testWidgets('long names truncate the name, not the numbers ($theme)', (tester) async {
      final app = seed();
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final (name, view) in [
        ('Board', const BoardView()),
        ('Today', const TodayView()),
        ('Tasks', const TasksView()),
        ('Money', const MoneyView()),
      ]) {
        await tester.pumpWidget(wrap(app, pal, view));
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull, reason: '$name ($theme)');
        final cut = <String>[];
        for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
          if (!p.didExceedMaxLines) continue;
          final text = p.text.toPlainText();
          for (final m in mustFit.allMatches(text)) {
            // Past the ellipsis nothing is drawn, so a cut-off time has no
            // box for its last character.
            final last = p.getBoxesForSelection(TextSelection(baseOffset: m.end - 1, extentOffset: m.end));
            if (last.isEmpty || last.last.right > p.size.width + .5) cut.add(text);
          }
        }
        expect(cut, isEmpty, reason: '$name ($theme): an amount or time was cut off');
      }
      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }
}
