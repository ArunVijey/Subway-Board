// The quick-add sheet's state and logic: what was typed and picked by hand,
// what each control resolves to, the pickers, and adding the task, event or spend.
part of 'quick_add.dart';

/// The home-screen widget's window only takes focus a beat after it opens.
const _kRelayFocusDelay = Duration(milliseconds: 350);

/// "Custom…" in the Length list: pick an end time instead.
const _kCustomLength = -1;

mixin _QuickSheetLogic on State<_QuickSheet> {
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

  // What past entries say titles mean (kept by the app between sheets).
  TitleMemory get _memSpend => app.titleMemory();
  TitleMemory get _memIncome => app.titleMemory(income: true);
  TitleMemory _mem(bool income) => income ? _memIncome : _memSpend;

  @override
  void initState() {
    super.initState();
    // The height-measuring copy of the spend form is built a frame later:
    // the sheet is still below the screen then, and the first frame has
    // enough to do (on the phone it went from 18 ms to under budget).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _measure = true);
    });
    if (widget.bill case final b?) {
      _openOn(b);
    } else if (_draft.isNotEmpty) {
      _text.value = TextEditingValue(
        text: _draft,
        selection: TextSelection.collapsed(offset: _draft.length),
      );
      _lastText = _draft;
    }
    if (widget.bill == null && _draftNote.isNotEmpty) {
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
      Future.delayed(_kRelayFocusDelay, () {
        if (!mounted) return;
        _focus.requestFocus();
        SystemChannels.textInput.invokeMethod('TextInput.show');
      });
    }
  }

  /// Starts on [b]: its line, and the rest as if picked by hand.
  void _openOn(QuickBill b) {
    _text.value = TextEditingValue(
      text: b.text,
      selection: TextSelection.collapsed(offset: b.text.length),
    );
    _lastText = b.text;
    if (b.mcat.isNotEmpty) _mcat = b.mcat;
    if (b.acct.isNotEmpty) _acct = b.acct;
    if (b.due.isNotEmpty) _due = b.due;
    if (b.repeat.isNotEmpty) _rep = (repeat: b.repeat, fromDone: false, until: '', left: null);
  }

  @override
  void dispose() {
    _keepDraft();
    _text.dispose();
    _focus.dispose();
    _note.dispose();
    for (final (c, f) in _steps) {
      c.dispose();
      f.dispose();
    }
    super.dispose();
  }

  /// What's left typed becomes the draft for next time. A sheet opened on a
  /// bill leaves the draft kept before it alone.
  void _keepDraft() {
    if (widget.bill != null) return;
    _draft = _used
        ? ''
        : _text.text.trim().isEmpty
        ? ''
        : _text.text;
    _draftNote = _used || _draft.isEmpty ? '' : _note.text;
  }

  /// Whether the controls are measured against the spend form yet (see initState).
  bool _measure = false;

  ({String text, QMode mode, String ignore, int rev, String day})? _parsedFor;
  Quick? _parsed;

  /// The text's reading. Build asks for it several times a frame, so it's
  /// kept until the text, mode, dropped chips, data or day change.
  Quick get _q {
    final key = (
      text: _text.text,
      mode: mode,
      ignore: (_ignore.map((k) => k.index).toList()..sort()).join(','),
      rev: app.dataRev,
      day: todayStr(),
    );
    if (_parsed case final q? when key == _parsedFor) return q;
    _parsedFor = key;
    return _parsed = parseQuick(_text.text, mode, app.s, app.s.money, ignore: _ignore);
  }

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
    return _mem(inc).acctFor(q.title, _mcatOf(q), fallbackAcct: inc ? null : app.moneyPrefs.defaultSpendAcct);
  }

  /// Task mode: a line that reads like a spend you've logged before ("lunch
  /// 250"): its usual category, offered as a one-tap switch to MONEY. Null
  /// when there's no amount or the title isn't a past spend (a bill, then).
  String? _spendLike(Quick q) {
    // A repeat makes it a bill, whatever the title was logged as before.
    if (mode != QMode.task || q.amount == null || q.repeat != null || q.title.trim().isEmpty) return null;
    final g = _memSpend.guess(q.title);
    return g.why == CatWhy.history ? g.cat : null;
  }

  /// "Log as spend": MONEY, with the text, that category and its account.
  void _logAsSpend(Quick q, String cat) {
    tick();
    _mcat = cat;
    _acct = _acctOf(q);
    _setMode(QMode.spend);
  }

  /// Money mode: a spend that reads like a bill ("rent 15000 1st monthly",
  /// "netflix 649 every month"): the repeat it gets as a task, offered as a
  /// one-tap switch to TASK. Null without an amount or a repeat word. The
  /// spend itself reads the line as it always has.
  String? _billLike(Quick q, String kind) {
    if (mode != QMode.spend || kind != 'spend' || q.amount == null) return null;
    return parseQuick(_text.text, QMode.task, app.s, app.s.money).repeat;
  }

  /// "Make it a bill": TASK, with the text (so its due day, repeat and amount
  /// make the bill), the category and the account.
  void _makeBill(Quick q) {
    tick();
    final pick = _catOf(q);
    if (pick.why != CatWhy.fallback) _mcat = pick.cat; // a guess from nothing: Bills, as a task decides
    _acct = _acctOf(q);
    _keepAmount(q);
    _setMode(QMode.task);
  }

  /// A plain number that's money in MONEY may be too small for TASK to read
  /// as one ("netflix 49 monthly"): it gets the currency mark, so the bill
  /// keeps its amount.
  void _keepAmount(Quick q) {
    final amt = q.amount;
    if (amt == null || parseQuick(_text.text, QMode.task, app.s, app.s.money).amount == amt) return;
    final words = q.tokens.where((t) => t.kind == QKind.amount).firstOrNull?.text;
    final cur = app.s.money.currency;
    if (words == null || !const ['₹', r'$', '€', '£'].contains(cur)) return;
    final at = RegExp('(^|\\s)${RegExp.escape(words)}(?=\\s|\$)').firstMatch(_text.text);
    if (at == null) return;
    final i = at.start + at[1]!.length;
    final next = _text.text.replaceRange(i, i + words.length, '$cur$words');
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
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

  /// For About → Usage: a chip was dropped, or something picked by hand.
  void _countSave() => health.quickSaved(
    dropped: _ignore.isNotEmpty,
    byHand: [
      _due,
      _line,
      _mcat,
      _acct,
      _time,
      _prio,
      _star,
      _remind,
      _rep,
      _kind,
      _to,
      _dur,
      _evRep,
      _alsoCal,
      _alsoSpend,
      _alsoTodo,
    ].any((x) => x != null),
  );

  void _submit({bool again = false}) {
    final q = _q;
    final now = nowMs();
    final title = q.title.trim();
    switch (mode) {
      case QMode.task:
        final t = _buildTask(q);
        if (t == null) return;
        final cal = _calOn(q) && t.time != null;
        _countSave();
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
        _countSave();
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
        _countSave();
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

  /// When the event starts: the time picked or typed; else, today, the next
  /// quarter hour, and 9 AM on another day.
  int _startOf(Quick q) {
    final now = nowMs();
    final day = _dueOf(q) ?? (app.tab == 'board' ? app.sel : dstr(now));
    final d0 = dms(day);
    final t = _timeOf(q);
    if (t != null) return d0 + t * kMin;
    if (day == dstr(now)) return (now / 900000).ceil() * 900000;
    return d0 + 9 * kHour;
  }

  Event _event(Quick q, String title) {
    final start = _startOf(q);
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
    if (d != null && mounted) {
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
    if (x != null && mounted) {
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
    if (x != null && mounted) setState(() => _line = x);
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
      (300, '5 hr'),
      (360, '6 hr'),
      (480, '8 hr'),
    ];
    final cur = _durOf(q);
    var x = await pickOption<int>(context, 'Length', [
      ...opts,
      if (!opts.any((o) => o.$1 == cur)) (cur, _durText(cur)),
      (_kCustomLength, 'Custom…'),
    ], cur);
    if (x == _kCustomLength && mounted) x = await _pickEnd(q, cur);
    if (x == null || !mounted) return;
    final len = x;
    setState(() {
      _dur = len;
      _ignore.remove(QKind.dur);
    });
  }

  /// Custom length: the end time, from the start. At or before the start
  /// is the next day (10 PM to 2 AM is 4 hr). Null: cancelled.
  Future<int?> _pickEnd(Quick q, int cur) async {
    final start = DateTime.fromMillisecondsSinceEpoch(_startOf(q));
    final end = start.add(Duration(minutes: cur));
    final t = await pickTime(
      context,
      TimeOfDay(hour: end.hour, minute: end.minute),
      helpText: 'ENDS',
    );
    if (t == null) return null;
    return lengthToEnd(start.hour * 60 + start.minute, t.hour * 60 + t.minute);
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
      dayTime: minLabel(app.taskPrefs.taskRemindTime ?? kTaskDayBase, use24h: app.use24h),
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
}
