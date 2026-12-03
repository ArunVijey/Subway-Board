// The welcome's answer, calendar import/export, backups and restore.
part of 'store.dart';

mixin _StoreData on _AppStateBase {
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
      await sync.connect();
    } catch (_) {
      // Rethrown below: the welcome screen shows it.
      st.mode = 'none';
      save();
      notifyListeners();
      rethrow;
    }
    finishWelcome();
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

  String backupJson() => backupText(s, DateTime.now().toUtc().toIso8601String());

  /// Parses a backup file. Returns the state map and its export date, or null if it isn't a backup.
  (Map<String, Object?>, String?)? readBackup(String text) {
    try {
      final data = jsonDecode(text);
      if (data is! Map) return null;
      final st = data['state'] is Map ? data['state'] : data;
      if (st is! Map || st['events'] is! List) return null;
      return (Map<String, Object?>.from(st), data['exportedAt'] as String?);
    } on FormatException catch (_) {
      return null; // not JSON, so not a backup: the caller says so
    }
  }

  /// Replaces all data with a backup, after keeping a copy of the data as it
  /// was on the phone (Settings → Backup → Phone copies), so a wrong restore can be undone.
  void restoreBackup(Map<String, Object?> st) {
    final fromHeld = held;
    if (fromHeld) {
      // From the unreadable-data screen: there's nothing here worth a phone
      // copy, but the unreadable file must be kept before it's replaced.
      if (!_keepUnreadable()) return;
      unreadable = null;
    } else {
      unawaited(BackupFile.writeBeforeRestore(backupJson()));
    }
    final prevLock = s.settings.extra['appLock'] == true;
    final report = ReadReport();
    s = readReported(report, () => normalize(st['lines'] is List ? st : fromV2(st)));
    if (!report.isEmpty) errorLog.record('restore backup', report.summary());
    // App lock belongs to this phone, not the backup; after unreadable data
    // the phone's own choice is lost, so the backup's stands.
    if (!fromHeld) {
      if (prevLock) {
        s.settings.extra['appLock'] = true;
      } else {
        s.settings.extra.remove('appLock');
      }
    }
    // The preview build never writes the real app's backup file.
    if (kDemo) {
      s.settings
        ..autoBackup = false
        ..backupUri = ''
        ..backupName = '';
    }
    applyMoneyLaunchPrefs();
    moneyMonth = cycleMonth(nowMs(), startDay: moneyPrefs.budgetStartDay);
    _alerted.clear();
    activeCat = null;
    lock.syncSecure(); // the backup's App lock, after unreadable data
    save();
    if (fromHeld) {
      _startServices();
      unawaited(drainWidget());
    }
    switchTab('board');
    showToast(fromHeld ? 'Backup restored' : 'Backup restored · the old data is kept in Phone copies');
  }

  // ---------- unreadable data ----------

  /// Makes sure the unreadable file is kept before anything replaces it: a
  /// copy was made at launch, or one is made (or the file renamed) now.
  /// False, with a toast, when neither works.
  bool _keepUnreadable() {
    final f = _file;
    if (unreadable != '' || f == null || !f.existsSync()) return true;
    final keep = '${f.path}.corrupt-${nowMs()}';
    try {
      f.copySync(keep);
      return true;
    } on FileSystemException catch (_) {
      try {
        f.renameSync(keep); // needs no free space
        return true;
      } on FileSystemException catch (e, st) {
        errorLog.record('keep the unreadable data file', e, st);
        showToast("Couldn't keep a copy of the old data · free up some space and try again");
        return false;
      }
    }
  }

  /// The unreadable-data screen's "Start fresh": the app starts empty (the
  /// welcome comes next) and writes again. The unreadable file stays kept.
  bool startFresh() {
    if (!held || !_keepUnreadable()) return false;
    unreadable = null;
    s = AppData();
    // Today's phone copy was made from the data before it broke: keep it.
    _localDay = todayStr();
    applyMoneyLaunchPrefs();
    moneyMonth = cycleMonth(nowMs(), startDay: moneyPrefs.budgetStartDay);
    save();
    _startServices();
    unawaited(drainWidget());
    boardEpoch++;
    notifyListeners();
    return true;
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
    if (backingUp || held) return false;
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
    final text = await backupInBackground(s);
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
    } on Exception catch (e, stack) {
      backupError = '$e';
      errorLog.recordUnexplained('backup', e, stack);
      return false;
    } finally {
      backingUp = false;
      notifyListeners();
    }
  }

  /// Once a day: a copy on the phone always; the picked file when daily backup is on.
  @override
  void _maybeAutoBackup() {
    if (held) return;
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
        await BackupFile.writeLocal(await backupInBackground(s), today);
      }
    });
  }
}
