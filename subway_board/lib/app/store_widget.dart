// Home-screen widget actions and deep links.
part of 'store.dart';

mixin _StoreWidget on _AppStateBase {
  /// A tap on the home-screen widget: opens that event, the add form for that
  /// day, or that day on TODAY.
  @override
  void handleWidgetLaunch(WidgetLaunch m) {
    instantTab = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => instantTab = false);
    final day = m['day'];
    if (day != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) sel = day;
    switch (m['type']) {
      case 'event':
        final d0 = dms(sel);
        final ev = occurrences(s, d0, addDays(d0, 1)).where((e) => e.id == m['id']).firstOrNull;
        if (ev != null) return openForm(ev);
      case 'add':
        return openForm(null);
      case 'task':
      case 'money':
        tab = m['type'] == 'task' ? 'tasks' : 'money';
        if (tab == 'money' && day != null) moneyMonth = cycleMonth(dms(sel), startDay: moneyPrefs.budgetStartDay);
        editing = null;
        boardEpoch++;
        notifyListeners();
        return;
    }
    tab = 'today';
    editing = null;
    notifyListeners();
  }

  // ---------- home-screen widget actions ----------

  bool _draining = false, _drainAgain = false;

  /// Widget actions already applied to the data in memory. One whose save
  /// failed comes round again: it only needs saving, and applying it again
  /// could bring back a spend deleted or undone since.
  final _appliedAids = <String>{};

  /// The same, in the saved data, for a restart between the save and the ack.
  static const _kAppliedKey = 'widgetApplied';

  /// Applies whatever was done on the widget, saves, refreshes the widget and
  /// only then, if the save succeeded, lets the widget forget it (so nothing is
  /// lost if this copy of the app is closed mid-way or can't save: the next
  /// drain applies or saves it again, harmlessly).
  @override
  Future<void> drainWidget() async {
    if (held || noWrite) return; // left queued until the unreadable-data screen is answered
    if (_draining) {
      _drainAgain = true;
      return;
    }
    _draining = true;
    try {
      for (var i = 0; i < 6; i++) {
        _drainAgain = false;
        final acts = await WidgetBridge.peekActions();
        if (acts.isEmpty) {
          if (!_drainAgain) break;
          continue;
        }
        final ids = [for (final a in acts) '${a['aid']}'];
        final before = s.settings.extra[_kAppliedKey];
        final done = {..._appliedAids, if (before is List) ...before};
        // Saved with what they did, so a new copy of the app knows too. Set
        // first: applying saves. Only this batch: older ones were acknowledged.
        s.settings.extra[_kAppliedKey] = ids;
        applyWidgetActions([
          for (final a in acts)
            if (!done.contains('${a['aid']}')) a,
        ]);
        _appliedAids.addAll(ids);
        final saved = await _write();
        await WidgetBridge.pushNow(s);
        if (!saved) break; // still queued: the next drain tries the save again
        await WidgetBridge.ackActions(ids);
      }
    } finally {
      _draining = false;
    }
  }

  /// Ticks ({type: tick, task, day, done, at}) and quick adds ({type: add,
  /// task?, event?} / {type: txn, txn}) from the widget. Each one checks the
  /// current state first, so applying it twice changes nothing.
  int applyWidgetActions(List<Map<String, Object?>> acts) {
    if (acts.isEmpty || noWrite) return 0;
    final sn = snap();
    var n = 0;
    String? msg;
    final lineIds = s.lines.map((l) => l.id).toSet();
    for (final a in acts) {
      switch (a['type']) {
        case 'tick':
          final t = taskById('${a['task']}');
          if (t == null) continue;
          final day = switch (a['day']) {
            final String d => d,
            _ => todayStr(),
          };
          final m = _tickTo(t, day, a['done'] == true, at: (a['at'] as num?)?.toInt());
          if (m != null) {
            n++;
            msg = m;
          }
        case 'add':
          final t = a['task'] == null ? null : taskFromJson(a['task'], lineIds, s.lines.first.id);
          final ev = a['event'] == null ? null : normEvent(a['event'], lineIds, s.lines.first.id);
          if (t != null && taskById(t.id) == null) {
            s.tasks.add(t);
            n++;
          }
          if (ev != null && !s.events.any((e) => e.id == ev.id)) {
            s.events = [...s.events, ev];
            n++;
          }
          msg = 'Added · ${clip(t?.title ?? ev?.title ?? '', 28)}';
        case 'txn':
          final x = txnFromJson(a['txn'], s.money);
          if (x != null && !s.money.txns.any((y) => y.id == x.id)) {
            s.money.txns.add(x);
            n++;
            msg = _txnMsg(x);
          }
      }
    }
    if (n == 0) return 0;
    if (headless) {
      save();
    } else {
      commit(sn, n == 1 && msg != null ? '$msg · from the widget' : '$n changes from the widget');
    }
    return n;
  }

  /// Sets the task's tick as seen on [day] (its row on the board or under TO
  /// DO) to [want]. A repeating task can't be un-ticked from there, and its
  /// future days wait their turn. Returns the toast text, or null when it
  /// already was that way.
  String? _tickTo(Task t, String day, bool want, {int? at}) {
    if (linkDone(t, day) == want) return null;
    if (!want) return t.repeat.isEmpty ? _markDone(t.id, false) : null;
    if (t.repeat.isNotEmpty && day != t.due && day.compareTo(todayStr()) > 0) return null;
    return _markDone(t.id, true, at: at);
  }
}
