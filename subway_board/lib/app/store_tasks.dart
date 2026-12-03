// Tasks, task-event links, recurring task rollovers, and quick-add drafts.
part of 'store.dart';

mixin _StoreTasks on _AppStateBase {
  // ---------- tasks ----------

  /// Tasks tab filter: starred only (the line filter is shared with the board's chips).
  bool starOnly = false;
  bool showCompleted = false;

  void toggleStarOnly() {
    starOnly = !starOnly;
    boardEpoch++;
    notifyListeners();
  }

  void toggleCompleted() {
    showCompleted = !showCompleted;
    notifyListeners();
  }

  @override
  Task? taskById(String id) => s.tasks.where((t) => t.id == id).firstOrNull;

  void addTask(Task t) {
    final sn = snap();
    applyDefaultTaskReminder(t);
    s.tasks.add(t);
    commit(sn, t.due.isEmpty ? 'Task added' : 'Task added · ${dueLabel(t.due, nowMs())}');
  }

  /// [onBoard]: true puts the task on the board as a linked event (when it
  /// has a day), false takes that event off; null leaves it as it is.
  void saveTask(Task t, {bool? onBoard}) {
    final sn = snap();
    final i = s.tasks.indexWhere((x) => x.id == t.id);
    final before = i < 0 ? null : s.tasks[i];
    // A date set in the editor is the new schedule, not a one-off move.
    if (before != null && before.due != t.due) t.repBase = '';
    if (t.due.isEmpty) {
      t
        ..remind = null
        ..remindTime = null;
    } else if (before == null || before.due.isEmpty || t.remind != null) {
      // New dates get the default reminder; chosen reminders get the default time.
      applyDefaultTaskReminder(t);
    }
    if (i < 0) {
      s.tasks.add(t);
    } else {
      s.tasks[i] = t;
    }
    final evs = linkedEvents(t.id);
    var msg = i < 0 ? 'Task added' : 'Saved';
    if (onBoard == false || (evs.isNotEmpty && t.due.isEmpty)) {
      // No day, no slot on the board.
      for (final ev in evs) {
        _dropEvent(ev);
      }
      if (evs.isNotEmpty) msg = onBoard == false ? 'Saved · off the board' : 'Saved · no date, off the board';
    } else if (evs.isNotEmpty) {
      for (final ev in evs) {
        _eventFollows(ev, before ?? t, t);
      }
    } else if (onBoard == true && t.due.isNotEmpty) {
      final ev = eventFromTask(t);
      s.events = [...s.events, ev];
      msg = '${i < 0 ? 'Task added' : 'Saved'} · on the board ${_when(ev)}';
    }
    commit(sn, msg);
    _pushIfDirty();
  }

  /// [withEvent]: also delete the calendar event it's linked to (else it stays, unlinked).
  void deleteTask(String id, {bool withEvent = false}) {
    final t = taskById(id);
    if (t == null) return;
    final sn = snap();
    s.tasks.remove(t);
    final evs = linkedEvents(id);
    for (final ev in evs) {
      if (withEvent) {
        _dropEvent(ev);
      } else {
        ev.task = null;
      }
    }
    commit(sn, withEvent && evs.isNotEmpty ? 'Task and event deleted' : 'Task deleted');
    if (s.pendingDeletes.isNotEmpty && google.connected) sync.schedulePush();
  }

  // ---------- task <-> event links ----------

  /// Events made with this task (one, unless Google expanded a series).
  @override
  List<Event> linkedEvents(String taskId) => s.events.where((e) => e.task == taskId).toList();

  /// The task an event (or one of its repeats) was made with.
  @override
  Task? taskOfEvent(Event ev) {
    final id = ev.task ?? masterOf(ev)?.task;
    return id == null ? null : taskById(id);
  }

  /// Whether the linked task counts as done on [day]. A repeating task is done
  /// for every day before the one it's now due.
  @override
  bool linkDone(Task t, String day) => t.repeat.isEmpty ? t.done : (t.due.isNotEmpty && day.compareTo(t.due) < 0);

  /// The tick on a linked board row.
  void tickLinked(Event occ) {
    final t = taskOfEvent(occ);
    if (t == null) return;
    final day = dstr(occ.start);
    final done = linkDone(t, day);
    if (t.repeat.isEmpty) return setTaskDone(t.id, !done);
    if (done) return showToast('Already done · next ${dueLabel(t.due, nowMs()).toLowerCase()}');
    if (day != t.due && day.compareTo(todayStr()) > 0) {
      return showToast('Due ${dueLabel(t.due, nowMs()).toLowerCase()} first');
    }
    setTaskDone(t.id, true);
  }

  /// A new event in the task's slot: its day and time (all day without a
  /// time), [dur] minutes long, repeating the same way when the board can.
  Event eventFromTask(Task t, {int? dur}) {
    final len = dur ?? defaultEventLengthFromSettings(s.settings);
    final d = DateTime.fromMillisecondsSinceEpoch(dms(t.due));
    final allDay = t.time == null;
    final start = allDay
        ? d.millisecondsSinceEpoch
        : DateTime(d.year, d.month, d.day, t.time! ~/ 60, t.time! % 60).millisecondsSinceEpoch;
    return Event(
      id: uid(),
      title: t.title,
      cat: t.cat,
      catManual: true,
      start: start,
      end: allDay ? addDays(start, 1) : start + len * kMin,
      allDay: allDay,
      repeat: kRepeat.containsKey(t.repeat) ? Repeat(t.repeat) : null,
      task: t.id,
    );
  }

  /// Quick add with "Also": a task and/or an event, linked when both.
  void addLinked({Task? task, Event? event}) {
    if (task == null && event == null) return;
    if (task != null) applyDefaultTaskReminder(task);
    if (relay != null) {
      if (task != null && event != null) event.task = task.id;
      relayed = relay!({
        'type': 'add',
        if (task != null) 'task': task.toJson(),
        if (event != null) 'event': event.toJson(),
      });
      return;
    }
    final sn = snap();
    if (task != null) s.tasks.add(task);
    if (event != null) {
      if (task != null) event.task = task.id;
      s.events = [...s.events, event];
      sel = dstr(event.start);
      if (task == null && tab != 'board') tab = 'board';
    }
    editing = null;
    final now = nowMs();
    final String msg;
    if (task != null && event != null) {
      msg = '${task.isBill ? 'Task + event · ${cash(task.amount)} when done' : 'Task + event added'} · ${_when(event)}';
    } else if (event != null) {
      msg = 'Added to board · ${dueLabel(dstr(event.start), now).toLowerCase()}';
    } else {
      msg = task!.due.isEmpty ? 'Task added' : 'Task added · ${dueLabel(task.due, now)}';
    }
    commit(sn, msg);
  }

  String _when(Event ev) {
    final day = dueLabel(dstr(ev.start), nowMs()).toLowerCase();
    return ev.allDay ? day : '$day ${fmtT(ev.start, use24h: use24h)}';
  }

  static int _minOf(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return d.hour * 60 + d.minute;
  }

  /// Sets a linked task's name, line, day and time from its event. [before] is
  /// the event as it was: a repeating series moves the task by the same days.
  @override
  void _taskFollows(Task t, Event ev, [Event? before]) {
    t
      ..title = ev.title
      ..cat = ev.cat
      ..time = ev.allDay ? null : _minOf(ev.start);
    if (before != null && before.repeat != null && ev.repeat != null && t.due.isNotEmpty) {
      final shift = ((sod(ev.start) - sod(before.start)) / kDay).round();
      if (shift != 0) t.due = dstr(addDays(dms(t.due), shift));
    } else {
      t.due = dstr(ev.start);
    }
    final f = ev.repeat?.freq ?? '';
    if (before == null || (before.repeat?.freq ?? '') != f) t.repeat = f;
  }

  /// Moves a linked event after its task changed from [before] to [t]: same
  /// name and line, shifted by the days the due date moved, at the task's time
  /// (all day when the task has none).
  void _eventFollows(Event ev, Task before, Task t) {
    final old = ev.copy();
    ev.title = t.title;
    if (ev.cat != t.cat) {
      ev
        ..cat = t.cat
        ..catManual = true;
    }
    final shift = before.due.isEmpty || t.due.isEmpty ? 0 : ((dms(t.due) - dms(before.due)) / kDay).round();
    final base = DateTime.fromMillisecondsSinceEpoch(addDays(sod(ev.start), shift));
    if (t.time == null) {
      final days = ev.allDay ? ((ev.end - ev.start) / kDay).round().clamp(1, 1 << 30) : 1;
      ev
        ..allDay = true
        ..start = base.millisecondsSinceEpoch
        ..end = addDays(base.millisecondsSinceEpoch, days);
    } else {
      final len = ev.allDay ? defaultEventLengthFromSettings(s.settings) * kMin : ev.end - ev.start;
      ev
        ..allDay = false
        ..start = DateTime(base.year, base.month, base.day, t.time! ~/ 60, t.time! % 60).millisecondsSinceEpoch
        ..end = ev.start + len;
    }
    if (before.repeat != t.repeat && ev.source != 'gapi') {
      ev.repeat = kRepeat.containsKey(t.repeat) ? Repeat(t.repeat, ev.repeat?.until ?? '') : null;
    }
    if (ev.repeat == null) {
      ev.exdates = null;
    } else if (ev.exdates != null && ev.start != old.start) {
      final k = mkey(ev.start) - mkey(old.start);
      ev.exdates = ev.exdates!.map((x) => x + k).toList();
    }
    final changed = old.title != ev.title || old.start != ev.start || old.end != ev.end || old.allDay != ev.allDay;
    if (changed && ev.source == 'gapi' && s.settings.mode == 'api') ev.dirty = true;
  }

  /// Takes an event off the board (and out of Google Calendar when it's synced there).
  void _dropEvent(Event ev) {
    if (isGoogleEvent(ev)) s.pendingDeletes.add({'cal': ev.calId ?? ev.feed, 'gid': ev.gid});
    if (ev.key != null) s.hidden[ev.key!] = 1;
    s.events.remove(ev);
  }

  void _pushIfDirty() {
    if (google.connected && (s.events.any((e) => e.dirty) || s.pendingDeletes.isNotEmpty)) sync.schedulePush();
  }

  /// Ticks a task off (or back on). A bill logs its payment; a repeating task
  /// keeps a done copy and moves on to its next due day.
  void setTaskDone(String id, bool done) {
    final sn = snap();
    final msg = _markDone(id, done);
    if (msg != null) {
      commit(sn, msg);
      _pushIfDirty();
    }
  }

  /// The open repeating task a done history copy [t] was split from (the copy
  /// keeps the series' `created`), or null.
  Task? _seriesOf(Task t) {
    final c = s.tasks
        .where((x) => !identical(x, t) && !x.done && x.repeat.isNotEmpty && x.created == t.created)
        .toList();
    if (c.length <= 1) return c.firstOrNull;
    return c.where((x) => x.title == t.title).firstOrNull;
  }

  /// One-off board events linked to a repeating task the board can't repeat
  /// (fortnightly, quarterly, custom) move along with the task's due day.
  void _oneOffsFollow(Task before, Task t) {
    if (before.due == t.due) return;
    for (final ev in linkedEvents(t.id)) {
      if (ev.repeat == null) _eventFollows(ev, before, t);
    }
  }

  /// Marks a task done (or not) without saving; [at] is when it was ticked
  /// (the widget queues ticks). Returns the toast text, or null if nothing changed.
  @override
  String? _markDone(String id, bool done, {int? at}) {
    final t = taskById(id);
    if (t == null || t.done == done) return null;
    final now = at ?? nowMs();
    return done ? _tickDone(t, now) : _untick(t, now);
  }

  /// Ticks [t]: a bill logs its spend; a repeat rolls forward (keeping a done
  /// copy as history) unless it has run its course.
  String _tickDone(Task t, int now) {
    final txnId = t.isBill ? _logBill(t, now) : null;
    // A moved occurrence keeps the series' day: count from where it was due.
    final anchor = t.repFromDone ? null : anchorDay(t.repBase.isEmpty ? t : (t.copy()..due = t.repBase));
    final next = _nextRepeat(t, now, anchor);
    if (next == null) {
      // A one-off, or a repeat that just ran out: a plain done task.
      final ended = t.repeat.isNotEmpty;
      t
        ..done = true
        ..doneAt = now
        ..txn = txnId
        ..repeat = ''
        ..repUntil = ''
        ..repLeft = null
        ..repFromDone = false;
      final msg = t.isBill ? 'Paid · ${fmtMoney(t.amount, s.money.currency)} logged' : 'Done · ${clip(t.title, 28)}';
      return ended ? '$msg · that was the last one' : msg;
    }
    // The done copy is the history; the task itself rolls forward.
    s.tasks.add(
      t.copy()
        ..id = uid()
        ..done = true
        ..doneAt = now
        ..repeat = ''
        ..repUntil = ''
        ..repLeft = null
        ..repFromDone = false
        ..txn = txnId,
    );
    final before = t.copy();
    t
      ..due = next
      ..repDay = repDayFor(next, t.repeat, anchor)
      ..repBase = '';
    if (t.repLeft != null) t.repLeft = t.repLeft! - 1;
    _oneOffsFollow(before, t);
    for (final x in t.subs) {
      x.done = false;
    }
    return '${t.isBill ? 'Paid' : 'Done'} · next ${dueLabel(next, now).toLowerCase()}';
  }

  /// Logs bill [t] as a spend now; returns the transaction's id.
  String _logBill(Task t, int now) {
    final m = s.money;
    var cat = t.mcat.isNotEmpty ? t.mcat : (matchMCat(m, t.title) ?? 'bills');
    if (!m.cats.any((c) => c.id == cat && !c.income)) cat = m.fallbackCat;
    final acct = m.acctOf(t.acct) != null ? t.acct : effectiveSpendAcct;
    final x = Txn(id: uid(), title: t.title, cat: cat, at: now, amount: t.amount, task: t.id, acct: acct);
    s.money.txns.add(x);
    return x.id;
  }

  /// When repeating [t] is next due after being done at [now], or null when
  /// it doesn't repeat or has run its course. Monthly repeats keep their day
  /// of the month ([anchor]: the 31st stays the 31st after February).
  String? _nextRepeat(Task t, int now, int? anchor) {
    if (t.repeat.isEmpty || (t.repLeft != null && t.repLeft! <= 0)) return null;
    final moved = !t.repFromDone && t.repBase.isNotEmpty && t.due.isNotEmpty;
    final from = t.repFromDone || t.due.isEmpty ? dstr(now) : (moved ? t.repBase : t.due);
    var next = nextDue(from, t.repeat, day: anchor);
    // Long overdue: skip to the next one from today, not one still in the
    // past; a moved one: the next after the day it was moved to.
    while (next.compareTo(dstr(now)) < 0 || (moved && next.compareTo(t.due) <= 0)) {
      next = nextDue(next, t.repeat, day: anchor);
    }
    if (t.repUntil.isNotEmpty && next.compareTo(t.repUntil) > 0) return null;
    return next;
  }

  /// Un-ticks [t] (its logged spend goes too). A repeating task's history
  /// copy is removed instead: the latest one steps the series back to its day.
  String _untick(Task t, int now) {
    if (t.txn != null) s.money.txns.removeWhere((x) => x.id == t.txn);
    final series = t.repeat.isEmpty ? _seriesOf(t) : null;
    if (series == null) {
      t
        ..done = false
        ..doneAt = 0
        ..txn = null;
      return 'Marked not done';
    }
    // Un-ticking a history copy would leave a second open copy.
    s.tasks.remove(t);
    final latest =
        t.due.isNotEmpty &&
        !s.tasks.any((x) => x.done && x.repeat.isEmpty && x.created == t.created && x.doneAt > t.doneAt) &&
        (series.due.isEmpty || t.due.compareTo(series.due) < 0);
    if (!latest) return 'Removed from history';
    final before = series.copy();
    series
      ..due = t.due
      ..repDay = t.repDay
      ..repBase = t.repBase;
    if (series.repLeft != null) series.repLeft = series.repLeft! + 1;
    _oneOffsFollow(before, series);
    return 'Not done · due ${dueLabel(series.due, now).toLowerCase()} again';
  }

  /// Swipe left on a task: due the day after (from today if it's overdue or undated).
  void postponeTask(String id) {
    final t = taskById(id);
    if (t == null) return;
    final now = nowMs();
    final from = t.due.isEmpty || t.due.compareTo(dstr(now)) < 0 ? dstr(now) : t.due;
    moveTask(id, dstr(addDays(dms(from), 1)));
  }

  /// Due on [day] instead, at the same time of day; a linked board slot
  /// moves with it. A repeating task moves this occurrence only: the next
  /// ones keep the series' days ([Task.repBase]). [msg] is
  /// the toast (default "Moved to tomorrow", "Moved to fri").
  void moveTask(String id, String day, {String? msg}) {
    final t = taskById(id);
    if (t == null) return;
    final sn = snap();
    final before = t.copy();
    t.due = day;
    if (t.repeat.isNotEmpty && !t.repFromDone && before.due.isNotEmpty) {
      // The series keeps its schedule: remember where this one was due.
      final base = before.repBase.isNotEmpty ? before.repBase : before.due;
      t.repBase = base == day ? '' : base;
    }
    for (final ev in linkedEvents(t.id)) {
      _eventFollows(ev, before, t);
    }
    commit(sn, msg ?? 'Moved to ${dueLabel(day, nowMs()).toLowerCase()}');
    _pushIfDirty();
  }

  void toggleStar(String id) {
    final t = taskById(id);
    if (t == null) return;
    t.star = !t.star;
    save();
    notifyListeners();
  }

  void toggleSub(String taskId, String subId) {
    final x = taskById(taskId)?.subs.where((x) => x.id == subId).firstOrNull;
    if (x == null) return;
    x.done = !x.done;
    save();
    notifyListeners();
  }

  void clearCompleted() {
    final n = s.tasks.where((t) => t.done).length;
    if (n == 0) return;
    final sn = snap();
    final gone = s.tasks.where((t) => t.done).map((t) => t.id).toSet();
    s.tasks.removeWhere((t) => t.done);
    for (final e in s.events) {
      if (gone.contains(e.task)) e.task = null;
    }
    showCompleted = false;
    commit(sn, 'Cleared $n completed');
  }

  /// Open tasks due on [day] (plus overdue ones when it's today), line filter applied.
  /// A task on the board as a timed event shows its tick on that row instead
  /// of under TO DO, unless today's slot is already over (it comes back then).
  /// [filtered]: only the line picked on the board (the Today tab shows all).
  List<Task> tasksFor(String day, {bool filtered = true}) {
    final today = todayStr();
    final open = s.tasks
        .where(
          (t) =>
              !t.done &&
              (!filtered || activeCat == null || t.cat == activeCat) &&
              (t.due == day || (day == today && t.due.isNotEmpty && t.due.compareTo(today) < 0)),
        )
        .toList();
    if (open.any((t) => t.due == day) && s.events.any((e) => e.task != null)) {
      final d0 = dms(day), now = nowMs();
      final riding = {
        for (final e in occurrences(s, d0, addDays(d0, 1)))
          if (e.task != null && !e.allDay && (day != today || e.end >= now)) e.task,
      };
      open.removeWhere((t) => t.due == day && riding.contains(t.id));
    }
    return open..sort(compareTasks);
  }

  // ---------- task list sort ----------

  /// 'due' (default) or 'prio'; kept in settings.
  String get taskSort => s.settings.extra['taskSort'] == 'prio' ? 'prio' : 'due';
  set taskSort(String v) {
    s.settings.extra['taskSort'] = v;
    _scheduleWrite();
    notifyListeners();
  }

  // ---------- quick add ----------

  /// Which kind the + sheet opens on: follows the tab you're on.
  QMode get quickDefault => switch (tab) {
    'tasks' || 'today' => QMode.task,
    'money' => QMode.spend,
    _ => QMode.event,
  };

  void openDraft(Event ev, {Task? task}) {
    draft = ev;
    openForm(null);
    draftTask = task;
  }

  /// Adds an event straight to the board from quick add.
  void addEvent(Event ev) {
    final sn = snap();
    s.events = [...s.events, ev];
    sel = dstr(ev.start);
    if (tab != 'board') tab = 'board';
    editing = null;
    commit(sn, 'Added to board · ${dueLabel(dstr(ev.start), nowMs()).toLowerCase()}');
  }

  // ---------- default reminder and auto-clear (see TaskPrefs) ----------

  /// For a dated task with no time: gives it an on-the-day reminder when it has
  /// none chosen yet, and times its reminders at [TaskPrefs.taskRemindTime] (instead of
  /// 9:00) when they have no time of their own.
  @override
  void applyDefaultTaskReminder(Task t) {
    final rt = taskPrefs.taskRemindTime;
    if (rt == null || t.due.isEmpty || t.time != null) return;
    t.remind ??= [0];
    if (t.remind!.isNotEmpty) t.remindTime ??= rt;
  }

  /// Removes tasks completed longer ago than [TaskPrefs.taskAutoClearDays].
  /// Never removes un-done tasks or recurring masters still repeating.
  /// Unlinks events like `clearCompleted` and keeps bills' logged spends.
  @override
  int autoClearCompleted() {
    if (headless || noWrite) return 0;
    final days = taskPrefs.taskAutoClearDays;
    if (days <= 0) return 0;
    final cutoff = nowMs() - days * kDay;
    final gone = <String>{};
    for (final t in s.tasks) {
      if (t.done && t.repeat.isEmpty && t.doneAt > 0 && t.doneAt < cutoff) {
        gone.add(t.id);
      }
    }
    if (gone.isEmpty) return 0;
    final sn = snap();
    s.tasks.removeWhere((t) => gone.contains(t.id));
    for (final e in s.events) {
      if (gone.contains(e.task)) e.task = null;
    }
    final n = gone.length;
    commit(sn, 'Cleared $n old completed task${n == 1 ? '' : 's'}');
    return n;
  }
}
