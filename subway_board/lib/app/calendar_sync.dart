// Calendar sync: iCal feeds and two-way Google Calendar. Its own notifier,
// so "syncing…" and the sign-in state rebuild what shows them; what a sync
// changes in the data is saved and announced through AppState.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/error_log.dart';
import '../core/errors.dart';
import '../core/google.dart';
import '../core/ics.dart';
import '../core/json.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/util.dart';
import '../services/google_auth.dart';

/// Fetches an iCal feed (webcal:// or https://) and checks it is calendar data.
/// Throws a [UserFacingError] that says what went wrong.
Future<String> fetchIcal(String raw) async {
  final url = raw.trim().replaceFirst(RegExp(r'^webcal:', caseSensitive: false), 'https:');
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) throw const UserFacingError('not a calendar URL');
  final http.Response r;
  try {
    r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
  } on TimeoutException {
    throw const UserFacingError('timed out');
  } on Exception catch (_) {
    // Offline, DNS, TLS: all mean the same to the user, and the sync line says it.
    throw const UserFacingError('could not connect');
  }
  if (r.statusCode == 404) throw const UserFacingError('link not found (check that it is the secret iCal address)');
  if (r.statusCode != 200) throw UserFacingError('error ${r.statusCode}');
  final text = utf8.decode(r.bodyBytes, allowMalformed: true);
  if (!RegExp('BEGIN:VCALENDAR', caseSensitive: false).hasMatch(text)) {
    throw const UserFacingError("didn't return calendar data");
  }
  return text;
}

class CalendarSync extends ChangeNotifier {
  /// `data` is the app's data (it is replaced on restore, so it is read each
  /// time); `localTz` the device time zone; `save` saves the data; `changed`
  /// tells the app's screens the data changed.
  CalendarSync({
    required this.google,
    required this._data,
    required this._localTz,
    required this._save,
    required this._changed,
  });

  final GoogleAuth google;
  final AppData Function() _data;
  final String Function() _localTz;
  final void Function() _save;
  final void Function() _changed;

  AppData get _s => _data();

  /// A sync is running.
  bool syncing = false;

  Timer? _pushTimer;

  /// Signed in to Google.
  bool get connected => google.connected;

  /// The built-in client, or (builds without one) the id pasted in Settings.
  String get clientId => kGoogleClientId.isNotEmpty ? kGoogleClientId : _s.settings.clientId;

  /// Cancels a push that hasn't gone yet (UNDO puts the data back first).
  void cancelPush() => _pushTimer?.cancel();

  /// Sends local changes to Google shortly after an edit (so UNDO can cancel it).
  void schedulePush() {
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(seconds: 6), run);
  }

  /// First sync after launch; for Google, quietly restores the last sign-in first.
  Future<void> start() async {
    if (_s.settings.mode == 'api' && clientId.isNotEmpty) {
      await google.restore(clientId);
      _changed();
      notifyListeners();
    }
    await run();
  }

  /// Syncs the calendars of the chosen mode ([manual] = from a tap, which may
  /// ask Google to sign in again). Errors end up in the settings' lastSyncError.
  Future<void> run({bool manual = false}) async {
    final st = _s.settings;
    if (syncing || st.mode == 'none') return;
    if (st.mode == 'api') return _runGoogle(manual);
    syncing = true;
    notifyListeners();
    try {
      if (st.feeds.isEmpty) throw const UserFacingError('Add an iCal link');
      var total = MergeResult.none;
      final errs = <String>[];
      for (final f in List.of(st.feeds)) {
        try {
          final items = parseIcs(await fetchIcal(f.url)).map((it) => it.withKey('${f.id}:${it.key}')).toList();
          total += merge(_s, items, 'ical', f.id, reconcile: true);
        } on Object catch (e, st) {
          // A malformed feed can throw any error while parsing; report it and go on to the next feed.
          errs.add('${feedName(f.url)}: $e');
          errorLog.recordUnexplained('iCal feed', e, st);
        }
      }
      final ids = st.feeds.map((f) => f.id).toSet();
      final gone = _dropEvents((e) => e.source == 'ical' && !ids.contains(e.feed));
      _recordSync(total + MergeResult(0, 0, gone), errs);
    } on Exception catch (e, stack) {
      st.lastSyncError = e.toString();
      errorLog.recordUnexplained('iCal sync', e, stack);
    } finally {
      _finish();
    }
  }

  void _finish() {
    syncing = false;
    _save();
    _changed();
    notifyListeners();
  }

  // ---------- Google Calendar (two-way) ----------

  /// Sign in (from a tap), refresh the calendar list and sync.
  Future<void> connect() async {
    await google.connect(clientId);
    _changed();
    notifyListeners();
    try {
      await _gCalendarList();
    } on Exception catch (e, st) {
      // The sync below still runs, with the calendars already known.
      errorLog.recordUnexplained('Google calendar list', e, st);
    }
    await run(manual: true);
  }

  Future<void> disconnect() async {
    await google.disconnect();
    _changed();
    notifyListeners();
  }

  void setCalendarEnabled(String id, bool on) {
    for (final c in _s.settings.calendars) {
      if (c.id == id) c.enabled = on;
    }
    _save();
    _changed();
  }

  String _calPath(String calId) => '/calendars/${Uri.encodeComponent(calId)}/events';

  Future<List<IcsItem>> _gPull(String calId) async {
    final win = syncWin(), items = <IcsItem>[];
    var page = '';
    do {
      final q = {
        'timeMin': DateTime.fromMillisecondsSinceEpoch(win.start, isUtc: true).toIso8601String(),
        'timeMax': DateTime.fromMillisecondsSinceEpoch(win.end, isUtc: true).toIso8601String(),
        'singleEvents': 'true',
        'orderBy': 'startTime',
        'maxResults': '2500',
        if (page.isNotEmpty) 'pageToken': page,
      };
      final d = await google.api('${_calPath(calId)}?${Uri(queryParameters: q).query}');
      for (final ge in d?.list('items') ?? const <Object?>[]) {
        if (ge is Map<String, Object?>) {
          final it = fromGoogle(ge, calId);
          if (it != null) items.add(it);
        }
      }
      page = d?.str('nextPageToken') ?? '';
    } while (page.isNotEmpty);
    return items;
  }

  Future<void> _gCalendarList() async {
    final d = await google.api('/users/me/calendarList?minAccessRole=reader&maxResults=250');
    final s = _s;
    final st = s.settings;
    final prev = {for (final c in st.calendars) c.id: c};
    st.calendars = [
      for (final c in d?.maps('items') ?? const <Map<Object?, Object?>>[])
        if (c['id'] case final String id)
          GCal(
            id: id,
            name: c.str('summaryOverride') ?? c.str('summary') ?? id,
            primary: c['primary'] == true,
            writable: c['accessRole'] == 'owner' || c['accessRole'] == 'writer',
            enabled: prev[c['id']]?.enabled ?? c['primary'] == true,
          ),
    ];
    final prim = st.calendars.where((c) => c.primary).firstOrNull;
    if (prim != null && (st.defaultCalId == 'primary' || !st.calendars.any((c) => c.id == st.defaultCalId))) {
      final old = st.defaultCalId;
      st.defaultCalId = prim.id;
      // Events synced before the calendar list was known were filed under "primary".
      if (old == 'primary') {
        for (final e in s.events) {
          if (e.source == 'gapi' && e.feed == 'primary') {
            e
              ..feed = prim.id
              ..calId = prim.id
              ..key = 'g:${prim.id}|${e.gid}';
          }
        }
      }
    }
    _save();
  }

  List<GCal> _enabledCals() {
    final st = _s.settings;
    final list = st.calendars.where((c) => c.enabled).toList();
    if (!list.any((c) => c.id == st.defaultCalId)) {
      list.add(
        st.calendars.where((c) => c.id == st.defaultCalId).firstOrNull ??
            GCal(id: st.defaultCalId, name: st.defaultCalId),
      );
    }
    return list;
  }

  /// Sends edited/new events and pending deletes to Google.
  Future<void> _flushPending() async {
    for (final ev in _s.events.where((e) => e.dirty).toList()) {
      final cal = ev.calId ?? _s.settings.defaultCalId;
      final body = toGoogle(ev, _localTz());
      if (ev.gid != null) {
        await google.api(
          '${_calPath(cal)}/${Uri.encodeComponent(ev.gid!)}',
          method: 'PATCH',
          body: body,
          missingOk: true,
        );
      } else {
        final c = await google.api(_calPath(cal), method: 'POST', body: body);
        final gid = c!['id']! as String; // Google always answers a new event with its id
        if (ev.repeat != null) {
          // Google expands the series; its instances come back on the pull with this line.
          _s.seriesProps[gid] = {'cat': ev.cat, 'catManual': true, 'remind': ev.remind ?? '', 'task': ?ev.task};
          _s.events.remove(ev);
          _save();
          continue;
        }
        ev
          ..gid = gid
          ..calId = cal
          ..feed = cal
          ..key = 'g:$cal|$gid'
          ..source = 'gapi';
      }
      ev
        ..dirty = false
        ..dirtyNotes = false;
      _save();
    }
    for (final p in List.of(_s.pendingDeletes)) {
      if (p is! Map) continue;
      await google.api(
        '${_calPath(p['cal'] as String)}/${Uri.encodeComponent(p['gid'] as String)}',
        method: 'DELETE',
        missingOk: true,
      );
      _s.pendingDeletes.remove(p);
      _s.hidden.remove('g:${p['cal']}|${p['gid']}');
      _save();
    }
  }

  Future<void> _runGoogle(bool manual) async {
    final st = _s.settings;
    syncing = true;
    notifyListeners();
    try {
      if (!google.connected) {
        if (!manual) throw const UserFacingError('Not connected. Tap the top bar to reconnect');
        await google.connect(clientId);
      }
      await _flushPending();
      if (st.calendars.isEmpty) {
        try {
          await _gCalendarList();
        } on Exception catch (e, stack) {
          // Synced with the default calendar only; the list is asked for again next time.
          errorLog.recordUnexplained('Google calendar list', e, stack);
        }
      }
      var total = MergeResult.none;
      final errs = <String>[];
      final cals = _enabledCals();
      for (final c in cals) {
        try {
          total += merge(_s, await _gPull(c.id), 'gapi', c.id, reconcile: true);
        } catch (e, stack) {
          if (e is GoogleSessionExpired) rethrow;
          errs.add('${c.name}: $e');
          errorLog.recordUnexplained('Google calendar ${c.name}', e, stack);
        }
      }
      final ids = cals.map((c) => c.id).toSet();
      final gone = _dropEvents((e) => e.source == 'gapi' && !ids.contains(e.feed) && !e.dirty);
      _recordSync(total + MergeResult(0, 0, gone), errs);
    } on Exception catch (e, stack) {
      st.lastSyncError = e.toString();
      errorLog.recordUnexplained('Google sync', e, stack);
    } finally {
      _finish();
    }
  }

  /// Removes the events that [test] picks and returns how many went.
  int _dropEvents(bool Function(Event e) test) {
    final s = _s;
    final before = s.events.length;
    s.events.removeWhere(test);
    return before - s.events.length;
  }

  /// Notes a finished sync: what changed, and which sources failed.
  void _recordSync(MergeResult total, List<String> errors) {
    _s.settings
      ..lastSync = nowMs()
      ..lastSyncMsg = total.summary
      ..lastSyncError = errors.join(' · ');
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    super.dispose();
  }
}
