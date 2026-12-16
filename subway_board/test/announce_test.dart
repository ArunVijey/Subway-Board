import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/announce.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';

class _FakeAlerts extends Alerts {
  List<Alert> last = const [];

  @override
  Future<void> init() async {}

  @override
  Future<bool> enabled() async => true;

  @override
  Future<void> schedule(List<Alert> alerts, {required bool sound}) async => last = List.of(alerts);

  @override
  Future<void> cancelAll() async => last = const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Sat 21 Nov 2026, 11:00 local.
  final t0 = DateTime(2026, 11, 21, 11).millisecondsSinceEpoch;
  final at18 = DateTime(2026, 11, 21, 18).millisecondsSinceEpoch;
  final realNow = nowMs;
  setUp(() => nowMs = () => t0);
  tearDown(() => nowMs = realNow);

  final lines = defaultLines();
  Line lineOf(String id) => lines.firstWhere((l) => l.id == id, orElse: () => lines.first);

  Event gym({String id = 'g', int? start, String cat = 'E', bool allDay = false, int? remind, Repeat? repeat}) => Event(
    id: id,
    title: 'Gym',
    loc: 'Iron Hall',
    cat: cat,
    start: start ?? at18,
    end: (start ?? at18) + kHour,
    allDay: allDay,
    remind: remind,
    repeat: repeat,
  );

  List<Announcement> run(
    List<Event> evs, {
    int lead = 10,
    Set<String> muted = const {},
    bool private = false,
    bool use24h = false,
  }) => announcements(evs, now: t0, lead: lead, muted: muted, private: private, use24h: use24h, lineOf: lineOf);

  group('announcements()', () {
    test('departure-board text, lead time and line colour', () {
      final a = run([gym()]).single;
      expect(a.at, at18 - 10 * kMin);
      expect(a.title, 'GYM · departs in 10 min');
      expect(a.body, 'Line Health · 6:00 PM · Iron Hall');
      expect(a.color, 0xFF22c55e);
      for (final lead in kAnnounceLeads) {
        final x = run([gym()], lead: lead).single;
        expect(x.at, at18 - lead * kMin);
        expect(x.title, 'GYM · departs in $lead min');
      }
    });

    test('24-hour clock', () {
      expect(run([gym()], use24h: true).single.body, 'Line Health · 18:00 · Iron Hall');
    });

    test('App lock privacy: line and time only, no title or place', () {
      final a = run([gym()], private: true).single;
      expect(a.title, 'Line Health · departs in 10 min');
      expect(a.body, '6:00 PM');
      expect('${a.title} ${a.body}', isNot(contains('Gym')));
      expect('${a.title} ${a.body}', isNot(contains('Iron')));
    });

    test('skips all-day, started, too-soon, muted and "No alerts" events', () {
      expect(run([gym(allDay: true)]), isEmpty);
      expect(run([gym(start: t0 - kMin)]), isEmpty); // already started
      expect(run([gym(start: t0 + 5 * kMin)]), isEmpty); // inside the lead time
      expect(run([gym(start: t0 + 10 * kMin)]), isEmpty); // announcement would be now
      expect(run([gym(start: t0 + 11 * kMin)]), hasLength(1));
      expect(run([gym()], muted: {'E'}), isEmpty);
      expect(run([gym(cat: 'A')], muted: {'E'}), hasLength(1));
      expect(run([gym(remind: -1)]), isEmpty);
      expect(run([gym(remind: 0)]), hasLength(1));
    });

    test('each occurrence of a repeating event gets its own', () {
      final data = AppData()..events = [gym(repeat: Repeat('daily'))];
      final occ = occurrences(data, t0, t0 + 3 * kDay);
      final list = run(occ);
      expect(list.map((a) => a.at), [for (var i = 0; i < 3; i++) addDays(at18, i) - 10 * kMin]);
      expect(list.map((a) => a.occ).toSet(), hasLength(3));
    });
  });

  group('settings', () {
    test('defaults: off, 10 minutes, nothing muted, nothing saved', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      final p = app.calendarPrefs;
      expect(p.announce, isFalse);
      expect(p.announceLead, 10);
      expect(p.announceMuted, isEmpty);
      expect(app.s.settings.toJson().keys.where((k) => k.startsWith('announce')), isEmpty);
      app.dispose();
    });

    test('bad saved values fall back to defaults', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      app.s.settings.extra.addAll({kAnnounceKey: 'yes', kAnnounceLeadKey: 7, kAnnounceMuteKey: 'E'});
      expect(app.calendarPrefs.announce, isFalse);
      expect(app.calendarPrefs.announceLead, 10);
      expect(app.calendarPrefs.announceMuted, isEmpty);
      app.dispose();
    });

    test('survive a backup round trip; defaults remove their keys', () {
      final app = AppState(_FakeAlerts(), GoogleAuth());
      app.calendarPrefs
        ..setAnnounce(true)
        ..setAnnounceLead(30)
        ..setAnnounceMuted('E', true)
        ..setAnnounceMuted('A', true);
      final back = AppState(_FakeAlerts(), GoogleAuth())
        ..s = normalize(jsonDecode(jsonEncode(app.s.toJson())) as Map<String, dynamic>);
      expect(back.calendarPrefs.announce, isTrue);
      expect(back.calendarPrefs.announceLead, 30);
      expect(back.calendarPrefs.announceMuted, {'A', 'E'});
      back.calendarPrefs
        ..setAnnounce(false)
        ..setAnnounceLead(10)
        ..setAnnounceMuted('E', false)
        ..setAnnounceMuted('A', false);
      expect(back.s.settings.extra.keys.where((k) => k.startsWith('announce')), isEmpty);
      app.dispose();
      back.dispose();
    });
  });

  group('scheduled with the other reminders', () {
    AppState start(_FakeAlerts alerts) => AppState(alerts, GoogleAuth())
      ..s.events = [gym()]
      ..s.tasks = []
      ..s.settings.notify = true;

    List<Alert> ann(_FakeAlerts f) => f.last.where((a) => a.kind == 'announce').toList();

    testWidgets('off by default; on schedules; lead, lock, edits, deletes and repeats reschedule', (tester) async {
      final f = _FakeAlerts();
      final app = start(f)..save();
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f), isEmpty);

      app.calendarPrefs.setAnnounce(true);
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f).single.at, at18 - 10 * kMin);
      expect(ann(f).single.title, 'GYM · departs in 10 min');

      app.calendarPrefs.setAnnounceLead(30);
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f).single.at, at18 - 30 * kMin);

      app.s.settings.extra['appLock'] = true;
      app.save();
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f).single.title, 'Line Health · departs in 30 min');
      app.s.settings.extra.remove('appLock');

      app.calendarPrefs.setTimeFormat('24h');
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f).single.body, startsWith('Line Health · 18:00'));

      // Moved an hour later.
      app.editing = app.s.events.single;
      app.saveEvent(
        FormValues(
          title: 'Gym',
          cat: 'E',
          loc: '',
          notes: '',
          start: at18 + kHour,
          end: at18 + 2 * kHour,
          allDay: false,
          repeat: 'daily',
          until: '',
          remind: null,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f).first.at, at18 + kHour - 30 * kMin);
      expect(ann(f), hasLength(7)); // a week of daily occurrences

      // One occurrence deleted, then the whole series.
      app.editing = occurrences(app.s, t0, t0 + kDay).single;
      app.deleteEvent(choice: 'one');
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f), hasLength(6));
      app.editing = occurrences(app.s, t0, t0 + 2 * kDay).single;
      app.deleteEvent(choice: 'all');
      await tester.pump(const Duration(seconds: 1));
      expect(ann(f), isEmpty);

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('takes the place of a boarding reminder at the same moment', (tester) async {
      final f = _FakeAlerts();
      final app = start(f)
        ..s.events = [gym(remind: 10)]
        ..save();
      await tester.pump(const Duration(seconds: 1));
      expect(f.last.where((a) => a.boarding), hasLength(1));

      app.calendarPrefs.setAnnounce(true);
      await tester.pump(const Duration(seconds: 1));
      expect(f.last.where((a) => a.boarding), isEmpty);
      expect(ann(f), hasLength(1));
      expect(f.last.where((a) => a.title.startsWith('Now departing')), hasLength(1));

      app.calendarPrefs.setAnnounceLead(15); // different moments: both stay
      await tester.pump(const Duration(seconds: 1));
      expect(f.last.where((a) => a.boarding), hasLength(1));
      expect(ann(f), hasLength(1));

      app.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
