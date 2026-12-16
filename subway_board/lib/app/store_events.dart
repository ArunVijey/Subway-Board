// Lines, board events, settings toggles, and local notification reminders.
part of 'store.dart';

mixin _StoreEvents on _AppStateBase {
  // ---------- lines ----------
  @override
  Line lineOf(String id) => s.lineOf(id);

  /// Id the next new line will get ('' when all 8 are used).
  String get nextLineId => kLetters.split('').firstWhere((L) => !s.lines.any((l) => l.id == L), orElse: () => '');

  void saveLine(String? editId, String name, String color, String kw, String label) {
    final sn = snap();
    if (editId != null) {
      final l = lineOf(editId);
      l
        ..name = name
        ..color = color
        ..kw = kw
        ..label = label.trim().isEmpty ? l.id : cleanLabel(label);
    } else {
      final id = nextLineId;
      if (id.isEmpty) return;
      s.lines.add(Line(id: id, name: name, color: color, kw: kw, label: label));
    }
    commit(sn, editId != null ? 'Line updated' : 'Line added');
  }

  /// Drag-reorder on the Lines tab. The first line is the default for new events
  /// (and for imports no keyword matches), and the board's chips follow this order.
  void moveLine(int from, int to) {
    if (from == to || from < 0 || from >= s.lines.length) return;
    final l = s.lines.removeAt(from);
    s.lines.insert(to.clamp(0, s.lines.length), l);
    save();
    notifyListeners();
  }

  void deleteLine(String id) {
    final others = s.lines.where((x) => x.id != id).toList();
    if (others.isEmpty) return;
    final sn = snap();
    for (final e in s.events) {
      if (e.cat == id) e.cat = others.first.id;
    }
    s.lines = others;
    if (activeCat == id) activeCat = null;
    commit(sn, 'Line deleted');
  }

  // ---------- events ----------
  @override
  Event? masterOf(Event view) {
    final id = view.seriesId ?? view.id;
    return s.events.where((e) => e.id == id).firstOrNull;
  }

  @override
  bool readOnly(Event ev) => isRO(s, ev);

  /// Port of saveForm(). Returns an error message, or null when saved.
  String? saveEvent(FormValues f) {
    final view = editing;
    final master = view != null ? masterOf(view) : null;
    if (view != null && master == null) {
      switchTab('board');
      return null;
    }
    if (f.title.isEmpty && !(master != null && isRO(s, master))) return 'Give it a name';
    final sn = snap();
    final Event ev;
    if (master != null && isRO(s, master)) {
      // Read-only (a feed's event): only the line and reminder are ours.
      ev = master.copy()
        ..cat = f.cat
        ..catManual = true
        ..remind = f.remind;
    } else if (master != null) {
      ev = _edited(master, view!, f);
    } else {
      ev = _added(f);
    }
    if (ev.dirty && ev.calId != null) {
      for (final c in s.settings.calendars) {
        if (c.id == ev.calId) c.enabled = true;
      }
    }
    s.events = master != null ? s.events.map((e) => identical(e, master) ? ev : e).toList() : [...s.events, ev];
    final linked = ev.task != null ? taskById(ev.task!) : null;
    if (linked != null && master != null && !isRO(s, master)) _taskFollows(linked, ev, master);
    final made = master == null ? draftTask : null;
    if (made != null) {
      _taskFollows(made, ev);
      ev.task = made.id;
      s.tasks.add(made);
    }
    draftTask = null;
    sel = dstr(f.start);
    tab = 'board';
    editing = null;
    commit(sn, master != null ? 'Saved' : (made != null ? 'Added to board + task' : 'Added to board'));
    if (ev.dirty && google.connected) sync.schedulePush();
    return null;
  }

  /// [master] with the form's values. [view] is the occurrence that was
  /// opened: editing one occurrence of a series moves the whole series.
  Event _edited(Event master, Event view, FormValues f) {
    final ev = master.copy()
      ..title = f.title
      ..loc = f.loc
      ..notes = f.notes
      ..cat = f.cat
      ..allDay = f.allDay
      ..remind = f.remind
      ..catManual = master.catManual || f.cat != master.cat
      ..sample = false;
    if (view.seriesId != null && f.repeat.isNotEmpty) {
      _moveSeries(ev, master, view, f);
    } else {
      ev.start = f.start;
      ev.end = f.end;
    }
    if (master.source != 'gapi') {
      if (f.repeat.isNotEmpty) {
        ev.repeat = Repeat(f.repeat, f.until);
      } else {
        ev.repeat = null;
        ev.exdates = null;
      }
    }
    final changed =
        master.title != ev.title ||
        master.loc != ev.loc ||
        master.notes != ev.notes ||
        master.start != ev.start ||
        master.end != ev.end ||
        master.allDay != ev.allDay;
    if (s.settings.mode == 'api') {
      if (master.source == 'gapi' && changed) {
        ev.dirty = true;
        if (master.notes != ev.notes) ev.dirtyNotes = true;
      } else if (master.source != 'gapi' && f.calId.isNotEmpty) {
        ev
          ..dirty = true
          ..calId = f.calId;
      }
    }
    return ev;
  }

  /// Moves [ev] (a series) by as many days as the edited occurrence [view]
  /// moved, at the form's time; skipped dates move with it.
  void _moveSeries(Event ev, Event master, Event view, FormValues f) {
    final dayShift = ((sod(f.start) - sod(view.start)) / kDay).round();
    final base = DateTime.fromMillisecondsSinceEpoch(addDays(sod(master.start), dayShift));
    if (f.allDay) {
      ev.start = base.millisecondsSinceEpoch;
      ev.end = addDays(ev.start, ((f.end - f.start) / kDay).round().clamp(1, 1 << 30));
    } else {
      final fs = DateTime.fromMillisecondsSinceEpoch(f.start);
      ev.start = DateTime(base.year, base.month, base.day, fs.hour, fs.minute).millisecondsSinceEpoch;
      ev.end = ev.start + (f.end - f.start);
    }
    final shift = mkey(ev.start) - mkey(master.start);
    if (ev.exdates != null && shift != 0) ev.exdates = ev.exdates!.map((k) => k + shift).toList();
  }

  /// A new event from the form (sent to the chosen Google calendar in two-way mode).
  Event _added(FormValues f) {
    final ev = Event(
      id: uid(),
      title: f.title,
      cat: f.cat,
      loc: f.loc,
      notes: f.notes,
      start: f.start,
      end: f.end,
      allDay: f.allDay,
      remind: f.remind,
      catManual: true,
      repeat: f.repeat.isNotEmpty ? Repeat(f.repeat, f.until) : null,
    );
    if (s.settings.mode == 'api' && f.calId.isNotEmpty) {
      ev
        ..dirty = true
        ..calId = f.calId;
      s.settings.defaultCalId = f.calId;
    }
    return ev;
  }

  /// Whether [ev] offers "Still going? · +30 min" now (see [offersStillGoing]).
  bool canStillGo(Event ev, [int? now]) => offersStillGoing(ev, now ?? nowMs(), readOnly: readOnly(ev));

  /// "Still going? · +30 min": the event [occ] (as shown) ends 30 minutes
  /// later. One occurrence of a repeating event is taken out of the series
  /// as a one-off of its own, so the others keep their times.
  void stillGoing(Event occ) {
    final master = masterOf(occ);
    if (master == null || isRO(s, master)) return;
    final sn = snap();
    final times = stillGoingTimes(occ) + 1;
    final Event ev;
    if (occ.seriesId != null && occ.occKey != null) {
      master.exdates = [...?master.exdates, occ.occKey!];
      // Not linked to the series' task: a one-off linked to a repeating
      // task would be moved along with it each time it's ticked off.
      ev = master.copy()
        ..id = uid()
        ..start = occ.start
        ..end = occ.end
        ..repeat = null
        ..exdates = null
        ..key = null
        ..gid = null
        ..calId = null
        ..task = null
        ..dirty = false
        ..dirtyNotes = false
        ..sample = false;
      s.events = [...s.events, ev];
    } else {
      ev = master;
    }
    ev
      ..end = ev.end + kStillGoingStep * kMin
      ..extra['stillGoing'] = times;
    if (ev.source == 'gapi' && s.settings.mode == 'api') ev.dirty = true;
    commit(sn, 'Event extended');
    if (ev.dirty && google.connected) sync.schedulePush();
  }

  /// Whether deleting this event should ask "everywhere or just here".
  @override
  bool isGoogleEvent(Event ev) => ev.source == 'gapi' && ev.gid != null && s.settings.mode == 'api';

  /// Deletes the event open in the form. [choice] answers the confirmation:
  /// repeats: 'one' | 'all'; Google events: 'all' (everywhere) | 'hide'.
  /// [withTask]: also delete the task it was made with (not for 'one').
  void deleteEvent({String? choice, bool withTask = false}) {
    final view = editing;
    if (view == null) return;
    final master = masterOf(view);
    if (master == null) {
      switchTab('board');
      return;
    }
    final sn = snap();
    if (isRO(s, master)) {
      if (master.key != null) s.hidden[master.key!] = 1;
      s.events.remove(master);
    } else if (view.seriesId != null) {
      if (choice == 'one') {
        master.exdates = [...?master.exdates, view.occKey!];
      } else {
        s.events.remove(master);
      }
    } else if (isGoogleEvent(master)) {
      if (choice == 'all') s.pendingDeletes.add({'cal': master.calId ?? master.feed, 'gid': master.gid});
      s.hidden[master.key!] = 1;
      s.events.remove(master);
    } else {
      if (master.key != null) s.hidden[master.key!] = 1;
      s.events.remove(master);
    }
    final tid = master.task;
    final both = withTask && tid != null && choice != 'one' && s.tasks.any((t) => t.id == tid);
    if (both) s.tasks.removeWhere((t) => t.id == tid);
    tab = 'board';
    editing = null;
    commit(sn, both ? 'Event and task deleted' : 'Deleted');
    if (s.pendingDeletes.isNotEmpty && google.connected) sync.schedulePush();
  }

  void clearSamples() {
    final sn = snap();
    s.events.removeWhere((e) => e.sample);
    s.tasks.removeWhere((t) => isDemoId(t.id));
    final m = s.money;
    m.txns.removeWhere((t) => isDemoId(t.id));
    m.accounts.removeWhere((a) => isDemoId(a.id));
    m.goals.removeWhere((g) => isDemoId(g.id));
    m.plans.removeWhere((p) => isDemoId(p.id));
    if (isDemoId(m.defaultAcct)) m.defaultAcct = '';
    commit(sn, 'Samples cleared');
  }

  // ---------- settings ----------
  void setSound(bool v) {
    s.settings.sound = v;
    save();
    notifyListeners();
    if (v) alerts.chime(boarding: false);
  }

  bool systemNotifyEnabled = true;
  bool get notifyOn => s.settings.notify && systemNotifyEnabled;

  @override
  Future<void> refreshNotify() async {
    final ok = await alerts.enabled();
    if (ok != systemNotifyEnabled) {
      systemNotifyEnabled = ok;
      notifyListeners();
    }
  }

  Future<bool> setNotify(bool v) async {
    if (v && !await alerts.requestPermission()) {
      s.settings.notify = false;
      systemNotifyEnabled = false;
      save();
      notifyListeners();
      return false;
    }
    if (v) systemNotifyEnabled = await alerts.enabled();
    s.settings.notify = v;
    save();
    notifyListeners();
    return !v || systemNotifyEnabled;
  }

  void setRemindDefault(int v) {
    s.settings.remindDefault = v;
    save();
    notifyListeners();
  }

  void toggleTodayNet() {
    s.settings.foldTodayNet = !s.settings.foldTodayNet;
    save();
    notifyListeners();
  }

  void toggleHideNet() {
    s.settings.hideNet = !s.settings.hideNet;
    save();
    notifyListeners();
  }

  /// Net worth as the eye by NET WORTH says: the amount, or dots.
  String netCash(int minor, {bool sign = false, bool compact = false}) =>
      s.settings.hideNet ? '${s.money.currency} ••••••' : cash(minor, sign: sign, compact: compact);

  void setHaptics(bool v) {
    s.settings.haptics = v;
    save();
    notifyListeners();
  }

  /// Money notification switches and times ('bills' | 'log' | 'budget').
  void setMoneyAlert(String which, {bool? on, int? minutes}) {
    final st = s.settings;
    switch (which) {
      case 'bills':
        if (on != null) st.billReminders = on;
        if (minutes != null) st.billTime = minutes;
      case 'log':
        if (on != null) st.logReminder = on;
        if (minutes != null) st.logTime = minutes;
      case 'budget':
        if (on != null) st.budgetAlerts = on;
    }
    save();
    notifyListeners();
  }

  void setTheme(String v) {
    s.settings.theme = v;
    save();
    notifyListeners();
  }

  /// The accent picked (null = the Subway yellow), as chosen on the wheel.
  Color? get accentPick => accentFromHex(s.settings.extra['accent']);

  /// Sets the accent everywhere, the widget too. Null resets to yellow. The
  /// pick is saved as lifted (see [Accent.of]).
  void setAccentColor(Color? c) {
    final used = Accent.of(c).base;
    if (c == null) {
      s.settings.extra.remove('accent');
    } else {
      s.settings.extra['accent'] = accentHex(used);
    }
    save();
    notifyListeners();
  }

  /// How much accent the backgrounds, surfaces and highlights take (Settings →
  /// Look & feel → Accent strength). Kept in settings `extra`, so it travels
  /// with backups and exports like the accent; saved only when off default.
  AccentStrength get accentStrength => AccentStrength.saved(s.settings.extra[AccentStrength.key]);

  /// Sets the accent strength; the screens follow at once. A slider calls
  /// this with [persist] false while it is dragged (no write per frame) and
  /// true when let go.
  void setAccentStrength(AccentStrength v, {bool persist = true}) {
    if (v.isNormal) {
      s.settings.extra.remove(AccentStrength.key);
    } else {
      s.settings.extra[AccentStrength.key] = v.toJson();
    }
    if (persist) save();
    notifyListeners();
  }

  /// Dark mode's header wash (the accent fading into black at the top). On
  /// unless turned off; saved only when off, so older builds lose nothing.
  bool get darkWash => s.settings.extra['darkWash'] != false;

  void setDarkWash(bool on) {
    if (on) {
      s.settings.extra.remove('darkWash');
    } else {
      s.settings.extra['darkWash'] = false;
    }
    save();
    notifyListeners();
  }

  /// With App lock on, the widget hides titles, places and amounts. On
  /// unless turned off; saved only when off.
  bool get widgetPrivate => s.settings.extra['widgetPrivate'] != false;

  void setWidgetPrivate(bool on) {
    if (on) {
      s.settings.extra.remove('widgetPrivate');
    } else {
      s.settings.extra['widgetPrivate'] = false;
    }
    save();
    notifyListeners();
  }

  /// First-use hints that are done with: the gesture was used or the hint
  /// closed. Kept in settings `extra`, so older builds ignore them.
  bool hintSeen(String id) => (s.settings.extra['hints'] as List?)?.contains(id) ?? false;

  void seeHint(String id) {
    if (hintSeen(id)) return;
    s.settings.extra['hints'] = [...?(s.settings.extra['hints'] as List?), id];
    save();
    notifyListeners();
  }

  /// Settings → Tips → "Show the hints again".
  void resetHints() {
    if (s.settings.extra.remove('hints') == null) return;
    save();
    notifyListeners();
  }

  /// Applies the sync section. Returns the number of events that would be
  /// orphaned by leaving iCal mode (the caller asks before removing them).
  static const _sourceOf = {'ical': 'ical', 'api': 'gapi'};

  int pendingModeSwitchCount(String mode) {
    final old = _sourceOf[s.settings.mode];
    if (mode == s.settings.mode || old == null) return 0;
    return s.events.where((e) => e.source == old).length;
  }

  @override
  void applySync(String mode, List<String> urls, String clientId, {bool removeOld = false}) {
    final st = s.settings;
    st.feeds = urls.map((u) => st.feeds.where((f) => f.url == u).firstOrNull ?? Feed('f${uid()}', u)).toList();
    st.clientId = clientId.trim();
    if (mode != st.mode) {
      final old = _sourceOf[st.mode];
      if (removeOld && old != null) s.events.removeWhere((e) => e.source == old);
      st
        ..mode = mode
        ..lastSync = 0
        ..lastSyncError = ''
        ..lastSyncMsg = '';
    }
    save();
    notifyListeners();
  }

  int get hiddenCount => s.hidden.length - s.pendingDeletes.length;

  void restoreHidden() {
    // Deletes still waiting to reach Google stay hidden.
    s.hidden = {
      for (final p in s.pendingDeletes)
        if (p is Map) 'g:${p['cal']}|${p['gid']}': 1,
    };
    save();
    notifyListeners();
    if (s.settings.mode != 'none') sync.run(manual: true);
  }

  // ---------- reminders ----------
  int _remindFor(Event ev) => ev.remind ?? s.settings.remindDefault;

  /// Chime while the app is open (when notifications aren't already doing it).
  @override
  void _checkAlerts() {
    if (!s.settings.sound || s.settings.notify) return;
    final now = nowMs();
    for (final ev in occurrences(s, now - kDay, now + 2 * kDay)) {
      if (ev.allDay) continue;
      final r = _remindFor(ev);
      if (r < 0) continue;
      final k1 = '${ev.id}@${ev.start}p', k2 = '${ev.id}@${ev.start}', t = ev.start - r * kMin;
      if (r > 0 && now >= t && now < ev.start && _alerted.add(k1) && now - t < 120000) alerts.chime(boarding: true);
      if (now >= ev.start && now <= ev.end && _alerted.add(k2) && now - ev.start < 120000) {
        alerts.chime(boarding: false);
      }
    }
  }

  @override
  void _scheduleAlerts() {
    if (held) return; // empty data would cancel every reminder
    _alertsDebounce?.cancel();
    _alertsDebounce = Timer(_kAlertsDelay, () async {
      if (!s.settings.notify || !await alerts.enabled()) {
        _keepLowBalSent(nowMs(), const []);
        await alerts.cancelAll();
        return;
      }
      final now = nowMs();
      final list = [..._eventAlerts(now), ..._taskAlerts(now), ..._billAlerts(now), ..._logAlerts(now)];
      _addAnnouncements(list, now);
      _addSummaries(list, now);
      final low = _addLowBalance(list, now);
      final fitted = fitAlerts(list, kMaxScheduledAlerts);
      _keepLowBalSent(now, [
        for (final a in low)
          if (fitted.any((x) => x.kind == kLowBalKind && x.at == a.at && x.title == a.text.title)) a,
      ]);
      await alerts.schedule(fitted, sound: s.settings.sound);
    });
  }

  /// Low-balance warnings, once per bill occurrence, when turned on: at the
  /// bill reminder time on or before the due day (or in a minute when that
  /// has passed). One at the same moment as that bill's "Bill due" heads-up
  /// takes its place, and says when it's due. Follows App lock and Hide amounts.
  List<LowBalanceAlert> _addLowBalance(List<Alert> list, int now) {
    if (!moneyPrefs.lowBalNotify) return const [];
    final cur = s.money.currency;
    final found = lowBalanceAlerts(
      lowBalances().values,
      moneyPrefs.lowBalSent,
      now: now,
      billTime: s.settings.billTime,
      text: (w, at) => lowBalanceText(
        w,
        at,
        cur,
        private: lock.enabled,
        hideAmounts: moneyPrefs.hideAmountsByDefault || s.settings.hideNet,
      ),
    );
    for (final a in found) {
      final bill = lowBalances().values.firstWhere((w) => w.key == a.key).bill;
      list
        ..removeWhere((x) => x.kind == 'money' && x.at == a.at && x.title.endsWith(': ${bill.title}'))
        ..add(Alert(a.at, a.text.title, a.text.body, kind: kLowBalKind));
    }
    return found;
  }

  /// Saves which low-balance notifications are shown or waiting ([scheduled]
  /// made it past the cap; the rest try again next time).
  void _keepLowBalSent(int now, List<LowBalanceAlert> scheduled) {
    final live = {for (final w in lowBalances().values) w.key};
    if (moneyPrefs.putLowBalSent(lowBalanceLedger(moneyPrefs.lowBalSent, scheduled, now, live: live))) {
      _scheduleWrite();
    }
  }

  /// The daily summaries for the next week, when turned on. Worked out now
  /// (a notification can't run code when it fires) and again on every save,
  /// each new day and each return to the app. An evening one at the same
  /// moment as the evening log reminder takes its place (it says whether
  /// anything was logged).
  void _addSummaries(List<Alert> list, int now) {
    final p = summaryPrefs;
    if (!p.morning && !p.evening) return;
    final found = dailySummaries(
      s,
      now: now,
      morningAt: p.morning ? p.morningAt : null,
      eveningAt: p.evening ? p.eveningAt : null,
      style: SummaryStyle(
        private: lock.enabled,
        hideAmounts: moneyPrefs.hideAmountsByDefault,
        use24h: use24h,
        startDay: moneyPrefs.budgetStartDay,
      ),
    );
    for (final d in found) {
      if (d.evening) list.removeWhere((x) => x.kind == 'money' && x.at == d.at && x.title == _kLogTitle);
      list.add(Alert(d.at, d.text.title, d.text.body, kind: 'summary'));
    }
  }

  /// The next week's events: "now boarding" at the reminder, "now departing" at the start.
  List<Alert> _eventAlerts(int now) => [
    for (final ev in occurrences(s, now, now + 7 * kDay))
      if (!ev.allDay)
        if (_remindFor(ev) case final r when r >= 0) ...[
          if (r > 0 && ev.start - r * kMin > now)
            Alert(
              ev.start - r * kMin,
              _boardingTitle(ev),
              'Departs ${fmtT(ev.start, use24h: use24h)}${ev.loc.isNotEmpty ? ' · ${ev.loc}' : ''}',
              boarding: true,
            ),
          if (ev.start > now)
            Alert(
              ev.start,
              'Now departing: ${ev.title}',
              '${lineOf(ev.cat).name} · until ${fmtT(ev.end, use24h: use24h)}',
            ),
        ],
  ];

  /// Platform announcements for the next week's events, when turned on. One
  /// at the same moment as an event's own "Now boarding" reminder takes its
  /// place (one notice, not two; and it follows App lock's privacy).
  void _addAnnouncements(List<Alert> list, int now) {
    if (!calendarPrefs.announce) return;
    final occs = occurrences(s, now, now + 7 * kDay);
    final found = announcements(
      occs,
      now: now,
      lead: calendarPrefs.announceLead,
      muted: calendarPrefs.announceMuted,
      private: lock.enabled,
      use24h: use24h,
      lineOf: lineOf,
    );
    final byOcc = {for (final ev in occs) ev.id: ev};
    for (final a in found) {
      final ev = byOcc[a.occ]!;
      list.removeWhere((x) => x.kind == 'board' && x.boarding && x.at == a.at && x.title == _boardingTitle(ev));
      list.add(Alert(a.at, a.title, a.body, kind: 'announce', color: a.color));
    }
  }

  String _boardingTitle(Event ev) => 'Now boarding: ${ev.title}';

  /// Open tasks' reminders in the next week.
  List<Alert> _taskAlerts(int now) {
    final list = <Alert>[];
    for (final t in s.tasks) {
      if (t.done || t.due.isEmpty) continue;
      final bill = t.isBill ? ' · ${fmtMoney(t.amount, s.money.currency)}' : '';
      for (final r in t.reminders.toSet()) {
        final at = t.remindAt(r);
        if (at == null || at <= now || at > now + 7 * kDay) continue;
        final when = t.time == null
            ? (r == 0 ? 'Due today' : (r == 1440 ? 'Due tomorrow' : 'Due ${dueLabel(t.due, at).toLowerCase()}'))
            : (r == 0
                  ? 'Due now'
                  : 'Due ${r >= 1440 ? dueLabel(t.due, at).toLowerCase() : 'in ${remindLabel(r, timed: true).replaceAll(' before', '')}'}');
        final prio = t.prio == 1 ? '⚑ ' : '';
        list.add(
          Alert(
            at,
            '$when: $prio${t.title}',
            '${lineOf(t.cat).name}$bill${t.time != null && r > 0 ? ' · ${minLabel(t.time!, use24h: use24h)}' : ''}',
            boarding: r > 0,
          ),
        );
      }
    }
    return list;
  }

  /// Bills: a heads-up the morning before and the morning it's due.
  List<Alert> _billAlerts(int now) {
    final st = s.settings;
    if (!st.billReminders) return const [];
    final list = <Alert>[];
    for (final t in s.tasks) {
      if (t.done || !t.isBill || t.due.isEmpty) continue;
      final d0 = dms(t.due);
      for (final (day, word) in [(addDays(d0, -1), 'tomorrow'), (d0, 'today')]) {
        final at = day + st.billTime * kMin;
        if (at <= now || at > now + 7 * kDay) continue;
        list.add(
          Alert(
            at,
            'Bill due $word: ${t.title}',
            '${fmtMoney(t.amount, s.money.currency)}${t.repeat.isNotEmpty ? ' · repeats' : ''} · tick it off in Tasks to log it',
            kind: 'money',
          ),
        );
      }
    }
    return list;
  }

  static const _kLogTitle = 'Anything to log today?';

  /// Evening nudge to log the day's spending (skipped today if something's already logged).
  List<Alert> _logAlerts(int now) {
    final st = s.settings;
    if (!st.logReminder) return const [];
    final list = <Alert>[];
    for (var i = 0; i < 7; i++) {
      final day = addDays(sod(now), i);
      final at = day + st.logTime * kMin;
      if (at <= now) continue;
      if (i == 0 && s.money.txns.any((t) => t.isSpend && t.at >= day && t.at < addDays(day, 1) && t.src.isEmpty)) {
        continue;
      }
      list.add(Alert(at, _kLogTitle, 'Take ten seconds to add today’s spending.', kind: 'money'));
    }
    return list;
  }
}
