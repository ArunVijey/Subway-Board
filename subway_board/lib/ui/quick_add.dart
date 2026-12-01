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

part 'quick_add_parts.dart';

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
    final kind = _kindOf(q);
    final suggestions = _suggestionsFor(q, kind);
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
            _CloseButton(onTap: () => Navigator.pop(context)),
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
            hintText: _hint(kind),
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
            child: _TitleSuggestions(titles: suggestions, onPick: (s) => _useTitle(q, s)),
          ),
        _parsedChips(q, kind),
        if (_modeDateNote case final note?) _ModeDateNote(note),

        // The controls: every mode gets a plain spend's height (more only
        // when it needs it), and the task and event tools spread to fill it.
        _MatchHeight(
          ghost: ExcludeFocus(child: TickerMode(enabled: false, child: _moneyBody(q, ghost: true))),
          child: KeyedSubtree(key: ValueKey(mode), child: mode == QMode.spend ? _moneyBody(q) : _planBody(q)),
        ),

        if (mode != QMode.spend && _steps.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _StepsEditor(
              steps: _steps,
              color: hexColor(app.lineOf(_lineOf(q)).color),
              onNext: _addStep,
              onRemove: (i) => setState(() {
                final (c, f) = _steps.removeAt(i);
                c.dispose();
                f.dispose();
              }),
            ),
          ),
        if (_showNote)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SheetField(controller: _note, hint: mode == QMode.task ? 'Details' : 'Note', maxLines: 3),
          ),
        SheetBtn(_cta(q, kind), kind: BtnKind.yellow, onTap: _submit),
        if (mode == QMode.spend && app.relay == null && (q.amount != null || _logged > 0))
          _LogAnother(
            text: q.amount != null ? '＋  LOG AND ADD ANOTHER' : '$_logged LOGGED · ADD THE NEXT ONE',
            onTap: q.amount != null ? () => _submit(again: true) : null,
          ),
        if (_text.text.isEmpty && _logged == 0) _ExampleHint(_example(kind)),
      ],
    );
  }

  /// Placeholder in the empty field.
  String _hint(String kind) => switch (mode) {
    QMode.task => 'Submit HW fri 5pm',
    QMode.event => 'Gym tomorrow 6pm for 1h',
    QMode.spend => switch (kind) {
      'income' => 'Salary 50000',
      'transfer' => 'Card bill 2000',
      _ => 'Lunch 180',
    },
  };

  /// Examples under the button until something is typed.
  String _example(String kind) => switch (mode) {
    QMode.task => 'Try “Rent ₹15000 1st monthly”, “Gym every 2 days !1”',
    QMode.event => 'Try “Lab meeting wed 3pm for 90m” or “Dinner fri 8pm ₹1200”',
    QMode.spend => switch (kind) {
      'income' => 'Try “Salary 50000” or “Refund 1.2k yesterday”',
      'transfer' => 'Try “Card bill 2000” or “Savings 5k”',
      _ => 'Try “Metro 40”, “Groceries 1.2k yesterday”, “+5000 refund”',
    },
  };

  /// The button says what will happen: "Add task + event · ₹3,700".
  String _cta(Quick q, String kind) {
    final m = app.s.money;
    final spend = _spendOn(q);
    final money = spend ? ' · ${app.cash(q.amount!)}' : '';
    switch (mode) {
      case QMode.task:
        return _calOn(q) ? 'Add task + event$money' : (spend ? 'Add bill$money' : 'Add task');
      case QMode.event:
        return 'Add to board${_todoOn(q) ? ' + task' : ''}$money';
      case QMode.spend:
        final income = kind == 'income';
        if (q.amount == null) return kind == 'transfer' ? 'Log transfer' : (income ? 'Log income' : 'Log spend');
        if (kind == 'transfer') {
          final mv = _moveOf();
          return 'Move ${app.cash(q.amount!)} · ${m.acctOf(mv.from)?.name ?? ''} → ${m.acctOf(mv.to)?.name ?? ''}';
        }
        final acctName = m.acctOf(_acctOf(q))?.name;
        return '${income ? 'Log income' : 'Log'} ${app.cash(q.amount!)} · ${m.catOf(_catOf(q).cat).name}'
            '${acctName != null ? ' · $acctName' : ''}';
    }
  }

  /// Past titles that start like the one typed (spends and income only).
  List<String> _suggestionsFor(Quick q, String kind) {
    if (mode != QMode.spend || kind == 'transfer' || _text.text.trim().isEmpty) return const [];
    final title = q.title.toLowerCase();
    return _mem(kind == 'income').complete(q.title).where((s) => s.toLowerCase() != title).toList();
  }

  /// What the parser read that no control below shows: for now, the amount
  /// in Money (every other kind has its own control).
  Widget _parsedChips(Quick q, String kind) {
    final chips = <(QKind, String)>[
      if (mode == QMode.spend && q.amount != null)
        (QKind.amount, '${kind == 'income' ? '+' : ''}${app.cash(q.amount!)}'),
    ];
    return AnimatedSize(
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
                  for (final (k, label) in chips) _ParsedChip(key: ValueKey(k), label: label, onClear: () => _drop(k)),
                ],
              ),
            ),
    );
  }

  /// Why the category is what it is, in words (null: nothing to say yet).
  String? _catReason(Quick q, ({String cat, CatWhy? why, int times, String key}) pick) => switch (pick.why) {
    null => 'Your pick',
    CatWhy.history =>
      pick.times > 1
          ? 'What you picked for “${pick.key}” · ${pick.times} times'
          : 'What you picked for “${pick.key}” last time',
    CatWhy.keyword => pick.key == '#' ? 'From the #tag' : 'Matched a keyword of ${app.s.money.catOf(pick.cat).name}',
    CatWhy.fallback => q.title.isEmpty ? null : 'Default category · tap to change',
  };

  // ---------- money: kind, category (or the two accounts), date ----------

  /// [ghost] builds a plain spend, never shown: every mode is at least as
  /// tall as it, so switching modes doesn't make the sheet jump.
  Widget _moneyBody(Quick q, {bool ghost = false}) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final due = _dueOf(q);
    final k = ghost ? 'spend' : _kindOf(q);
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
            if (k != 'transfer') ...[const SizedBox(width: 4), _AllCategories(onTap: ghost ? null : () => _pickCat(q))],
          ],
        ),
      ),
    ];
    if (k == 'transfer') {
      final mv = _moveOf();
      final bal = app.balancesNow();
      top.addAll([
        const _FieldLabel('FROM ACCOUNT'),
        AcctChips(
          m: m,
          selected: mv.from,
          onPick: (id) => setState(() {
            if (id == mv.to) _to = mv.from; // the same one both sides: swap them
            _acct = id;
          }),
        ),
        const _FieldLabel('TO ACCOUNT'),
        AcctChips(
          m: m,
          selected: mv.to,
          onPick: (id) => setState(() {
            if (id == mv.from) _acct = mv.to;
            _to = id;
          }),
        ),
        const SizedBox(height: 4),
        _TransferPreview(
          from: m.acctOf(mv.from),
          to: m.acctOf(mv.to),
          fromBalance: bal[mv.from] ?? 0,
          toBalance: bal[mv.to] ?? 0,
          amount: q.amount ?? 0,
          cash: app.cash,
        ),
      ]);
    } else {
      final pick = ghost ? null : _catOf(q);
      final sel = pick?.cat ?? m.fallbackCat;
      top.addAll([
        const SizedBox(height: 10),
        CatStrip(
          cats: stripOrder(m, income: inc, selected: sel, recent: _mem(inc).recentCats),
          selected: sel,
          tag: pick?.why == CatWhy.history ? 'USUAL' : null,
          onPick: (id) {
            if (ghost) return;
            tick();
            setState(() => _mcat = id);
          },
          onAll: () {
            if (!ghost) _pickCat(q);
          },
        ),
        _CatReasonLine(
          text: pick == null ? 'Default category · tap to change' : _catReason(q, pick),
          unsure: pick?.why == CatWhy.fallback,
        ),
        if (m.accounts.any((a) => !a.archived)) ...[
          _FieldLabel(inc ? 'INTO ACCOUNT' : 'FROM ACCOUNT'),
          AcctChips(
            m: m,
            selected: ghost ? app.effectiveSpendAcct : _acctOf(q),
            onPick: (id) {
              if (!ghost) setState(() => _acct = id);
            },
          ),
        ],
      ]);
    }
    final tools = [
      _Tool(
        due == null ? 'Today' : dueLabel(due, nowMs()),
        SvgIcon('cal', size: 15, color: _toolIconColor(pal, on: due != null)),
        ghost ? null : () => _pickDate(q),
        on: due != null,
        onClear: ghost ? null : () => _drop(QKind.date),
      ),
      _Tool(
        'Note',
        Icon(Icons.notes_rounded, size: 16, color: _toolIconColor(pal, on: _showNote)),
        ghost ? null : () => setState(() => _showNote = !_showNote),
        on: _showNote,
      ),
      if (app.relay == null)
        _Tool('More', Icon(Icons.tune, size: 16, color: pal.ink), ghost ? null : () => _moreMoney(q, k)),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
        Padding(padding: const EdgeInsets.only(top: 12), child: _ToolGrid(tools)),
      ],
    );
  }

  /// Opens the full transaction form with everything filled in.
  void _moreMoney(Quick q, String kind) {
    final host = Navigator.of(context).context; // the tab bar that opened this is gone while typing
    final due = _dueOf(q);
    final move = kind == 'transfer' ? _moveOf() : null;
    final c = _mcatOf(q), a = _acctOf(q), note = _note.text.trim();
    _used = true;
    Navigator.pop(context);
    if (!host.mounted) return;
    openTxnSheet(
      host,
      null,
      title: q.title.trim(),
      amount: q.amount,
      cat: move != null ? null : c,
      type: kind,
      acct: move?.from ?? a,
      to: move?.to,
      note: note,
      at: due == null || due == todayStr() ? null : dms(due) + 13 * kHour,
    );
  }

  // ---------- task / event: when, the tools, and what else it makes ----------

  Widget _planBody(Quick q) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final due = _dueOf(q), time = _timeOf(q);
    final spend = _spendOn(q);
    final also = _alsoChips(q);
    final tools = _planTools(q);
    final cat = spend ? m.catOf(_catOf(q).cat) : null;
    final acct = _acctOf(q);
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
        Padding(padding: const EdgeInsets.only(top: 10), child: _ToolGrid(tools)),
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
            if (cat != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MiniChip(text: '${cat.emoji}  ${cat.name}', color: hexColor(cat.color), onTap: () => _pickCat(q)),
                    if (m.accounts.any((a) => !a.archived))
                      _MiniChip(text: acctText(m, acct), onTap: () => _pickAcct(q)),
                    Text('when paid', style: inter(12, FontWeight.w500, color: pal.label)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The task or event tools: time, reminder and repeat (or length and
  /// repeat), line, priority, star, steps, note, and the full form.
  List<Widget> _planTools(Quick q) {
    final pal = Pal.of(context);
    final time = _timeOf(q);
    final line = app.lineOf(_lineOf(q));
    final prio = _prioOf(q);
    final rep = _repOf(q);
    final dur = _dur ?? q.dur;
    Color ic(bool on) => _toolIconColor(pal, on: on);
    return [
      if (mode == QMode.task) ...[
        _Tool(
          time == null ? 'Time' : minLabel(time, use24h: app.use24h),
          SvgIcon('clock', size: 15, color: ic(time != null)),
          () => _pickTime(q),
          on: time != null,
          onClear: () => _drop(QKind.time),
        ),
        _remindTool(q, pal),
        _Tool(
          rep.isEmpty ? 'Repeat' : repeatLabel(rep),
          SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
          () => _pickRepeat(q),
          on: rep.isNotEmpty,
          onClear: () => _drop(QKind.repeat),
        ),
      ] else ...[
        _Tool(
          dur != null ? _durText(dur) : (app.defaultEventLength != 30 ? _durText(app.defaultEventLength) : 'Length'),
          Icon(Icons.timelapse_rounded, size: 16, color: ic(dur != null)),
          () => _pickLength(q),
          on: dur != null,
          onClear: () => _drop(QKind.dur),
        ),
        _Tool(
          rep.isEmpty ? 'Repeat' : repeatLabel(rep),
          SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
          () => _pickEventRepeat(q),
          on: rep.isNotEmpty,
          onClear: () => _drop(QKind.repeat),
        ),
      ],
      _Tool(
        line.name,
        LineBadge(line, size: 20, fontSize: 10),
        () => _pickLine(q),
        on: _line != null || q.has(QKind.line),
        onClear: () => _drop(QKind.line),
      ),
      if (mode == QMode.task) ...[
        _Tool(
          prio == 0 ? 'Priority' : 'P$prio',
          prio == 0 ? Icon(Icons.outlined_flag_rounded, size: 16, color: pal.ink) : PrioFlag(prio, size: 16),
          () => _pickPrio(q),
          on: prio > 0,
          onClear: () => _drop(QKind.prio),
        ),
        _Tool('Star', SvgIcon(_starOf(q) ? 'star-on' : 'star', size: 15, color: ic(_starOf(q))), () {
          tick();
          setState(() => _star = !_starOf(q));
        }, on: _starOf(q)),
        _Tool('Steps', Icon(Icons.checklist_rounded, size: 16, color: pal.ink), _addStep),
      ],
      _Tool(
        'Note',
        Icon(Icons.notes_rounded, size: 16, color: ic(_showNote)),
        () => setState(() => _showNote = !_showNote),
        on: _showNote,
      ),
      // "More" opens the full form, which the widget's quick-add window doesn't have.
      if (app.relay == null) _Tool('More', Icon(Icons.tune, size: 16, color: pal.ink), () => _morePlan(q)),
    ];
  }

  /// The reminder tool: an explicit pick, else the default reminder time
  /// (untimed tasks with a date), else none.
  Widget _remindTool(Quick q, Pal pal) {
    final due = _dueOf(q), time = _timeOf(q);
    final defRt = app.taskRemindTime;
    final defaultOn = due != null && time == null && defRt != null;
    final usingDefault = _remind == null && defaultOn;
    final on = usingDefault || (_remind?.isNotEmpty ?? false);
    final picked = _remind;
    final text = switch (picked) {
      null => usingDefault ? minLabel(defRt, use24h: app.use24h) : 'Remind',
      [] => 'No reminder',
      [final first, ...final rest] =>
        '${remindLabel(first, timed: time != null)}${rest.isNotEmpty ? ' +${rest.length}' : ''}',
    };
    return _Tool(
      text,
      Icon(
        on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
        size: 16,
        color: _toolIconColor(pal, on: on),
      ),
      () => _pickRemind(q),
      on: on,
      onClear: () => setState(() => _remind = defaultOn ? const [] : null),
    );
  }

  /// "Also": what else this line makes, each a switch.
  List<Widget> _alsoChips(Quick q) {
    final cal = _calOn(q), spend = _spendOn(q), todo = _todoOn(q);
    final time = _timeOf(q);
    final len = _durOf(q);
    return [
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
  }

  /// Opens the full task or event form with everything filled in.
  void _morePlan(Quick q) {
    if (mode == QMode.task) return _more(q);
    final ev = _event(q, q.title.trim());
    final t = _todoOn(q) ? _taskFor(ev, q) : null;
    _used = true;
    Navigator.pop(context);
    app.openDraft(ev, task: t);
  }
}
