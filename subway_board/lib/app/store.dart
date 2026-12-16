// App state: the saved data plus what's on screen. One ChangeNotifier, like
// the web app's global `S` and its render functions.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../core/accent.dart';
import '../core/announce.dart';
import '../core/bill_warnings.dart';
import '../core/budget_import.dart';
import '../core/error_log.dart';
import '../core/ics.dart';
import '../core/json.dart';
import '../core/ledger.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/money.dart';
import '../core/quick.dart';
import '../core/recurring.dart';
import '../core/summary.dart';
import '../core/tasks.dart';
import '../core/templates.dart';
import '../core/util.dart';
import '../services/alerts.dart';
import '../services/backup.dart';
import '../services/google_auth.dart';
import '../services/platform.dart';
import '../services/widget_bridge.dart';
import 'app_lock.dart';
import 'calendar_sync.dart';
import 'demo.dart';
import 'prefs.dart';
import 'save_chain.dart';

export 'app_lock.dart';
export 'calendar_sync.dart';
export 'prefs.dart';

part 'store_events.dart';
part 'store_money.dart';
part 'store_data.dart';
part 'store_tasks.dart';
part 'store_templates.dart';
part 'store_widget.dart';

/// Edits within this long of each other are saved together, as one write.
const _kWriteDelay = Duration(milliseconds: 350);

/// Reminders are rescheduled once edits settle, not on every keystroke.
const _kAlertsDelay = Duration(milliseconds: 800);

/// Milliseconds into [AppState.load] each step finished (profile builds print them).
final loadTimes = <String, int>{};

/// One long-lived isolate that encodes saves, started with the first one.
/// Starting an isolate for every save cost the UI thread 1-3 ms more than
/// handing work to one that's already there.
abstract final class _SaveWorker {
  static SendPort? port;
  static bool _starting = false;

  static void start() {
    if (_starting) return;
    _starting = true;
    final inbox = ReceivePort();
    Isolate.spawn(_run, inbox.sendPort, debugName: 'save').then(
      (_) async => port = await inbox.first as SendPort,
      onError: (Object e, StackTrace st) {
        inbox.close();
        errorLog.record('save worker start', e, st); // saves keep using a fresh isolate each
      },
    );
  }

  /// [dead] stopped answering: the next save starts a new worker.
  static void forget(SendPort dead) {
    if (port != dead) return;
    port = null;
    _starting = false;
  }

  static void _run(SendPort out) {
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    inbox.listen((m) {
      final (data, reply) = m as (AppData, SendPort);
      String? text;
      try {
        text = jsonEncode(data.toJson());
      } on Object catch (_) {
        // Answered with null: the caller encodes it itself.
      }
      reply.send(text);
    });
  }
}

/// Whether saves go through the long-lived worker yet (for tests).
@visibleForTesting
bool get saveWorkerReady => _SaveWorker.port != null;

/// Puts [p] where the save worker's port goes, and returns the one that was
/// there (for tests: a port nobody answers acts as a worker that has died).
@visibleForTesting
SendPort? swapSaveWorkerPort(SendPort? p) {
  final old = _SaveWorker.port;
  _SaveWorker.port = p;
  return old;
}

/// The whole state as saved, encoded on a background isolate: the UI thread
/// only copies [d] across (a snapshot, so later edits don't leak in). Falls
/// back to encoding here if no isolate can be used. A worker that gives no
/// answer within [wait] is taken for dead: the save goes on without it.
Future<String> encodeInBackground(AppData d, {Duration wait = kEncodeTimeout}) async {
  final port = _SaveWorker.port;
  if (port != null) {
    final reply = ReceivePort();
    var dead = false;
    try {
      port.send((d, reply.sendPort)); // the copy is made here, now
      if (await reply.first.timeout(wait) case final String text) return text;
    } on TimeoutException catch (e, st) {
      // Forgotten (the next save starts a new one), and this one is encoded
      // below, from the state as it is now: newer, never older.
      errorLog.record('save worker (no answer)', e, st);
      _SaveWorker.forget(port);
      dead = true;
    } on Object catch (e, st) {
      errorLog.record('save worker', e, st);
    } finally {
      reply.close();
    }
    if (!dead) return jsonEncode(d.toJson()); // here, so an encode error says why
  }
  _SaveWorker.start();
  try {
    return await Isolate.run(() => jsonEncode(d.toJson()), debugName: 'save');
  } on Object catch (e, st) {
    errorLog.record('background save (saving here instead)', e, st);
    return jsonEncode(d.toJson());
  }
}

/// A backup file's text (pretty-printed, with its export time), encoded the same way.
Future<String> backupInBackground(AppData d) async {
  final at = DateTime.now().toUtc().toIso8601String();
  try {
    return await Isolate.run(() => backupText(d, at), debugName: 'backup');
  } on Object catch (e, st) {
    errorLog.record('background backup (encoding here instead)', e, st);
    return backupText(d, at);
  }
}

/// Why a save failed, in the system's words ("No space left on device").
String saveFailReason(Object e) {
  if (e is SaveTimeout) return 'it took too long';
  if (e is! FileSystemException) return 'the data could not be written';
  final os = e.osError?.message.trim() ?? '';
  if (os.isNotEmpty) return os;
  return e.message.trim().isNotEmpty ? e.message.trim() : 'the file could not be written';
}

String backupText(AppData d, String exportedAt) =>
    const JsonEncoder.withIndent('  ')
        .convert({'app': 'subway-board', 'version': 3, 'exportedAt': exportedAt, 'state': d.toJson()});

/// Everything an edit can change, copied: events, lines, hidden events,
/// deletes waiting to reach Google, tasks and money. Settings aren't in it.
class UndoSnap {
  final List<Event> events;
  final List<Line> lines;
  final Map<String, int> hidden;
  final List<Object?> pendingDeletes;
  final List<Task> tasks;
  final Money money;

  UndoSnap.of(AppData s)
    : events = [for (final e in s.events) e.copy()],
      lines = [for (final l in s.lines) l.copy()],
      hidden = Map.of(s.hidden),
      pendingDeletes = List.of(s.pendingDeletes),
      tasks = [for (final t in s.tasks) t.copy()],
      money = s.money.copy();

  /// Puts it back into [s]: copies again, so the snapshot itself never changes.
  void restoreInto(AppData s) {
    s
      ..events = [for (final e in events) e.copy()]
      ..lines = [for (final l in lines) l.copy()]
      ..hidden = Map.of(hidden)
      ..pendingDeletes = List.of(pendingDeletes)
      ..tasks = [for (final t in tasks) t.copy()]
      ..money = money.copy();
  }
}

class ToastAction {
  final String label;
  final VoidCallback fn;
  const ToastAction(this.label, this.fn);
}

class ToastMsg {
  final String text;
  final ToastAction? action;
  final int seq;
  const ToastMsg(this.text, this.action, this.seq);
}

/// Values read from the Add/Edit form.
class FormValues {
  final String title, cat, loc, notes, repeat, until;
  final int start, end;
  final bool allDay;
  final int? remind;

  /// Google calendar to save to ('' = this device only). Two-way mode only.
  final String calId;
  const FormValues({
    required this.title,
    required this.cat,
    required this.loc,
    required this.notes,
    required this.start,
    required this.end,
    required this.allDay,
    required this.repeat,
    required this.until,
    required this.remind,
    this.calId = '',
  });
}

abstract class _AppStateBase extends ChangeNotifier {
  _AppStateBase(this.alerts, this.google);

  final Alerts alerts;
  final GoogleAuth google;

  /// The lock screen and device authentication. Whether App lock is on is
  /// the 'appLock' setting, saved with the data.
  late final AppLock lock = AppLock(
    isOn: () => s.settings.extra['appLock'] == true,
    setOn: (on) {
      if (on) {
        s.settings.extra['appLock'] = true;
      } else {
        s.settings.extra.remove('appLock');
      }
      save();
      notifyListeners();
    },
    toast: showToast,
  );

  /// Calendar sync (iCal or two-way Google) and its status.
  late final CalendarSync sync = createSync();

  /// Calendar, task and money preferences (saved with the data).
  late final calendarPrefs = CalendarPrefs(data: () => s, changed: _prefsChanged);
  late final taskPrefs = TaskPrefs(data: () => s, changed: _prefsChanged);
  late final summaryPrefs = SummaryPrefs(data: () => s, changed: _prefsChanged);
  late final moneyPrefs = MoneyPrefs(
    data: () => s,
    changed: _prefsChanged,
    onBudgetStartDay: (day) {
      moneyMonth = cycleMonth(nowMs(), startDay: day);
      boardEpoch++;
    },
    onHideAmounts: (hidden) => todayAmountsHidden = hidden,
  );

  void _prefsChanged() {
    save();
    notifyListeners();
  }

  /// Whether Today's money hero amounts are currently masked in this session.
  bool todayAmountsHidden = false;

  /// Makes [sync]; tests replace it with a fake.
  @protected
  CalendarSync createSync() =>
      CalendarSync(google: google, data: () => s, localTz: () => localTz, save: save, changed: notifyListeners);

  /// Device time zone (IANA), sent to Google with timed events.
  String localTz = 'UTC';

  /// A background copy started by the home-screen widget to apply its ticks:
  /// saves and refreshes the widget, but no timers, sync, alerts or backups.
  bool headless = false;

  /// The widget's quick-add window: reads the data (lines, categories) but
  /// never writes it; new things go through [relay] to whoever owns the data.
  bool noWrite = false;
  Future<void> Function(Map<String, Object?> action)? relay;

  /// The last relayed add, so the window can wait for it before closing.
  Future<void> relayed = Future.value();
  AppData s = AppData();

  /// Shared month/draft fields used across navigation and mixins.
  int moneyMonth = monthStart(nowMs());
  Event? draft;
  Task? draftTask;

  /// The event form's values when Android closed the app (services/resume.dart):
  /// the form reopens with them, once.
  Map<String, Object?>? resumeEvent;

  // Revision counter bumped on every save/load so minute clock ticks reuse cached stats.
  int _moneyRev = 0;
  String _cacheDay = '';
  int _cacheSig = -1;
  final Map<int, MonthStats> _statsCache = {};
  (int month, NetWorthSummary summary)? _nwCache;
  Map<String, int>? _balCache;
  ({int rev, String day, int days, String acct, Map<String, LowBalance> found})? _lowBalCache;
  (int rev, String day, List<Recurring> found)? _recurCache;

  (Object?, Accent)? _accentCache;

  /// The accent, worked out from the saved pick (null or bad = the Subway
  /// yellow); kept until the pick changes. The UI gets it through Pal.
  Accent get accent {
    final saved = s.settings.extra['accent'];
    if (_accentCache case (final v, final a) when v == saved) return a;
    final a = Accent.saved(saved);
    _accentCache = (saved, a);
    return a;
  }

  /// Bumped by every save: anything worked out from the data is stale once it moves.
  int get dataRev => _moneyRev;

  (int, String, TitleMemory)? _memSpend, _memIncome;

  /// What past entries say titles mean. Built from every transaction, so it's
  /// kept until the data (or the day, which ages its weights) changes.
  TitleMemory titleMemory({bool income = false}) {
    final day = todayStr();
    final c = income ? _memIncome : _memSpend;
    if (c != null && c.$1 == _moneyRev && c.$2 == day) return c.$3;
    final mem = TitleMemory(s.money, income: income);
    if (income) {
      _memIncome = (_moneyRev, day, mem);
    } else {
      _memSpend = (_moneyRev, day, mem);
    }
    return mem;
  }

  void _syncMoneyCache(int now) {
    final day = dstr(now);
    final m = s.money;
    final sig = Object.hash(
      _moneyRev,
      m.txns.length,
      m.accounts.length,
      m.cats.length,
      m.budget,
      m.currency,
      s.tasks.length,
      moneyPrefs.budgetStartDay,
    );
    if (day != _cacheDay || sig != _cacheSig) {
      _cacheDay = day;
      _cacheSig = sig;
      _statsCache.clear();
      _nwCache = null;
      _balCache = null;
    }
  }

  File? _file;

  /// Set when the saved data couldn't be read at launch: the path of the copy
  /// kept of it, or '' when even the copy failed (the original is untouched).
  /// Until the user restores a backup or starts fresh ([held]), nothing is
  /// written, backed up, sent to the widget or scheduled.
  String? unreadable;

  /// Waiting on the unreadable-data screen: every write is held back.
  bool get held => unreadable != null;

  // ---------- what's on screen ----------
  String sel = todayStr();
  String _lastToday = todayStr();
  String tab = 'today';
  String? activeCat;
  bool showAllDay = false;

  /// Today's finished departures are folded away above the board; the arrow by
  /// DEPARTURES unfolds them. Closes again when the day changes.
  bool showDone = false;

  /// Bumped by each minute's tick (which may also bring a new day).
  int clockRev = 0;

  /// Bumped whenever the board should replay its flip-in animation.
  int boardEpoch = 0;

  /// The event (or repeat occurrence) open in the form; null = adding.
  Event? editing;

  /// Bumped each time the form is opened, so it reloads its fields.
  int formSeq = 0;
  bool _systemUse24h = false;

  /// Whether times are formatted in 24-hour clock (honours the Calendar setting override).
  bool get use24h => switch (timeFormatFromSettings(s.settings)) {
    '24h' => true,
    '12h' => false,
    _ => _systemUse24h,
  };
  set use24h(bool v) => _systemUse24h = v;

  /// True for the frame a widget tap lands on: the screen appears without the
  /// tab cross-fade, since the system is already zooming out of the widget.
  bool instantTab = false;
  ToastMsg? toast;
  int _toastSeq = 0;

  Timer? _tick, _syncTimer, _toastTimer, _alertsDebounce;
  final _alerted = <String>{};

  // ---------- load / save ----------
  Future<void> load({bool headless = false, bool readOnly = false}) async {
    this.headless = headless || readOnly;
    noWrite = readOnly;
    try {
      final loc = Platform.localeName;
      defaultCurrency = () => currencyForLocale(loc);
    } on UnsupportedError catch (_) {
      // Hosts without a locale (some test runners): the default currency stays.
    }
    final t = Stopwatch()..start();
    // Known from the start arguments; otherwise asked now and answered
    // while the data loads (the Android side is busy starting up).
    final launchSoon = this.headless ? null : (AppPlatform.takeStartLaunch() ?? WidgetBridge.takeLaunch());
    final dir = await AppPlatform.docsDir();
    loadTimes['docsDir'] = t.elapsedMilliseconds;
    _file = File('${dir.path}/subway3.json');
    try {
      if (_file!.existsSync()) {
        final sw = Stopwatch()..start();
        // Read in one go: nothing is on screen yet, and waiting for an
        // async read's reply during launch took 100-300 ms on the phone.
        final text = _file!.readAsStringSync();
        loadTimes['read'] = sw.elapsedMilliseconds;
        final raw = Timeline.timeSync('load: decode', () => jsonDecode(text)) as Map<String, Object?>;
        loadTimes['decode'] = sw.elapsedMilliseconds;
        // First run after the upgrade that added tasks and money: keep the old file as it was.
        if (!raw.containsKey('tasks')) {
          final keep = File('${dir.path}/subway3.pre-v2.json');
          if (!keep.existsSync()) await _file!.copy(keep.path);
        }
        final report = ReadReport();
        s = Timeline.timeSync('load: normalize', () => readReported(report, () => normalize(raw)));
        if (!report.isEmpty) errorLog.record('read saved data', report.summary());
        loadTimes['normalize'] = sw.elapsedMilliseconds;
        // A preview seeded before accounts existed: refresh its demo money.
        if (kDemo && s.money.accounts.isEmpty && !s.money.txns.any((t) => t.src == kBudgetSrc)) seedDemoMoney(s);
      } else if (kDemo) {
        seedDemo(s);
      }
    } on Object catch (e, st) {
      // Saved data can be broken in any way. Keep a copy of the file, start
      // empty, and hold every write until the user picks restore or start
      // fresh on the screen that says so (never a silent welcome).
      errorLog.record('read saved data', e, st);
      s = AppData();
      final keep = '${_file!.path}.corrupt-${nowMs()}';
      try {
        await _file!.copy(keep);
        unreadable = keep;
      } on FileSystemException catch (e2, st2) {
        // No copy (a full disk?): the original stays as it is, unwritten.
        errorLog.record('keep the unreadable data file', e2, st2);
        unreadable = '';
      }
    }
    loadTimes['data'] = t.elapsedMilliseconds;
    applyMoneyLaunchPrefs();
    moneyMonth = cycleMonth(nowMs(), startDay: moneyPrefs.budgetStartDay);
    if (this.headless) return;
    loadTimes['prefs'] = t.elapsedMilliseconds;
    lock.applyColdStart();
    if (!held) {
      autoClearCompleted();
      // Saves the repaired/migrated data shortly, off the launch path.
      _scheduleWrite();
      unawaited(sweepSaveTmp(_file!));
    }
    _tz = FlutterTimezone.getLocalTimezone().then((t) => localTz = t.identifier, onError: (_) => localTz).then((_) {});
    _startClock();
    if (!held) _startServices();
    loadTimes['startServices'] = t.elapsedMilliseconds;
    WidgetBridge.listen(onLaunch: handleWidgetLaunch, onKick: drainWidget);
    final launch = await launchSoon;
    loadTimes['widgetInit'] = t.elapsedMilliseconds;
    if (launch != null) handleWidgetLaunch(launch);
    _moneyRev++;
    notifyListeners();
    unawaited(drainWidget());
  }

  Future<void> _tz = Future.value();

  /// Sync, reminders, the daily backup and the widget: started after a good
  /// load, or once the unreadable-data screen is answered.
  void _startServices() {
    unawaited(_startSync());
    unawaited(refreshNotify());
    _scheduleAlerts();
    _maybeAutoBackup();
    WidgetBridge.push(() => s);
  }

  // ---------- clock ----------
  // The screen shows minutes (the top-bar clock, MIN LEFT, LIVE), so it is
  // redrawn on each minute boundary, and not at all while the app is in the
  // background. Calendar sync runs every 10 minutes, also only in front.

  bool _foreground = true;

  void _startClock() {
    _tick?.cancel();
    if (headless || !_foreground) {
      _syncTimer?.cancel();
      _syncTimer = null;
      return;
    }
    final now = DateTime.now();
    final toNext = 60000 - (now.second * 1000 + now.millisecond) + 50;
    _tick = Timer(Duration(milliseconds: toNext), () {
      _onTick();
      _startClock();
    });
    // Made once, not every minute: re-making it each tick reset its
    // 10 minutes, so it never fired.
    if (_syncTimer?.isActive != true) _syncTimer = Timer.periodic(const Duration(minutes: 10), (_) => sync.run());
  }

  /// The app went to the background: stop the clock and sync, save now.
  void paused() {
    if (!_foreground) return;
    _foreground = false;
    lock.paused();
    _tick?.cancel();
    _syncTimer?.cancel();
    unawaited(flush());
  }

  /// First sync after launch; for Google, quietly restores the last sign-in first.
  Future<void> _startSync() async {
    await _tz;
    await sync.start();
  }

  /// Saves land in order; a failed or stuck one is reported and skipped past.
  final _saves = SaveChain();
  Timer? _writeTimer;

  /// Saves soon: a burst of changes (a drag, several ticks, a sync merge)
  /// becomes one encode and one disk write instead of one per change.
  void _scheduleWrite() {
    if (_file == null || noWrite || held) return;
    _writeTimer?.cancel();
    _writeTimer = Timer(_kWriteDelay, _write);
  }

  /// Writes any change still waiting, and resolves once it's on disk.
  Future<void> flush() {
    if (_writeTimer?.isActive ?? false) {
      _writeTimer!.cancel();
      return _write();
    }
    return _saves.idle;
  }

  /// Saves the data as it is now. True once it's on disk; false if this save
  /// failed or was given up on. Never fails.
  Future<bool> _write() {
    _writeTimer?.cancel();
    final f = _file;
    if (f == null || held) return Future.value(!held);
    var saved = false;
    // The snapshot is taken now; the encoding runs off the UI thread. Named
    // on the timeline so profile builds show what the UI thread still pays.
    final text = Timeline.timeSync('save: hand-off', () => encodeInBackground(s))
      ..ignore(); // a failed encode is reported by the save below, not as uncaught
    // Writes are chained so they land in order; tmp + rename keeps the file
    // whole. Each save is the whole state, so one that fails or is given up
    // on loses nothing the next one doesn't write.
    return _saves
        .add(
          (givenUp) async {
            final body = await text;
            if (givenUp()) return; // too late: a newer save has the file now
            saved = await writeSaveFile(f, body, givenUp);
          },
          (e, st) {
            errorLog.record('save', e, st);
            // Still on screen and in memory: RETRY writes what's there now.
            showToast('Could not save · ${saveFailReason(e)}', ToastAction('RETRY', () => unawaited(_write())));
          },
        )
        .then((_) => saved);
  }

  void save() {
    _moneyRev++; // any change makes cached money figures stale, written or not
    if (noWrite || held) return;
    if (headless) {
      _write(); // the widget worker may be stopped any moment: write now
      return; // and it pushes the widget itself once its batch is saved
    }
    _scheduleWrite();
    _scheduleAlerts();
    WidgetBridge.push(() => s);
    _maybeAutoBackup();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _syncTimer?.cancel();
    _writeTimer?.cancel();
    _toastTimer?.cancel();
    _alertsDebounce?.cancel();
    lock.dispose();
    sync.dispose();
    super.dispose();
  }

  // ---------- toast + undo ----------
  void showToast(String text, [ToastAction? action]) {
    toast = ToastMsg(text, action, ++_toastSeq);
    _toastTimer?.cancel();
    _toastTimer = Timer(Duration(milliseconds: action != null ? 5000 : 2600), () {
      toast = null;
      notifyListeners();
      if (_toastNext case final next?) {
        _toastNext = null;
        showToast(next);
      }
    });
    notifyListeners();
  }

  /// Waiting for the toast on screen to finish (see [showToastNext]).
  String? _toastNext;

  /// Shows [text] once a toast with an action (UNDO) has had its full time,
  /// instead of cutting it short; at once when there's none.
  void showToastNext(String text) {
    if (toast?.action != null) {
      _toastNext = text;
    } else {
      showToast(text);
    }
  }

  void runToastAction() {
    final a = toast?.action;
    toast = null;
    _toastNext = null; // it was about what's being undone
    _toastTimer?.cancel();
    notifyListeners();
    a?.fn();
  }

  /// What UNDO puts back, copied before an edit. Object copies, not JSON:
  /// encoding everything here cost 3-5 ms on the PC (17-23 ms on the phone)
  /// on every tap. Named on the timeline so profile builds show its cost.
  UndoSnap snap() => Timeline.timeSync('undo: snap', () => UndoSnap.of(s));

  /// Saves, redraws, and offers UNDO back to [snapshot]. An edit updates the
  /// screen in place: no epoch bump, so the tab doesn't blank out and replay
  /// its flip-in (that's for moving to another day, month or tab).
  void commit(UndoSnap snapshot, String msg) {
    save();
    showToast(
      msg,
      ToastAction('UNDO', () {
        sync.cancelPush();
        snapshot.restoreInto(s);
        if (activeCat != null && !s.lines.any((l) => l.id == activeCat)) activeCat = null;
        save();
        showToast('Undone');
      }),
    );
  }

  // ---------- navigation ----------
  void switchTab(String name) {
    if (name == 'add') {
      openForm(null);
      return;
    }
    if (name == tab) return;
    tab = name;
    editing = null;
    draft = null;
    draftTask = null;
    // No boardEpoch++: going back to a tab only fades it in (TabStack). Its
    // rows flip in on the first visit, and again only when what it shows
    // changed (the day, the view, a filter, an edit).
    notifyListeners();
  }

  void openForm(Event? view) {
    if (view != null) {
      draft = null;
      draftTask = null;
    }
    editing = view;
    formSeq++;
    tab = 'add';
    notifyListeners();
  }

  void setSel(String day) {
    if (day == sel) return;
    sel = day;
    showDone = false;
    boardEpoch++;
    notifyListeners();
  }

  void shiftDay(int n) => setSel(dstr(addDays(dms(sel), n)));

  String get boardView => s.settings.view;

  /// The Today tab: 'day' | 'week'. Shares the selected day with the board.
  String todayView = 'day';

  void setTodayView(String v) {
    if (v == todayView) return;
    todayView = v;
    boardEpoch++;
    notifyListeners();
  }

  void setBoardView(String v) {
    if (v == s.settings.view) return;
    s.settings.view = v;
    save();
    boardEpoch++;
    notifyListeners();
  }

  void toggleCat(String id) {
    activeCat = activeCat == id ? null : id;
    boardEpoch++;
    notifyListeners();
  }

  void showLine(String id) {
    activeCat = id;
    switchTab('board');
  }

  void toggleAllDay() {
    showAllDay = !showAllDay;
    boardEpoch++;
    notifyListeners();
  }

  void toggleDone() {
    showDone = !showDone;
    notifyListeners();
  }

  void _onTick() {
    final t = todayStr();
    if (t != _lastToday) {
      if (sel == _lastToday) sel = t;
      _lastToday = t;
      showDone = false; // a new day starts with the finished departures folded away
      _scheduleAlerts(); // a new day of daily summaries (and what's overdue)
    }
    clockRev++;
    _checkAlerts();
    notifyListeners();
  }

  /// Called when the app comes back to the foreground.
  void resumed() {
    _foreground = true;
    lock.resumed();
    _startClock();
    _onTick();
    if (held) return;
    unawaited(refreshNotify());
    _scheduleAlerts();
    autoClearCompleted();
    _maybeAutoBackup();
    WidgetBridge.push(() => s);
    if (nowMs() - s.settings.lastSync > 120000) sync.run();
    drainWidget();
  }

  // Cross-mixin contracts resolved on AppState.
  Line lineOf(String id);
  bool readOnly(Event ev);
  Event? masterOf(Event view);
  bool isGoogleEvent(Event ev);
  void _checkAlerts();
  void _scheduleAlerts();
  Future<void> refreshNotify();
  void applySync(String mode, List<String> urls, String clientId, {bool removeOld = false});
  Task? taskById(String id);
  List<Event> linkedEvents(String taskId);
  Task? taskOfEvent(Event ev);
  bool linkDone(Task t, String day);
  String? _markDone(String id, bool done, {int? at});
  void _taskFollows(Task t, Event ev, [Event? before]);
  void _maybeAutoBackup();
  Future<void> drainWidget();
  void handleWidgetLaunch(WidgetLaunch m);
  String cash(int minor, {bool sign = false, bool compact = false});
  String _txnMsg(Txn t);
  MonthStats stats([int? month]);
  Map<String, int> balancesNow();
  Map<String, LowBalance> lowBalances();
  NetWorthSummary netWorthSummaryFor([int? month]);
  void saveTxn(Txn t);
  void applyDefaultTaskReminder(Task t);
  int autoClearCompleted();
  String get effectiveSpendAcct;
  void applyMoneyLaunchPrefs();
}

/// Application state composed of cohesive domain mixins.
class AppState extends _AppStateBase
    with _StoreWidget, _StoreData, _StoreEvents, _StoreTasks, _StoreMoney, _StoreTemplates {
  AppState(super.alerts, super.google);

  /// What the main screens show besides the data itself. A screen that
  /// selects this rebuilds on every save, each minute, and when the day, tab,
  /// view, filters or folds change; not for toasts, the lock or sync status.
  Object get viewSig => (
    dataRev,
    clockRev,
    boardEpoch,
    (sel, tab, todayView, activeCat, showAllDay, showDone),
    (moneyMonth, starOnly, showCompleted, taskSort, todayAmountsHidden, use24h),
  );
}
