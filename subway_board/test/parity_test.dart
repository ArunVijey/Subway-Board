// Replays the inputs in fixtures/parity.json and expects the same results.
// The fixtures were recorded from the original Subway Board web app (since
// removed) when the app was ported; they're frozen now and guard the iCal,
// repeat and line-matching rules against regressions.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:subwayboard/core/google.dart';
import 'package:subwayboard/core/ics.dart';
import 'package:subwayboard/core/json.dart';
import 'package:subwayboard/core/logic.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/core/util.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

void main() {
  final f = jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map<String, dynamic>;
  Map<String, dynamic> obj(Object? v) => Map<String, dynamic>.from(v! as Map);

  setUpAll(() {
    tzdata.initializeTimeZones();
    nowMs = () => f['now']! as int;
  });

  test('fixtures were generated in this time zone', () {
    final offset = DateTime.fromMillisecondsSinceEpoch(f['now']! as int).timeZoneOffset.inMinutes;
    expect(
      offset,
      f['tzOffsetMin'],
      reason: 'the fixtures were recorded in India time; run the tests with TZ=Asia/Kolkata',
    );
  });

  group('parseIcs', () {
    for (final c in f.maps('ics')) {
      test(c['name']! as String, () {
        final got = parseIcs(c['text']! as String).map((i) => i.toJson()).toList();
        final want = c.maps('items').map(Map<String, dynamic>.from).toList();
        expect(got.length, want.length);
        for (var i = 0; i < want.length; i++) {
          expect(got[i], want[i], reason: 'item $i (${want[i]['key']})');
        }
      });
    }
  });

  test('occurrences of local repeats', () {
    final s = normalize(obj(f['occState']));
    for (final w in f.maps('occ')) {
      final from = w['from']! as int, to = w['to']! as int;
      final got = occurrences(s, from, to).map((e) => {'id': e.id, 'start': e.start, 'end': e.end}).toList();
      expect(got, w['result'], reason: 'window ${DateTime.fromMillisecondsSinceEpoch(from)}');
    }
  });

  test('fromGoogle', () {
    for (final c in f.maps('fromG')) {
      final ge = obj(c['ge']);
      final it = fromGoogle(ge, 'me@example.com');
      final got = it == null ? null : {...it.toJson(), 'gid': it.gid, 'calId': it.calId};
      expect(got, c['result'], reason: ge.str('id'));
    }
  });

  test('toGoogle', () {
    for (final c in f.maps('toG')) {
      final ev = normalize({
        'events': [c['ev']],
      }).events.single;
      expect(jsonDecode(jsonEncode(toGoogle(ev, f['tzName']! as String))), c['result'], reason: ev.id);
    }
  });

  test('matchLine', () {
    final s = normalize(null);
    for (final m in f.maps('match')) {
      expect(matchLine(s, m.str('title') ?? '', m.str('loc') ?? ''), m['result'], reason: m.str('title'));
    }
  });

  test('merge', () {
    final m = obj(f['merge']);
    final s = normalize(obj(m['base']));
    final basic = f.maps('ics').firstWhere((c) => c['name'] == 'basic')['text']! as String;
    final items1 = parseIcs(basic).map((it) => it.withKey('file:${it.key}')).toList();

    Map<String, dynamic> rj(MergeResult r) => {'a': r.added, 'u': r.updated, 'r': r.removed};
    List<Map<String, dynamic>> ev() => s.events
        .map(
          (e) => {
            'id': e.id == 'mine' ? 'mine' : '*',
            'key': e.key,
            'title': e.title,
            'cat': e.cat,
            'start': e.start,
            'end': e.end,
            'source': e.source,
            'feed': e.feed,
          },
        )
        .toList();
    List<Map<String, dynamic>> want(String key) => m.maps(key).map(Map<String, dynamic>.from).toList();

    expect(rj(merge(s, items1, 'file', 'file', reconcile: false)), m['r1']);
    expect(ev(), want('after1'));

    final items2 = [
      for (final it in items1)
        if (!it.key.contains('allday-2'))
          it.key == 'file:basic-1'
              ? IcsItem(
                  key: it.key,
                  title: 'Renamed',
                  loc: it.loc,
                  notes: it.notes,
                  link: it.link,
                  start: it.start,
                  end: it.end,
                  allDay: it.allDay,
                )
              : it,
    ];
    expect(rj(merge(s, items2, 'file', 'file', reconcile: true)), m['r2']);
    expect(ev(), want('after2'));
  });

  test('backup round trip keeps Google fields', () {
    final s = normalize({
      'events': [
        {
          'id': 'x',
          'title': 'Synced',
          'cat': 'A',
          'start': 1000,
          'end': 2000,
          'source': 'gapi',
          'gid': 'g123',
          'calId': 'me@example.com',
          'remind': '',
        },
      ],
      'settings': {'mode': 'api', 'clientId': 'abc.apps.googleusercontent.com', 'remindDefault': 15},
    });
    final j = obj(jsonDecode(jsonEncode(s.toJson())));
    final ev = j.maps('events').first, st = obj(j['settings']);
    expect(ev['gid'], 'g123');
    expect(ev['remind'], '');
    expect(st['clientId'], 'abc.apps.googleusercontent.com');
    expect(st['remindDefault'], 15);
    expect(st['mode'], 'api');
    final back = normalize(j);
    expect(back.events.single.calId, 'me@example.com');
    expect(back.events.single.gid, 'g123');
    expect(back.settings.clientId, 'abc.apps.googleusercontent.com');
  });
}
