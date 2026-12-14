// 2.14 #26: once today's last departure has gone, the board flips to
// "ALL DEPARTED · see you tomorrow". Once a day; reduced motion: no flip.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/all_departed.dart';
import 'package:subwayboard/ui/board.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  setUp(forgetAllDepartedFlip);

  // Wed 25 Nov 2026, 22:00 local.
  final t0 = DateTime(2026, 11, 25, 22).millisecondsSinceEpoch;
  late int Function() realNow;
  setUp(() {
    realNow = nowMs;
    nowMs = () => t0;
  });
  tearDown(() => nowMs = realNow);

  /// The letters showing in the flaps, as one string.
  String flaps(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(find.descendant(of: find.byType(AllDeparted), matching: find.byType(Text))))
      if ((t.data ?? '').length <= 1) t.data!,
  ].join();

  Widget wrap(Widget child, {bool reduce = false}) => MaterialApp(
    builder: (context, w) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: PalScope(pal: Pal.dark, child: w!),
    ),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('the letters turn, then land on ALL DEPARTED', (tester) async {
    await tester.pumpWidget(wrap(const AllDeparted(count: 4)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(flaps(tester), isNot('ALLDEPARTED'), reason: 'still turning');
    await tester.pumpAndSettle();
    expect(flaps(tester), 'ALLDEPARTED');
    expect(find.text('SEE YOU TOMORROW · 4 DEPARTURES TODAY'), findsOneWidget);
  });

  testWidgets('it flips once a day: the second time it is already there', (tester) async {
    await tester.pumpWidget(wrap(const AllDeparted(count: 1)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(wrap(const AllDeparted(count: 1)));
    await tester.pump();
    expect(flaps(tester), 'ALLDEPARTED');
    expect(find.text('SEE YOU TOMORROW · 1 DEPARTURE TODAY'), findsOneWidget);
  });

  testWidgets('with reduced motion there is no flip', (tester) async {
    await tester.pumpWidget(wrap(const AllDeparted(count: 2), reduce: true));
    await tester.pump();
    expect(flaps(tester), 'ALLDEPARTED');
  });

  testWidgets('TalkBack reads it as one line', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(wrap(const AllDeparted(count: 2)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('All departed. See you tomorrow. 2 departures today.'), findsOneWidget);
    handle.dispose();
  });

  group('on the board', () {
    AppState app(List<Event> events) => AppState(Alerts(), GoogleAuth())
      ..s.events = events
      ..s.tasks = []
      ..s.settings.view = 'day'
      ..s.settings.notify = false;

    Event ev(String id, int startH, int endH) {
      final d = DateTime(2026, 11, 25);
      return Event(
        id: id,
        title: 'Event $id',
        cat: 'A',
        start: DateTime(d.year, d.month, d.day, startH).millisecondsSinceEpoch,
        end: DateTime(d.year, d.month, d.day, endH).millisecondsSinceEpoch,
      );
    }

    Future<void> show(WidgetTester tester, AppState a) async {
      a.sel = dstr(t0);
      await tester.binding.setSurfaceSize(const Size(412, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: a, child: wrap(const BoardView())));
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester, AppState a) async {
      a.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    }

    testWidgets('every departure gone: ALL DEPARTED', (tester) async {
      final a = app([ev('1', 9, 10), ev('2', 14, 15), ev('3', 18, 19)]);
      await show(tester, a);
      expect(find.byType(AllDeparted), findsOneWidget);
      expect(find.text('SEE YOU TOMORROW · 3 DEPARTURES TODAY'), findsOneWidget);
      expect(find.text('NO MORE DEPARTURES TODAY'), findsNothing);
      await done(tester, a);
    });

    testWidgets('one still to come: no end-of-day board', (tester) async {
      final a = app([ev('1', 9, 10), ev('2', 23, 24)]);
      await show(tester, a);
      expect(find.byType(AllDeparted), findsNothing);
      await done(tester, a);
    });

    testWidgets('nothing today at all: the quiet line, not ALL DEPARTED', (tester) async {
      final a = app([]);
      await show(tester, a);
      expect(find.byType(AllDeparted), findsNothing);
      expect(find.text('NO MORE DEPARTURES TODAY'), findsOneWidget);
      await done(tester, a);
    });
  });
}
