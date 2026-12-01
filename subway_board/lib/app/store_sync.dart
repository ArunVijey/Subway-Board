// Calendar sync (iCal & two-way Google Calendar), import/export, and automatic backups.
part of 'store.dart';

mixin _StoreSync on _AppStateBase {
  /// Sends local changes to Google shortly after an edit (so UNDO can cancel it).
  @override
  void _schedulePush() {
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(seconds: 6), runSync);
  }

  // ---------- iCal sync ----------
  Future<String> fetchIcal(String raw) async {
    final url = raw.trim().replaceFirst(RegExp(r'^webcal:', caseSensitive: false), 'https:');
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) throw const UserFacingError('not a calendar URL');
    final http.Response r;
    try {
      r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const UserFacingError('timed out');
    } on Exception catch (_) {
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

  @override
  Future<void> runSync({bool manual = false}) async {
    final st = s.settings;
    if (syncing || st.mode == 'none') return;
    if (st.mode == 'api') return _runGoogleSync(manual);
    syncing = true;
    notifyListeners();
    try {
      if (st.feeds.isEmpty) throw const UserFacingError('Add an iCal link');
      var total = MergeResult.none;
      final errs = <String>[];
      for (final f in List.of(st.feeds)) {
        try {
          final items = parseIcs(await fetchIcal(f.url)).map((it) => it.withKey('${f.id}:${it.key}')).toList();
          total += merge(s, items, 'ical', f.id, reconcile: true);
        } on Object catch (e) {
          // A malformed feed can throw any error while parsing; report it and go on to the next feed.
          errs.add('${feedName(f.url)}: $e');
        }
      }
      final ids = st.feeds.map((f) => f.id).toSet();
      final gone = _dropEvents((e) => e.source == 'ical' && !ids.contains(e.feed));
      _recordSync(total + MergeResult(0, 0, gone), errs);
    } on Exception catch (e) {
      st.lastSyncError = e.toString();
    } finally {
      syncing = false;
      save();
      notifyListeners();
    }
  }

  // ---------- Google Calendar (two-way) ----------
  bool get gConnected => google.connected;

  /// The built-in client, or (builds without one) the id pasted in Settings.
  @override
  String get clientId => kGoogleClientId.isNotEmpty ? kGoogleClientId : s.settings.clientId;

  /// Sign in (from a tap), refresh the calendar list and sync.
  Future<void> connectGoogle() async {
    await google.connect(clientId);
    notifyListeners();
    try {
      await _gCalendarList();
    } on Exception catch (_) {}
    await runSync(manual: true);
  }

  /// Set when the welcome is answered this session (ends a forced preview).
  bool welcomeAnswered = false;

  /// Welcome → "Use without an account": local only, Google can be added in Settings.
  void finishWelcome() {
    welcomeAnswered = true;
    s.settings.welcomed = true;
    save();
    boardEpoch++;
    notifyListeners();
  }

  /// Welcome → "Sign in with Google": two-way sync with the user's calendar.
  /// On failure the app stays local and the error is rethrown for a toast.
  Future<void> welcomeWithGoogle() async {
    final st = s.settings;
    applySync('api', st.feeds.map((f) => f.url).toList(), st.clientId);
    try {
      await connectGoogle();
    } catch (_) {
      st.mode = 'none';
      save();
      notifyListeners();
      rethrow;
    }
    finishWelcome();
  }

  Future<void> disconnectGoogle() async {
    await google.disconnect();
    notifyListeners();
  }

  void setCalendarEnabled(String id, bool on) {
    for (final c in s.settings.calendars) {
      if (c.id == id) c.enabled = on;
    }
    save();
    notifyListeners();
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
      for (final ge in (d?['items'] as List? ?? const [])) {
        if (ge is Map<String, dynamic>) {
          final it = fromGoogle(ge, calId);
          if (it != null) items.add(it);
        }
      }
      page = (d?['nextPageToken'] as String?) ?? '';
    } while (page.isNotEmpty);
    return items;
  }

  Future<void> _gCalendarList() async {
    final d = await google.api('/users/me/calendarList?minAccessRole=reader&maxResults=250');
    final st = s.settings;
    final prev = {for (final c in st.calendars) c.id: c};
    st.calendars = [
      for (final c in d?.maps('items') ?? const <Map<dynamic, dynamic>>[])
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
    save();
  }

  List<GCal> _enabledCals() {
    final st = s.settings;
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
    for (final ev in s.events.where((e) => e.dirty).toList()) {
      final cal = ev.calId ?? s.settings.defaultCalId;
      final body = toGoogle(ev, localTz);
      if (ev.gid != null) {
        await google.api(
          '${_calPath(cal)}/${Uri.encodeComponent(ev.gid!)}',
          method: 'PATCH',
          body: body,
          missingOk: true,
        );
      } else {
        final c = await google.api(_calPath(cal), method: 'POST', body: body);
        final gid = c!['id'] as String;
        if (ev.repeat != null) {
          // Google expands the series; its instances come back on the pull with this line.
          s.seriesProps[gid] = {'cat': ev.cat, 'catManual': true, 'remind': ev.remind ?? '', 'task': ?ev.task};
          s.events.remove(ev);
          save();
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
      save();
    }
    for (final p in List.of(s.pendingDeletes)) {
      if (p is! Map) continue;
      await google.api(
        '${_calPath(p['cal'] as String)}/${Uri.encodeComponent(p['gid'] as String)}',
        method: 'DELETE',
        missingOk: true,
      );
      s.pendingDeletes.remove(p);
      s.hidden.remove('g:${p['cal']}|${p['gid']}');
      save();
    }
  }

  Future<void> _runGoogleSync(bool manual) async {
    final st = s.settings;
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
        } on Exception catch (_) {}
      }
      var total = MergeResult.none;
      final errs = <String>[];
      final cals = _enabledCals();
      for (final c in cals) {
        try {
          total += merge(s, await _gPull(c.id), 'gapi', c.id, reconcile: true);
        } catch (e) {
          if (e is GoogleSessionExpired) rethrow;
          errs.add('${c.name}: $e');
        }
      }
      final ids = cals.map((c) => c.id).toSet();
      final gone = _dropEvents((e) => e.source == 'gapi' && !ids.contains(e.feed) && !e.dirty);
      _recordSync(total + MergeResult(0, 0, gone), errs);
    } on Exception catch (e) {
      st.lastSyncError = e.toString();
    } finally {
      syncing = false;
      save();
      notifyListeners();
    }
  }

  /// Removes the events that [test] picks and returns how many went.
  int _dropEvents(bool Function(Event e) test) {
    final before = s.events.length;
    s.events.removeWhere(test);
    return before - s.events.length;
  }

  /// Notes a finished sync: what changed, and which sources failed.
  void _recordSync(MergeResult total, List<String> errors) {
    s.settings
      ..lastSync = nowMs()
      ..lastSyncMsg = total.summary
      ..lastSyncError = errors.join(' · ');
  }

  // ---------- import / export ----------
  MergeResult importIcs(String text) {
    final r = merge(
      s,
      parseIcs(text).map((it) => it.withKey('file:${it.key}')).toList(),
      'file',
      'file',
      reconcile: false,
    );
    save();
    boardEpoch++;
    notifyListeners();
    return r;
  }

  /// One-time copy of a Google Calendar via its secret iCal address.
  Future<MergeResult> importFromUrl(String url) async => importIcs(await fetchIcal(url));

  String exportIcsText() => exportIcs(s);

  String backupJson() => const JsonEncoder.withIndent('  ').convert({
    'app': 'subway-board',
    'version': 3,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'state': s.toJson(),
  });

  /// Parses a backup file. Returns the state map and its export date, or null if it isn't a backup.
  (Map<String, dynamic>, String?)? readBackup(String text) {
    try {
      final data = jsonDecode(text);
      if (data is! Map) return null;
      final st = data['state'] is Map ? data['state'] : data;
      if (st is! Map || st['events'] is! List) return null;
      return (Map<String, dynamic>.from(st), data['exportedAt'] as String?);
    } on FormatException catch (_) {
      return null;
    }
  }

  /// Replaces all data with a backup, after keeping a copy of the data as it
  /// was on the phone (Settings → Backup → Phone copies), so a wrong restore can be undone.
  void restoreBackup(Map<String, dynamic> st) {
    unawaited(BackupFile.writeBeforeRestore(backupJson()));
    final prevLock = s.settings.extra['appLock'] == true;
    s = normalize(st['lines'] is List ? st : fromV2(st));
    if (prevLock) {
      s.settings.extra['appLock'] = true;
    } else {
      s.settings.extra.remove('appLock');
    }
    // The preview build never writes the real app's backup file.
    if (kDemo) {
      s.settings
        ..autoBackup = false
        ..backupUri = ''
        ..backupName = '';
    }
    setAccent(accentFromHex(s.settings.extra['accent']));
    applyMoneyLaunchPrefs();
    moneyMonth = cycleMonth(nowMs(), startDay: budgetStartDay);
    rebuildAll();
    _alerted.clear();
    activeCat = null;
    save();
    switchTab('board');
    showToast('Backup restored · the old data is kept in Phone copies');
  }

  // ---------- automatic backup ----------

  bool backingUp = false;

  /// Why the last automatic or manual backup failed ('' = it didn't).
  String backupError = '';
  Timer? _backupTimer;
  String _localDay = '';

  /// Asks where to keep the daily backup, turns it on and writes the first one.
  Future<void> chooseBackupFile() async {
    final r = await BackupFile.pick('subway-board-backup.json');
    if (r == null) return;
    s.settings
      ..backupUri = r.$1
      ..backupName = r.$2
      ..autoBackup = true;
    save();
    notifyListeners();
    if (await backupNow()) showToast('Backed up to ${r.$2}');
  }

  void setAutoBackup(bool on) {
    s.settings.autoBackup = on;
    save();
    notifyListeners();
  }

  /// Writes the backup now: the picked file (if any) and today's copy on the phone.
  /// [auto] runs refuse to replace a good backup with one that lost most of its transactions.
  Future<bool> backupNow({bool auto = false}) async {
    if (backingUp) return false;
    final st = s.settings;
    final n = s.money.txns.length;
    if (auto && st.lastBackupTxns >= 20 && n < st.lastBackupTxns ~/ 2) {
      backupError =
          'Skipped: only $n transactions now vs ${st.lastBackupTxns} in the last backup. Back up by hand if that’s right.';
      notifyListeners();
      return false;
    }
    backingUp = true;
    notifyListeners();
    final text = backupJson();
    try {
      await BackupFile.writeLocal(text, todayStr());
      _localDay = todayStr();
      if (st.backupUri.isNotEmpty) await BackupFile.write(st.backupUri, text);
      st
        ..lastBackup = nowMs()
        ..lastBackupTxns = n;
      backupError = '';
      await _write();
      return true;
    } on Exception catch (e) {
      backupError = '$e';
      return false;
    } finally {
      backingUp = false;
      notifyListeners();
    }
  }

  /// Once a day: a copy on the phone always; the picked file when daily backup is on.
  @override
  void _maybeAutoBackup() {
    final st = s.settings;
    final today = todayStr();
    final fileDue = st.autoBackup && st.backupUri.isNotEmpty && dstr(st.lastBackup) != today;
    if (!fileDue && _localDay == today) return;
    _backupTimer?.cancel();
    _backupTimer = Timer(const Duration(seconds: 6), () async {
      if (fileDue) {
        await backupNow(auto: true);
      } else {
        _localDay = today;
        await BackupFile.writeLocal(backupJson(), today);
      }
    });
  }
}
