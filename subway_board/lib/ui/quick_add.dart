// The + sheet: one line of text becomes a task, an event or a spend. What the
// parser picks up shows as chips you can tap away; the controls below set the
// rest by hand. "Also" makes more than one from the same line: a task with a
// time gets a calendar slot, an amount becomes a spend logged when it's ticked
// off; an event can carry a to-do (and that spend) the same way. All linked.
//
// Spends always show their category and account. The category starts on what
// you picked for the same title before (your history), then a keyword match,
// and it never changes once you've picked one yourself.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/model.dart';
import '../core/money.dart';
import '../core/quick.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'lines.dart' show SheetField;
import 'money.dart';
import 'motion.dart';
import 'pickers.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

/// What was typed when the sheet was closed without adding it (back gesture,
/// ✕, tap outside), put back the next time it opens.
String _draft = '', _draftNote = '';

/// Forgets the kept draft, so each test's sheet starts empty.
@visibleForTesting
void clearQuickDraft() => _draft = _draftNote = '';

Future<void> openQuickAdd(BuildContext context, {QMode? mode}) {
  final app = context.read<AppState>();
  return showSheet<void>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _QuickSheet(mode ?? app.quickDefault, host: context),
    ),
  );
}

class _QuickSheet extends StatefulWidget {
  final QMode mode;

  /// The screen that opened the sheet. Not for opening the next sheet: the
  /// tab bar with the + is taken down while the keyboard is up.
  final BuildContext host;
  const _QuickSheet(this.mode, {required this.host});
  @override
  State<_QuickSheet> createState() => _QuickSheetState();
}

class _QuickSheetState extends State<_QuickSheet> {
  late final AppState app = context.read<AppState>();
  late QMode mode = widget.mode;
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _note = TextEditingController();
  final _ignore = <QKind>{};

  /// For each dropped kind, the words it came from when dropped (null: none
  /// were typed, e.g. a date shortcut untapped). Once those words are gone
  /// or changed, the text is read again for that kind.
  final _ignoredAs = <QKind, String?>{};
  final _steps = <(TextEditingController, FocusNode)>[];
  bool _showNote = false;
  String? _modeDateNote;
  String _lastText = '';

  /// Added (or handed on to the full form): nothing to keep as a draft.
  bool _used = false;

  // Set by hand; these win over what the text says.
  String? _due, _line, _mcat, _acct;
  int? _time, _prio;
  bool? _star;
  List<int>? _remind;
  RepeatPick? _rep;

  // Money: spend, income or transfer, when picked by hand (null = what the
  // text says: "+5000" or "salary" reads as income). [_to] is where a
  // transfer goes; it comes out of [_acct].
  String? _kind, _to;

  // Event: length in minutes and repeat, when picked by hand.
  int? _dur;
  String? _evRep;

  // "Also" switches set by hand; null = follow what the text says.
  bool? _alsoCal, _alsoSpend, _alsoTodo;

  // What past entries say titles mean (built once; cheap enough for thousands).
  late final TitleMemory _memSpend = TitleMemory(app.s.money);
  late final TitleMemory _memIncome = TitleMemory(app.s.money, income: true);
  TitleMemory _mem(bool income) => income ? _memIncome : _memSpend;

  @override
  void initState() {
    super.initState();
    if (_draft.isNotEmpty) {
      _text.value = TextEditingValue(
        text: _draft,
        selection: TextSelection.collapsed(offset: _draft.length),
      );
      _lastText = _draft;
    }
    if (_draftNote.isNotEmpty) {
      _note.text = _draftNote;
      _showNote = true;
    }
    _text.addListener(
      () => setState(() {
        if (_text.text != _lastText) {
          _lastText = _text.text;
          _modeDateNote = null;
          _releaseIgnored();
        }
      }),
    );
    if (app.relay != null) {
      // The widget's window only gets input focus a beat after it opens, so
      // autofocus alone can leave the keyboard down: ask again then.
      Future.delayed(const Duration(milliseconds: 350), () {
        if (!mounted) return;
        _focus.requestFocus();
        SystemChannels.textInput.invokeMethod('TextInput.show');
      });
    }
  }

  @override
  void dispose() {
    _draft = _used
        ? ''
        : _text.text.trim().isEmpty
        ? ''
        : _text.text;
    _draftNote = _used || _draft.isEmpty ? '' : _note.text;
    _text.dispose();
    _focus.dispose();
    _note.dispose();
    for (final (c, f) in _steps) {
      c.dispose();
      f.dispose();
    }
    super.dispose();
  }

  Quick get _q => parseQuick(_text.text, mode, app.s, app.s.money, ignore: _ignore);

  String? _wordsFor(QKind k) =>
      parseQuick(_text.text, mode, app.s, app.s.money).tokens.where((t) => t.kind == k).firstOrNull?.text;

  /// Stops reading [k] from the text (its ✕, or a choice made on the sheet).
  void _ignoreKind(QKind k) {
    _ignoredAs[k] = _wordsFor(k);
    _ignore.add(k);
  }

  /// After an edit: a dropped value whose words were deleted or changed is
  /// read from the text again ("5pm" dropped, then "4pm" typed: 4 PM).
  void _releaseIgnored() {
    if (_ignore.isEmpty) return;
    final toks = parseQuick(_text.text, mode, app.s, app.s.money).tokens;
    for (final k in _ignore.toList()) {
      final now = toks.where((t) => t.kind == k).firstOrNull?.text;
      if (now != _ignoredAs[k]) {
        _ignore.remove(k);
        _ignoredAs.remove(k);
      }
    }
  }

  void _setMode(QMode m) {
    final prev = parseQuick(_text.text, mode, app.s, app.s.money, ignore: _ignore).due;
    final next = _due == null ? parseQuick(_text.text, m, app.s, app.s.money, ignore: _ignore).due : null;
    setState(() {
      mode = m;
      _ignore.clear();
      _ignoredAs.clear();
      _alsoCal = _alsoSpend = _alsoTodo = null;
      if (_due == null && prev != null && next != null && prev != next) {
        final label = dueLabel(next, nowMs());
        _modeDateNote =
            'Date shifted to $label (${m == QMode.spend ? 'past for money' : 'upcoming for ${m == QMode.task ? 'tasks' : 'events'}'})';
      } else {
        _modeDateNote = null;
      }
    });
    _focus.requestFocus();
  }

  // ---------- resolved values ----------
  String? _dueOf(Quick q) => _due ?? q.due;
  int? _timeOf(Quick q) => _time ?? q.time;
  String _lineOf(Quick q) =>
      _line ??
      (mode == QMode.event
          ? quickEventLine(q, app.s, activeCat: app.activeCat)
          : (q.line ?? app.activeCat ?? app.s.lines.first.id));
  bool _starOf(Quick q) => _star ?? q.star;
  int _prioOf(Quick q) => _prio ?? q.prio;
  String _repOf(Quick q) => mode == QMode.event ? _evRepOf(q) : (_rep?.repeat ?? q.repeat ?? '');
  String _evRepOf(Quick q) => _evRep ?? (q.repeat != null && kRepeat.containsKey(q.repeat) ? q.repeat! : '');
  int _durOf(Quick q) => _dur ?? quickEventDur(q, app.s);

  /// A transfer needs two accounts to move between.
  bool get _canMove => app.s.money.liveAccounts.length >= 2;

  /// Money mode: 'spend', 'income' or 'transfer'.
  String _kindOf(Quick q) {
    if (mode != QMode.spend) return 'spend';
    final k = _kind ?? (q.income || _usuallyIncome(q.title) ? 'income' : 'spend');
    return k == 'transfer' && !_canMove ? 'spend' : k;
  }

  bool _incomeOf(Quick q) => _kindOf(q) == 'income';

  /// A title you've logged as income more often than as spending ("Dharanya"
  /// last month) comes up as income again.
  bool _usuallyIncome(String title) {
    if (title.trim().isEmpty) return false;
    final inc = _memIncome.guess(title), sp = _memSpend.guess(title);
    final a = inc.why == CatWhy.history ? inc.times : 0, b = sp.why == CatWhy.history ? sp.times : 0;
    return a > b;
  }

  /// A transfer's two accounts: never the same one.
  ({String from, String to}) _moveOf() {
    final m = app.s.money;
    final live = [for (final a in m.liveAccounts) a.id];
    final said = _saidAccounts();
    // Named in the text: "SBI to cash 2000" (from, to), "to savings" (to only).
    String? saidFrom, saidTo;
    for (final (id, afterTo) in said) {
      if (afterTo) {
        saidTo ??= id;
      } else {
        saidFrom ??= id;
      }
    }
    if (saidFrom != null && saidTo == null && said.length > 1) saidTo = said.firstWhere((x) => x.$1 != saidFrom).$1;
    // With nothing said, money usually moves out of a bank or cash, not a card.
    final notCard = live.where((id) => m.acctOf(id)?.type != 'credit').firstOrNull;
    final from = _acct != null && live.contains(_acct)
        ? _acct!
        : (saidFrom ?? notCard ?? (live.contains(m.newAcct) ? m.newAcct : live.first));
    final to = _to != null && live.contains(_to) && _to != from
        ? _to!
        : (saidTo != null && saidTo != from ? saidTo : live.firstWhere((a) => a != from));
    return (from: from, to: to);
  }

  /// [title] without the account it named ("Uber cash" → "Uber"): the
  /// account is saved on its own. Left as is if nothing else would remain.
  String _bareTitle(String title) {
    var out = title;
    for (final a in app.s.money.liveAccounts) {
      final name = a.name.toLowerCase().trim();
      final first = name.split(RegExp(r'\s+')).first;
      for (final w in {name, if (first.length >= 3) first}) {
        out = out.replaceAll(
          RegExp('(\\s+(from|via|on|in|by))?\\s*\\b${RegExp.escape(w)}\\b', caseSensitive: false),
          ' ',
        );
      }
    }
    out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
    return out.isEmpty ? title : out;
  }

  /// Accounts named in the text, in order, each marked if it came right
  /// after "to" ("sbi to cash"). Matches the full name or its first word
  /// (3+ letters), as a whole word.
  List<(String, bool)> _saidAccounts() {
    final text = ' ${_text.text.toLowerCase()} ';
    final hits = <(int, String, bool)>[];
    for (final a in app.s.money.liveAccounts) {
      final name = a.name.toLowerCase().trim();
      final first = name.split(RegExp(r'\s+')).first;
      for (final w in {name, if (first.length >= 3) first}) {
        final m = RegExp('(^|\\W)(to\\s+)?${RegExp.escape(w)}(?=\\W|\$)').firstMatch(text);
        if (m != null) {
          hits.add((m.start, a.id, m[2] != null));
          break;
        }
      }
    }
    hits.sort((x, y) => x.$1.compareTo(y.$1));
    return [for (final h in hits) (h.$2, h.$3)];
  }

  void _setKind(String k) {
    tick();
    setState(() => _kind = k);
    _focus.requestFocus();
  }

  /// Spends and income: what money category this is and why.
  ({String cat, CatWhy? why, int times, String key}) _catOf(Quick q) {
    final m = app.s.money;
    final income = _incomeOf(q);
    // A pick made for the other side (spend ↔ income) no longer applies.
    if (_mcat != null && m.cats.any((c) => c.id == _mcat && c.income == income)) {
      return (cat: _mcat!, why: null, times: 0, key: '');
    }
    if (q.has(QKind.mcat) && q.mcat != null && m.catOf(q.mcat!).income == income) {
      return (cat: q.mcat!, why: CatWhy.keyword, times: 0, key: '#');
    }
    final g = _mem(income).guess(q.title);
    // A bill nothing is known about goes under Bills, as before.
    if (g.why == CatWhy.fallback && mode != QMode.spend && m.cats.any((c) => c.id == 'bills' && !c.archived)) {
      return (cat: 'bills', why: CatWhy.fallback, times: 0, key: '');
    }
    return (cat: g.cat, why: g.why, times: g.times, key: g.key);
  }

  String _mcatOf(Quick q) => _catOf(q).cat;

  String _acctOf(Quick q) {
    final m = app.s.money;
    if (_acct != null && (_acct!.isEmpty || m.acctOf(_acct!) != null)) return _acct!;
    // An account named in the text ("Lunch 180 cash") beats history.
    final said = _saidAccounts();
    if (said.isNotEmpty) return said.first.$1;
    final inc = _incomeOf(q);
    return _mem(inc).acctFor(q.title, _mcatOf(q), fallbackAcct: inc ? null : app.defaultSpendAcct);
  }

  // ---------- "also" ----------
  /// Task mode: a slot on the board too. On by itself once there's a time.
  bool _calOn(Quick q) => mode == QMode.task && (_alsoCal ?? _timeOf(q) != null);

  /// Task or event: the amount read is logged as a spend when it's ticked off.
  bool _spendOn(Quick q) => mode != QMode.spend && q.amount != null && (_alsoSpend ?? true);

  /// Event mode: a to-do to tick off too (always, when there's a spend).
  bool _todoOn(Quick q) => mode == QMode.event && (_spendOn(q) || (_alsoTodo ?? false));

  Future<void> _toggleCal(Quick q) async {
    tick();
    if (_calOn(q)) return setState(() => _alsoCal = false);
    // A slot needs a time; ask for one first.
    if (_timeOf(q) == null) {
      final cur = (DateTime.now().hour + 1) * 60;
      final x = await pickTime(context, TimeOfDay(hour: (cur ~/ 60) % 24, minute: 0));
      if (x == null || !mounted) return;
      _time = x.hour * 60 + x.minute;
      _ignore.remove(QKind.time);
    }
    setState(() => _alsoCal = true);
  }

  void _toggleSpend(Quick q) {
    tick();
    setState(() => _alsoSpend = !_spendOn(q));
  }

  void _toggleTodo(Quick q) {
    tick();
    setState(() {
      if (_todoOn(q)) {
        _alsoTodo = false;
        if (_spendOn(q)) _alsoSpend = false; // a spend rides on the to-do's tick
      } else {
        _alsoTodo = true;
      }
    });
  }

  List<SubTask> _subs() => [
    for (final (c, _) in _steps)
      if (c.text.trim().isNotEmpty) SubTask(id: uid(), title: c.text.trim()),
  ];

  /// The to-do an event carries: same name, line, day, time and repeat.
  Task _taskFor(Event ev, Quick q) {
    final spend = _spendOn(q);
    final d = DateTime.fromMillisecondsSinceEpoch(ev.start);
    return Task(
      id: uid(),
      title: ev.title,
      cat: ev.cat,
      due: dstr(ev.start),
      time: ev.allDay ? null : d.hour * 60 + d.minute,
      repeat: ev.repeat?.freq ?? '',
      amount: spend ? q.amount! : 0,
      mcat: spend ? _mcatOf(q) : '',
      acct: spend ? _acctOf(q) : '',
    );
  }

  /// The task this line makes (task mode), or null with a nudge.
  Task? _buildTask(Quick q, {bool quiet = false}) {
    final now = nowMs();
    final title = q.title.trim();
    if (title.isEmpty && !quiet) {
      _nudge('Type the task first');
      return null;
    }
    var due = _dueOf(q) ?? '';
    final time = _timeOf(q);
    final repeat = _repOf(q);
    // A time with no day means the next time it comes round.
    if (due.isEmpty && time != null) due = sod(now) + time * kMin > now ? dstr(now) : dstr(addDays(sod(now), 1));
    if (due.isEmpty && (repeat.isNotEmpty || _remind != null)) due = dstr(now);
    final spend = _spendOn(q);
    final task = Task(
      id: uid(),
      title: title,
      notes: clip(_note.text.trim(), 2000),
      cat: _lineOf(q),
      due: due,
      time: due.isEmpty ? null : time,
      star: _starOf(q),
      prio: _prioOf(q),
      repeat: repeat,
      repFromDone: _rep?.fromDone ?? false,
      repUntil: _rep?.until ?? '',
      repLeft: _rep?.left,
      remind: due.isEmpty ? null : _remind,
      amount: spend ? q.amount! : 0,
      mcat: spend ? _mcatOf(q) : '',
      acct: spend ? _acctOf(q) : '',
      subs: _subs(),
    );
    app.applyDefaultTaskReminder(task);
    return task;
  }

  /// How many spends this sheet has logged with "add another".
  int _logged = 0;

  void _submit({bool again = false}) {
    final q = _q;
    final now = nowMs();
    final title = q.title.trim();
    switch (mode) {
      case QMode.task:
        final t = _buildTask(q);
        if (t == null) return;
        final cal = _calOn(q) && t.time != null;
        _used = true;
        Navigator.pop(context);
        app.addLinked(
          task: t,
          event: cal ? app.eventFromTask(t, dur: _durOf(q)) : null,
        );
      case QMode.event:
        if (title.isEmpty) return _nudge('Name the event first');
        final ev = _event(q, title);
        final t = _todoOn(q) ? _taskFor(ev, q) : null;
        _used = true;
        Navigator.pop(context);
        app.addLinked(task: t, event: ev);
      case QMode.spend:
        final amt = q.amount;
        if (amt == null || amt <= 0) return _nudge('Add an amount, like “Lunch 180”');
        final due = _dueOf(q);
        final at = due == null || due == dstr(now) ? now : dms(due) + 13 * kHour;
        final Txn txn;
        if (_kindOf(q) == 'transfer') {
          final mv = _moveOf();
          txn = Txn(
            id: uid(),
            title: title,
            cat: app.s.money.fallbackCat,
            at: at,
            amount: amt,
            type: 'transfer',
            acct: mv.from,
            to: mv.to,
            note: _note.text.trim(),
          );
        } else {
          txn = Txn(
            id: uid(),
            title: _bareTitle(title),
            cat: _mcatOf(q),
            at: at,
            amount: amt,
            income: _incomeOf(q),
            acct: _acctOf(q),
            note: _note.text.trim(),
          );
        }
        if (!again) {
          _used = true;
          Navigator.pop(context);
          app.saveTxn(txn);
          return;
        }
        // Keep going: same day and account, a fresh line and category.
        app.saveTxn(txn);
        tick();
        setState(() {
          _logged++;
          _text.clear();
          _note.clear();
          _showNote = false;
          _mcat = null;
          _ignore.clear();
          _ignoredAs.clear();
        });
        _focus.requestFocus();
    }
  }

  Event _event(Quick q, String title) {
    final now = nowMs();
    final day = _dueOf(q) ?? (app.tab == 'board' ? app.sel : dstr(now));
    final d0 = dms(day);
    final t = _timeOf(q);
    final int start;
    if (t != null) {
      start = d0 + t * kMin;
    } else if (day == dstr(now)) {
      start = (now / 900000).ceil() * 900000;
    } else {
      start = d0 + 9 * kHour;
    }
    final line = _lineOf(q);
    return Event(
      id: uid(),
      title: title,
      cat: line,
      catManual: _line != null || q.has(QKind.line),
      start: start,
      end: start + _durOf(q) * kMin,
      repeat: _evRepOf(q).isEmpty ? null : Repeat(_evRepOf(q)),
      notes: _note.text.trim(),
    );
  }

  void _nudge(String msg) {
    buzz();
    app.showToast(msg);
    _focus.requestFocus();
  }

  void _drop(QKind k) {
    tick();
    setState(() {
      _ignoreKind(k);
      switch (k) {
        case QKind.date:
          _due = null;
        case QKind.time:
          _time = null;
        case QKind.line:
          _line = null;
        case QKind.mcat:
          _mcat = null;
        case QKind.star:
          _star = null;
        case QKind.prio:
          _prio = null;
        case QKind.repeat:
          _rep = null;
          _evRep = null;
        case QKind.dur:
          _dur = null;
        default:
      }
    });
  }

  Future<void> _pickDate(Quick q) async {
    final cur = _dueOf(q);
    final d = await pickDate(
      context,
      DateTime.fromMillisecondsSinceEpoch(cur == null || cur.isEmpty ? sod(nowMs()) : dms(cur)),
    );
    if (d != null) {
      setState(() {
        _due = dstr(d.millisecondsSinceEpoch);
        _ignore.remove(QKind.date);
        _modeDateNote = null;
      });
    }
  }

  Future<void> _pickTime(Quick q) async {
    final cur = _timeOf(q) ?? (DateTime.now().hour + 1) * 60;
    final x = await pickTime(context, TimeOfDay(hour: (cur ~/ 60) % 24, minute: cur % 60));
    if (x != null) {
      setState(() {
        _time = x.hour * 60 + x.minute;
        _ignore.remove(QKind.time);
      });
    }
  }

  Future<void> _pickLine(Quick q) async {
    final x = await pickOption<String>(context, 'Line', [
      for (final l in app.s.lines) (l.id, '${l.label} · ${l.name}'),
    ], _lineOf(q));
    if (x != null) setState(() => _line = x);
  }

  Future<void> _pickCat(Quick q) async {
    final income = _incomeOf(q);
    final x = await pickMoneyCat(context, income: income, current: _mcatOf(q), recent: _mem(income).recentCats);
    if (x != null && mounted) setState(() => _mcat = x);
  }

  Future<void> _pickAcct(Quick q) async {
    final x = await pickAccount(context, app.s.money, _acctOf(q), title: _incomeOf(q) ? 'Into account' : 'Pay from');
    if (x != null && mounted) setState(() => _acct = x);
  }

  Future<void> _pickRepeat(Quick q) async {
    final x = await pickRepeat(
      context,
      repeat: _repOf(q),
      fromDone: _rep?.fromDone ?? false,
      until: _rep?.until ?? '',
      left: _rep?.left,
      due: _dueOf(q) ?? '',
    );
    if (x == null || !mounted) return;
    setState(() {
      _rep = x;
      _ignoreKind(QKind.repeat); // the sheet's choice replaces what the text said
    });
  }

  Future<void> _pickLength(Quick q) async {
    const opts = [
      (15, '15 min'),
      (30, '30 min'),
      (45, '45 min'),
      (60, '1 hr'),
      (90, '1 hr 30 min'),
      (120, '2 hr'),
      (180, '3 hr'),
      (240, '4 hr'),
    ];
    final cur = _durOf(q);
    final x = await pickOption<int>(context, 'Length', [
      ...opts,
      if (!opts.any((o) => o.$1 == cur)) (cur, _durText(cur)),
    ], cur);
    if (x == null || !mounted) return;
    setState(() {
      _dur = x;
      _ignore.remove(QKind.dur);
    });
  }

  Future<void> _pickEventRepeat(Quick q) async {
    final x = await pickOption<String>(context, 'Repeat', [
      for (final e in kRepeatLabels.entries) (e.key, e.value),
    ], _evRepOf(q));
    if (x == null || !mounted) return;
    setState(() {
      _evRep = x;
      _ignoreKind(QKind.repeat); // the sheet's choice replaces what the text said
    });
  }

  Future<void> _pickRemind(Quick q) async {
    final timed = _timeOf(q) != null;
    final x = await pickReminders(
      context,
      _remind ?? const [0],
      timed: timed,
      dayTime: minLabel(app.taskRemindTime ?? kTaskDayBase, use24h: app.use24h),
    );
    if (x == null || !mounted) return;
    setState(() {
      _remind = x;
      if (_dueOf(q) == null && x.isNotEmpty) _due = todayStr();
    });
  }

  Future<void> _pickPrio(Quick q) async {
    final x = await pickOption<int>(context, 'Priority', const [
      (1, '🔴  P1 · do first'),
      (2, '🟠  P2'),
      (3, '🔵  P3'),
      (0, 'None'),
    ], _prioOf(q));
    if (x != null && mounted) {
      setState(() {
        _prio = x;
        _ignoreKind(QKind.prio);
      });
    }
  }

  void _addStep() {
    tick();
    final c = TextEditingController(), f = FocusNode();
    setState(() => _steps.add((c, f)));
    WidgetsBinding.instance.addPostFrameCallback((_) => f.requestFocus());
  }

  /// Opens the full task editor with everything filled in.
  void _more(Quick q) {
    final t = _buildTask(q, quiet: true)!;
    final cal = _calOn(q) && t.time != null;
    final host = Navigator.of(context).context; // the tab bar that opened this is gone while typing
    _used = true;
    Navigator.pop(context);
    if (host.mounted) openTaskSheet(host, null, draft: t, onBoard: cal);
  }

  /// Puts a past title in place of what's typed so far, keeping the amount and date.
  void _useTitle(Quick q, String title) {
    tick();
    final t = _text.text;
    final i = q.title.isEmpty ? -1 : t.toLowerCase().indexOf(q.title.toLowerCase());
    final next = i >= 0 ? t.replaceRange(i, i + q.title.length, title) : '$title $t';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final q = _q;
    final now = nowMs();
    final m = app.s.money;
    final due = _dueOf(q), time = _timeOf(q);
    final line = app.lineOf(_lineOf(q));
    final prio = _prioOf(q);
    final rep = _repOf(q);
    final kind = _kindOf(q);
    final onBg = pal.onBg;
    final onFg = pal.onFg;

    // Show parsed tokens that do not already have a dedicated active state chip
    // in the sheet controls below (avoiding duplicate chips).
    final dur = mode == QMode.spend ? null : (_dur ?? q.dur);
    final chips = <(QKind, String, Widget?)>[];
    if (mode == QMode.spend && q.amount != null) {
      chips.add((QKind.amount, '${kind == 'income' ? '+' : ''}${app.cash(q.amount!)}', null));
    }

    final hint = switch (mode) {
      QMode.task => 'Submit HW fri 5pm',
      QMode.event => 'Gym tomorrow 6pm for 1h',
      QMode.spend => switch (kind) {
        'income' => 'Salary 50000',
        'transfer' => 'Card bill 2000',
        _ => 'Lunch 180',
      },
    };
    final cal = _calOn(q), spend = _spendOn(q), todo = _todoOn(q);
    final money = spend ? ' · ${app.cash(q.amount!)}' : '';
    final income = kind == 'income';
    final catInfo = (mode == QMode.spend || spend) ? _catOf(q) : null;
    final cat = catInfo == null ? null : m.catOf(catInfo.cat);
    final acct = (mode == QMode.spend || spend) ? _acctOf(q) : '';
    final acctName = m.acctOf(acct)?.name;
    final move = mode == QMode.spend && kind == 'transfer' ? _moveOf() : null;
    final cta = switch (mode) {
      QMode.task => cal ? 'Add task + event$money' : (spend ? 'Add bill$money' : 'Add task'),
      QMode.event => 'Add to board${todo ? ' + task' : ''}$money',
      QMode.spend when move != null =>
        q.amount != null
            ? 'Move ${app.cash(q.amount!)} · ${m.acctOf(move.from)?.name ?? ''} → ${m.acctOf(move.to)?.name ?? ''}'
            : 'Log transfer',
      QMode.spend =>
        q.amount != null
            ? '${income ? 'Log income' : 'Log'} ${app.cash(q.amount!)} · ${cat!.name}${acctName != null ? ' · $acctName' : ''}'
            : (income ? 'Log income' : 'Log spend'),
    };

    // "Also": what else this line makes, each a switch.
    final len = _durOf(q);
    final also = <Widget>[
      if (mode == QMode.task)
        _AlsoChip(
          key: const ValueKey('also-cal'),
          on: cal,
          label: cal && time != null
              ? 'Calendar · ${minLabel(time, use24h: app.use24h)}${len != app.defaultEventLength ? ' · ${_durText(len)}' : ''}'
              : 'Calendar',
          semantics: cal ? 'Also on the calendar, on. Tap to turn off' : 'Also add to the calendar',
          onTap: () => _toggleCal(q),
        ),
      if (mode == QMode.event)
        _AlsoChip(
          key: const ValueKey('also-todo'),
          on: todo,
          label: 'To-do',
          semantics: todo ? 'Also a to-do, on. Tap to turn off' : 'Also add a to-do to tick off',
          onTap: () => _toggleTodo(q),
        ),
      if (mode != QMode.spend && q.amount != null)
        _AlsoChip(
          key: const ValueKey('also-spend'),
          on: spend,
          label: '${app.cash(q.amount!)}${spend ? ' when done' : ' spend'}',
          semantics: spend
              ? 'Also log ${app.cash(q.amount!)} when it is done, on. Tap to turn off'
              : 'Also log ${app.cash(q.amount!)} as a spend when done',
          onTap: () => _toggleSpend(q),
        ),
    ];

    Color ic(bool on) => on ? onFg : pal.ink;

    // One button of the tool grid: fills its cell, icon and label centred.
    // When it holds a value and [onClear] is given, its right end is a ✕ that
    // drops the value (what used to be the parsed chip's ✕).
    Widget tool(String label, Widget icon, VoidCallback? onTap, {bool on = false, VoidCallback? onClear}) {
      final clearable = on && onClear != null;
      final main = Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Pressable(
          scale: .92,
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.snappyDur,
            constraints: const BoxConstraints(minHeight: kMinTap),
            padding: EdgeInsets.fromLTRB(8, 6, clearable ? 40 : 8, 6),
            decoration: BoxDecoration(color: on ? onBg : pal.field, borderRadius: BorderRadius.circular(20)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, maxLines: 1, style: inter(13, FontWeight.w700, color: on ? onFg : pal.ink)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (!clearable) return main;
      return Stack(
        children: [
          main,
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: kMinTap,
            child: Semantics(
              button: true,
              label: 'Clear $label',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  tick();
                  onClear();
                },
                child: Center(child: Icon(Icons.close_rounded, size: 16, color: onFg.withValues(alpha: .7))),
              ),
            ),
          ),
        ],
      );
    }

    // The tools, three to a row; a shorter last row stretches across, so
    // there's never a hole (event mode, the widget's window without More).
    Widget grid(List<Widget> tools) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < tools.length; r += 3)
          Padding(
            padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
            child: Row(
              children: [
                for (var c = r; c < math.min(r + 3, tools.length); c++) ...[
                  if (c > r) const SizedBox(width: 8),
                  Expanded(child: tools[c]),
                ],
              ],
            ),
          ),
      ],
    );

    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(text, style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
    );

    // Why the category is what it is, in words.
    String? why;
    if (catInfo != null) {
      why = switch (catInfo.why) {
        null => 'Your pick',
        CatWhy.history =>
          catInfo.times > 1
              ? 'What you picked for “${catInfo.key}” · ${catInfo.times} times'
              : 'What you picked for “${catInfo.key}” last time',
        CatWhy.keyword => catInfo.key == '#' ? 'From the #tag' : 'Matched a keyword of ${cat!.name}',
        CatWhy.fallback => q.title.isEmpty ? null : 'Default category · tap to change',
      };
    }
    final tag = catInfo?.why == CatWhy.history ? 'USUAL' : null;

    final suggestions = mode == QMode.spend && kind != 'transfer' && _text.text.trim().isNotEmpty
        ? _mem(income).complete(q.title).where((s) => s.toLowerCase() != q.title.toLowerCase()).toList()
        : const <String>[];

    final hasAccts = m.accounts.any((a) => !a.archived);

    // ---------- money: kind, category (or the two accounts), date ----------
    // [ghost] builds a plain spend, never shown: every mode is at least as
    // tall as it, so switching modes doesn't make the sheet jump.
    Widget moneyBody({bool ghost = false}) {
      final k = ghost ? 'spend' : kind;
      final inc = k == 'income';
      final top = <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Segmented<String>(
                    options: [('spend', 'SPEND'), ('income', 'INCOME'), if (_canMove) ('transfer', 'TRANSFER')],
                    value: k,
                    onChanged: ghost ? (_) {} : _setKind,
                    tone: inc ? SegmentedTone.positive : SegmentedTone.neutral,
                  ),
                ),
              ),
              if (k != 'transfer') ...[
                const SizedBox(width: 4),
                Semantics(
                  button: true,
                  label: 'All categories',
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: ghost ? null : () => _pickCat(q),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
                      child: Align(
                        alignment: Alignment.centerRight,
                        widthFactor: 1,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Text('ALL ›', style: cond(14, FontWeight.w800, ls: .1, color: pal.accentInk)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ];
      if (k == 'transfer') {
        final mv = move!;
        final bal = ghost ? const <String, int>{} : app.balancesNow();
        final fromAcct = m.acctOf(mv.from);
        final toAcct = m.acctOf(mv.to);
        final fromBal = bal[mv.from] ?? 0;
        final toBal = bal[mv.to] ?? 0;
        final amt = q.amount ?? 0;
        top.addAll([
          label('FROM ACCOUNT'),
          AcctChips(
            m: m,
            selected: mv.from,
            onPick: (id) => setState(() {
              if (id == mv.to) _to = mv.from; // the same one both sides: swap them
              _acct = id;
            }),
          ),
          label('TO ACCOUNT'),
          AcctChips(
            m: m,
            selected: mv.to,
            onPick: (id) => setState(() {
              if (id == mv.from) _acct = mv.to;
              _to = id;
            }),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        fromAcct?.name.toUpperCase() ?? 'FROM',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cond(10.5, FontWeight.w800, ls: .08, color: pal.label),
                      ),
                      Text(
                        amt > 0 ? '${app.cash(fromBal)} → ${app.cash(fromBal - amt)}' : app.cash(fromBal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cond(
                          13,
                          FontWeight.w800,
                          color: amt > 0 ? pal.red : pal.ink,
                        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(Icons.arrow_forward_rounded, size: 16, color: pal.accentInk),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        toAcct?.name.toUpperCase() ?? 'TO',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cond(10.5, FontWeight.w800, ls: .08, color: pal.label),
                      ),
                      Text(
                        amt > 0 ? '${app.cash(toBal)} → ${app.cash(toBal + amt)}' : app.cash(toBal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: cond(
                          13,
                          FontWeight.w800,
                          color: amt > 0 ? pal.green : pal.ink,
                        ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ]);
      } else {
        final sel = ghost ? m.fallbackCat : catInfo!.cat;
        final w = ghost ? 'Default category · tap to change' : why;
        final unsure = !ghost && catInfo!.why == CatWhy.fallback;
        top.addAll([
          const SizedBox(height: 10),
          CatStrip(
            cats: stripOrder(m, income: inc, selected: sel, recent: _mem(inc).recentCats),
            selected: sel,
            tag: ghost ? null : tag,
            onPick: (id) {
              if (ghost) return;
              tick();
              setState(() => _mcat = id);
            },
            onAll: () {
              if (!ghost) _pickCat(q);
            },
          ),
          // Always takes its line, so the sheet doesn't move as you type.
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Opacity(
                  opacity: w == null ? 0 : 1,
                  child: Icon(
                    unsure ? Icons.help_outline_rounded : Icons.check_rounded,
                    size: 14,
                    color: unsure ? pal.accentInk : pal.label,
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    w ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: inter(12, FontWeight.w500, color: pal.label),
                  ),
                ),
              ],
            ),
          ),
          if (hasAccts) ...[
            label(inc ? 'INTO ACCOUNT' : 'FROM ACCOUNT'),
            AcctChips(
              m: m,
              selected: ghost ? app.effectiveSpendAcct : acct,
              onPick: (id) {
                if (!ghost) setState(() => _acct = id);
              },
            ),
          ],
        ]);
      }
      final tools = [
        tool(
          due == null ? 'Today' : dueLabel(due, now),
          SvgIcon('cal', size: 15, color: ic(due != null)),
          ghost ? null : () => _pickDate(q),
          on: due != null,
          onClear: ghost ? null : () => _drop(QKind.date),
        ),
        tool(
          'Note',
          Icon(Icons.notes_rounded, size: 16, color: ic(_showNote)),
          ghost ? null : () => setState(() => _showNote = !_showNote),
          on: _showNote,
        ),
        if (app.relay == null)
          tool(
            'More',
            Icon(Icons.tune, size: 16, color: pal.ink),
            ghost
                ? null
                : () {
                    final host = Navigator.of(context).context; // the tab bar that opened this is gone while typing
                    final c = _mcatOf(q), a = _acctOf(q), note = _note.text.trim();
                    _used = true;
                    Navigator.pop(context);
                    if (host.mounted) {
                      openTxnSheet(
                        host,
                        null,
                        title: q.title.trim(),
                        amount: q.amount,
                        cat: k == 'transfer' ? null : c,
                        type: k,
                        acct: move?.from ?? a,
                        to: move?.to,
                        note: note,
                        at: due == null || due == todayStr() ? null : dms(due) + 13 * kHour,
                      );
                    }
                  },
          ),
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
          Padding(padding: const EdgeInsets.only(top: 12), child: grid(tools)),
        ],
      );
    }

    // ---------- task / event: when, the tools, and what else it makes ----------
    Widget planBody() {
      final tools = <Widget>[
        if (mode == QMode.task) ...[
          tool(
            time == null ? 'Time' : minLabel(time, use24h: app.use24h),
            SvgIcon('clock', size: 15, color: ic(time != null)),
            () => _pickTime(q),
            on: time != null,
            onClear: () => _drop(QKind.time),
          ),
          Builder(
            builder: (_) {
              final defRt = app.taskRemindTime;
              final defActive = _remind == null && due != null && time == null && defRt != null;
              final remindOn = defActive || (_remind?.isNotEmpty == true);
              final remindText = _remind != null
                  ? (_remind!.isEmpty
                        ? 'No reminder'
                        : '${remindLabel(_remind!.first, timed: time != null)}${_remind!.length > 1 ? ' +${_remind!.length - 1}' : ''}')
                  : (defActive ? minLabel(defRt, use24h: app.use24h) : 'Remind');
              return tool(
                remindText,
                Icon(
                  remindOn ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                  size: 16,
                  color: ic(remindOn),
                ),
                () => _pickRemind(q),
                on: remindOn,
                onClear: () =>
                    setState(() => _remind = (due != null && time == null && defRt != null) ? const [] : null),
              );
            },
          ),
          tool(
            rep.isEmpty ? 'Repeat' : repeatLabel(rep),
            SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
            () => _pickRepeat(q),
            on: rep.isNotEmpty,
            onClear: () => _drop(QKind.repeat),
          ),
        ] else ...[
          tool(
            dur != null ? _durText(dur) : (app.defaultEventLength != 30 ? _durText(app.defaultEventLength) : 'Length'),
            Icon(Icons.timelapse_rounded, size: 16, color: ic(dur != null)),
            () => _pickLength(q),
            on: dur != null,
            onClear: () => _drop(QKind.dur),
          ),
          tool(
            rep.isEmpty ? 'Repeat' : repeatLabel(rep),
            SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
            () => _pickEventRepeat(q),
            on: rep.isNotEmpty,
            onClear: () => _drop(QKind.repeat),
          ),
        ],
        tool(
          line.name,
          LineBadge(line, size: 20, fontSize: 10),
          () => _pickLine(q),
          on: _line != null || q.has(QKind.line),
          onClear: () => _drop(QKind.line),
        ),
        if (mode == QMode.task) ...[
          tool(
            prio == 0 ? 'Priority' : 'P$prio',
            prio == 0 ? Icon(Icons.outlined_flag_rounded, size: 16, color: pal.ink) : PrioFlag(prio, size: 16),
            () => _pickPrio(q),
            on: prio > 0,
            onClear: () => _drop(QKind.prio),
          ),
          tool('Star', SvgIcon(_starOf(q) ? 'star-on' : 'star', size: 15, color: _starOf(q) ? pal.onFg : pal.ink), () {
            tick();
            setState(() => _star = !_starOf(q));
          }, on: _starOf(q)),
          tool('Steps', Icon(Icons.checklist_rounded, size: 16, color: pal.ink), _addStep),
        ],
        tool(
          'Note',
          Icon(Icons.notes_rounded, size: 16, color: ic(_showNote)),
          () => setState(() => _showNote = !_showNote),
          on: _showNote,
        ),
        // "More" opens the full form, which the widget's quick-add window doesn't have.
        if (app.relay == null)
          tool('More', Icon(Icons.tune, size: 16, color: pal.ink), () {
            if (mode == QMode.task) return _more(q);
            final ev = _event(q, q.title.trim());
            final t = _todoOn(q) ? _taskFor(ev, q) : null;
            _used = true;
            Navigator.pop(context);
            app.openDraft(ev, task: t);
          }),
      ];
      return Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: DatePresets(
              value: due,
              onPick: (d) => setState(() {
                _due = due == d ? null : d;
                if (_due == null) {
                  _ignoreKind(QKind.date);
                } else {
                  _ignore.remove(QKind.date);
                }
              }),
              onMore: () => _pickDate(q),
              oneLine: true,
            ),
          ),
          // Events nearly always need a time: the usual ones, one tap each.
          if (mode == QMode.event)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _TimePresets(
                value: time,
                use24h: app.use24h,
                onOther: () => _pickTime(q),
                onPick: (t) => setState(() {
                  _time = time == t ? null : t;
                  if (_time == null) {
                    _ignoreKind(QKind.time);
                  } else {
                    _ignore.remove(QKind.time);
                  }
                }),
              ),
            ),
          Padding(padding: const EdgeInsets.only(top: 10), child: grid(tools)),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (also.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      ExcludeSemantics(
                        child: Text('ALSO', style: cond(13, FontWeight.w800, ls: .12, color: pal.label)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: also)),
                    ],
                  ),
                ),
              // A bill: which category it's logged under and which account pays.
              if (spend && cat != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MiniChip(
                        text: '${cat.emoji}  ${cat.name}',
                        color: hexColor(cat.color),
                        onTap: () => _pickCat(q),
                      ),
                      if (hasAccts) _MiniChip(text: acctText(m, acct), onTap: () => _pickAcct(q)),
                      Text('when paid', style: inter(12, FontWeight.w500, color: pal.label)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Segmented<QMode>(
                  options: const [(QMode.task, 'TASK'), (QMode.event, 'EVENT'), (QMode.spend, 'MONEY')],
                  value: mode,
                  onChanged: _setMode,
                  tone: SegmentedTone.accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: 'Close',
              excludeSemantics: true,
              child: Pressable(
                scale: .85,
                onTap: () => Navigator.pop(context),
                child: SizedBox(
                  width: kMinTap,
                  height: kMinTap,
                  child: Center(
                    child: Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: pal.btn, shape: BoxShape.circle),
                      child: Icon(Icons.close_rounded, size: 18, color: pal.ink),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _text,
          focusNode: _focus,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          maxLines: null,
          style: inter(23, FontWeight.w700, color: pal.ink),
          cursorColor: kYellow,
          decoration: InputDecoration(
            hintText: hint,
            hintMaxLines: 1,
            hintStyle: inter(23, FontWeight.w700, color: pal.placeholder),
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
          ),
        ),
        // Past titles that start the same way: one tap fills it in (and its category).
        if (suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(16) + 32,
              child: ListView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                children: [
                  for (final s in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Pressable(
                        scale: .92,
                        onTap: () => _useTitle(q, s),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: kMinTap),
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: pal.label.withValues(alpha: .45)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.history_rounded, size: 15, color: pal.label),
                                  const SizedBox(width: 5),
                                  Text(s, style: inter(13, FontWeight.w600, color: pal.ink)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        AnimatedSize(
          duration: Motion.snappyDur,
          curve: Motion.snappy,
          alignment: Alignment.topLeft,
          child: chips.isEmpty
              ? const SizedBox(width: double.infinity, height: 6)
              : Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (k, label, icon) in chips)
                        _ParsedChip(key: ValueKey(k), label: label, icon: icon, onClear: () => _drop(k)),
                    ],
                  ),
                ),
        ),
        if (_modeDateNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 15, color: pal.accentInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(_modeDateNote!, style: inter(12.5, FontWeight.w600, color: pal.label)),
                ),
              ],
            ),
          ),

        // The controls: every mode gets a plain spend's height (more only
        // when it needs it), and the task and event tools spread to fill it.
        _MatchHeight(
          ghost: ExcludeFocus(child: TickerMode(enabled: false, child: moneyBody(ghost: true))),
          child: KeyedSubtree(key: ValueKey(mode), child: mode == QMode.spend ? moneyBody() : planBody()),
        ),

        if (mode != QMode.spend && _steps.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              children: [
                for (final (i, (c, f)) in _steps.indexed)
                  Row(
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: hexColor(line.color), width: 2),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: c,
                          focusNode: f,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) => _addStep(),
                          style: inter(15, FontWeight.w500, color: pal.ink),
                          cursorColor: kYellow,
                          decoration: InputDecoration(
                            hintText: 'Step ${i + 1}',
                            hintStyle: inter(15, FontWeight.w500, color: pal.placeholder),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: 'Remove step',
                        excludeSemantics: true,
                        child: Pressable(
                          scale: .8,
                          onTap: () => setState(() {
                            final x = _steps.removeAt(i);
                            x.$1.dispose();
                            x.$2.dispose();
                          }),
                          child: SizedBox(
                            width: kMinTap,
                            height: kMinTap,
                            child: Center(child: Icon(Icons.close, size: 17, color: pal.label)),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (_showNote)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SheetField(controller: _note, hint: mode == QMode.task ? 'Details' : 'Note', maxLines: 3),
          ),
        SheetBtn(cta, kind: BtnKind.yellow, onTap: _submit),
        if (mode == QMode.spend && app.relay == null && (q.amount != null || _logged > 0))
          Center(
            child: Pressable(
              onTap: q.amount != null ? () => _submit(again: true) : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: kMinTap),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Text(
                      q.amount != null ? '＋  LOG AND ADD ANOTHER' : '$_logged LOGGED · ADD THE NEXT ONE',
                      style: cond(15, FontWeight.w800, ls: .08, color: q.amount != null ? pal.accentInk : pal.label),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_text.text.isEmpty && _logged == 0)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              switch (mode) {
                QMode.task => 'Try “Rent ₹15000 1st monthly”, “Gym every 2 days !1”',
                QMode.event => 'Try “Lab meeting wed 3pm for 90m” or “Dinner fri 8pm ₹1200”',
                QMode.spend => switch (kind) {
                  'income' => 'Try “Salary 50000” or “Refund 1.2k yesterday”',
                  'transfer' => 'Try “Card bill 2000” or “Savings 5k”',
                  _ => 'Try “Metro 40”, “Groceries 1.2k yesterday”, “+5000 refund”',
                },
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: inter(12.5, FontWeight.w500, height: 1.45, color: pal.label),
            ),
          ),
      ],
    );
  }
}

/// Lays out `ghost` only to measure it (never painted, touched or read
/// out), then gives `child` at least that height. A child Column with
/// MainAxisSize.min spreads its extra space by its own alignment.
class _MatchHeight extends MultiChildRenderObjectWidget {
  _MatchHeight({required Widget ghost, required Widget child}) : super(children: [ghost, child]);
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMatchHeight();

  @override
  MultiChildRenderObjectElement createElement() => _MatchHeightElement(this);
}

/// The ghost is offstage, like [Offstage]'s child: finders and inspectors skip it.
class _MatchHeightElement extends MultiChildRenderObjectElement {
  _MatchHeightElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if (children.isNotEmpty) visitor(children.last);
  }
}

class _MatchData extends ContainerBoxParentData<RenderBox> {}

class _RenderMatchHeight extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _MatchData>, RenderBoxContainerDefaultsMixin<RenderBox, _MatchData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MatchData) child.parentData = _MatchData();
  }

  RenderBox get _ghost => firstChild!;
  RenderBox get _body => lastChild!;

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    _ghost.layout(BoxConstraints.tightFor(width: w), parentUsesSize: true);
    _body.layout(BoxConstraints(minWidth: w, maxWidth: w, minHeight: _ghost.size.height), parentUsesSize: true);
    (_body.parentData! as _MatchData).offset = Offset.zero;
    size = constraints.constrain(Size(w, _body.size.height));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final w = constraints.maxWidth;
    final g = _ghost.getDryLayout(BoxConstraints.tightFor(width: w));
    final b = _body.getDryLayout(BoxConstraints(minWidth: w, maxWidth: w, minHeight: g.height));
    return constraints.constrain(Size(w, b.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => context.paintChild(_body, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset.zero,
    position: position,
    hitTest: (r, p) => _body.hitTest(r, position: p),
  );

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => visitor(_body);
}

String _durText(int m) => m % 60 == 0 ? '${m ~/ 60} hr' : (m > 60 ? '${m ~/ 60} hr ${m % 60} min' : '$m min');

/// A small rounded chip that opens a picker (a bill's category or account).
/// One line of common start times for an event (scrolls if it must).
class _TimePresets extends StatelessWidget {
  static const times = [9 * 60, 12 * 60, 15 * 60, 18 * 60, 20 * 60];
  final int? value;
  final bool use24h;
  final ValueChanged<int> onPick;

  /// Opens the clock for a time that isn't one of [times].
  final VoidCallback onOther;
  const _TimePresets({required this.value, required this.use24h, required this.onPick, required this.onOther});

  /// "9 AM", "6 PM" (or "09:00" on the 24-hour clock): short enough for one line.
  String _short(int t) =>
      use24h ? minLabel(t, use24h: true) : '${(t ~/ 60 + 11) % 12 + 1} ${t < 12 * 60 ? 'AM' : 'PM'}';

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final v = value;
    final custom = v != null && !times.contains(v);
    Widget chip(String text, bool on, String label, VoidCallback onTap, {Widget? lead, Widget? tail}) => Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: () {
          tick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTap, minWidth: kMinTap),
          child: Center(
            child: AnimatedContainer(
              duration: Motion.snappyDur,
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              decoration: BoxDecoration(color: on ? pal.onBg : pal.field, borderRadius: BorderRadius.circular(10)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ?lead,
                    Text(text, style: inter(13, FontWeight.w700, color: on ? pal.onFg : pal.ink)),
                    ?tail,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final items = <Widget>[
      for (final t in times)
        chip(
          _short(t),
          v == t,
          v == t ? 'At ${minLabel(t, use24h: use24h)}, tap to clear' : 'At ${minLabel(t, use24h: use24h)}',
          () => onPick(t),
        ),
      // Any other time: shown here once picked, and tapping it clears it.
      custom
          ? chip(
              minLabel(v, use24h: use24h),
              true,
              'At ${minLabel(v, use24h: use24h)}, tap to clear',
              () => onPick(v),
              tail: Padding(
                padding: const EdgeInsets.only(left: 5),
                child: Icon(Icons.close_rounded, size: 14, color: pal.onFg),
              ),
            )
          : chip('Other…', false, 'Pick another time', onOther),
    ];
    // Six equal cells across the sheet: all visible, nothing to scroll.
    return Row(
      children: [
        for (final (i, w) in items.indexed) ...[if (i > 0) const SizedBox(width: 6), Expanded(child: w)],
      ],
    );
  }
}

class _MiniChip extends StatelessWidget {
  final String text;
  final Color? color;
  final VoidCallback onTap;
  const _MiniChip({required this.text, required this.onTap, this.color});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final c = color;
    final fg = c == null ? pal.ink : onColor(c);
    return Pressable(
      scale: .92,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c ?? pal.field, borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: inter(13, FontWeight.w700, color: fg)),
            const SizedBox(width: 3),
            Icon(Icons.expand_more_rounded, size: 16, color: c == null ? pal.label : fg.withValues(alpha: .72)),
          ],
        ),
      ),
    );
  }
}

/// An "Also" switch: outlined with a + when off, solid yellow with a tick when on.
class _AlsoChip extends StatelessWidget {
  final bool on;
  final String label, semantics;
  final VoidCallback onTap;
  const _AlsoChip({super.key, required this.on, required this.label, required this.semantics, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fg = on ? pal.onAccent : pal.ink;
    return Semantics(
      button: true,
      toggled: on,
      label: semantics,
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : Motion.snappyDur,
          curve: Motion.snappy,
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          decoration: BoxDecoration(
            color: on ? kYellow : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: on ? kYellow : pal.label.withValues(alpha: .55), width: 1.4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: reduce ? Duration.zero : Motion.snappyDur,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                child: on
                    ? SvgIcon('check', key: const ValueKey('on'), size: 14, color: fg)
                    : Icon(Icons.add, key: const ValueKey('off'), size: 16, color: fg),
              ),
              const SizedBox(width: 6),
              Text(label, style: inter(13.5, FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ParsedChip extends StatelessWidget {
  final String label;
  final Widget? icon;
  final VoidCallback onClear;
  const _ParsedChip({super.key, required this.label, required this.icon, required this.onClear});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final chip = Semantics(
      button: true,
      label: '$label, tap to remove',
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: onClear,
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTap),
          padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
          decoration: BoxDecoration(
            color: kYellow.withValues(alpha: pal.light ? .35 : .16),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kYellow.withValues(alpha: .7), width: 1.2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[icon!, const SizedBox(width: 6)],
              Text(label, style: inter(13.5, FontWeight.w700, color: pal.ink)),
              const SizedBox(width: 4),
              Icon(Icons.close, size: 14, color: pal.label),
            ],
          ),
        ),
      ),
    );
    if (reduce) return chip;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.bouncyDur,
      curve: Motion.bouncy,
      builder: (_, v, child) => Transform.scale(
        scale: .7 + .3 * v,
        child: Opacity(opacity: v.clamp(0.0, 1.0), child: child),
      ),
      child: chip,
    );
  }
}
