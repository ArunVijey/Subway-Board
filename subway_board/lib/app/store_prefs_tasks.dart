// Tasks preferences: default reminder time, auto-clear completed tasks, and Today visibility.
part of 'store.dart';

mixin _StorePrefsTasks on _AppStateBase {
  /// Default reminder time (minutes after midnight) for dated tasks without a
  /// time or explicit reminder; null = Off (current behaviour).
  int? get taskRemindTime {
    final v = s.settings.extra['taskRemindTime'];
    if (v is num) {
      final m = v.round();
      if (m >= 0 && m < 1440) return m;
    }
    return null;
  }

  void setTaskRemindTime(int? minutes) {
    if (minutes == null) {
      s.settings.extra.remove('taskRemindTime');
    } else {
      s.settings.extra['taskRemindTime'] = minutes.clamp(0, 1439);
    }
    save();
    notifyListeners();
  }

  /// Auto-clear completed tasks older than N days (0 = Never, 1, 7, 30).
  int get taskAutoClearDays {
    final v = s.settings.extra['taskAutoClearDays'];
    if (v is num) {
      final d = v.round();
      if (d == 1 || d == 7 || d == 30) return d;
    }
    return 0;
  }

  void setTaskAutoClearDays(int days) {
    if (days == 1 || days == 7 || days == 30) {
      s.settings.extra['taskAutoClearDays'] = days;
    } else {
      s.settings.extra.remove('taskAutoClearDays');
    }
    save();
    notifyListeners();
  }

  /// Whether Today's TO DO list shows tasks completed on that day (default true).
  bool get showDoneOnToday {
    final v = s.settings.extra['showDoneOnToday'];
    return v is bool ? v : true;
  }

  void setShowDoneOnToday(bool v) {
    if (v) {
      s.settings.extra.remove('showDoneOnToday');
    } else {
      s.settings.extra['showDoneOnToday'] = false;
    }
    save();
    notifyListeners();
  }

  /// For a dated task with no time: gives it an on-the-day reminder when it has
  /// none chosen yet, and times its reminders at [taskRemindTime] (instead of
  /// 9:00) when they have no time of their own.
  @override
  void applyDefaultTaskReminder(Task t) {
    final rt = taskRemindTime;
    if (rt == null || t.due.isEmpty || t.time != null) return;
    t.remind ??= [0];
    if (t.remind!.isNotEmpty) t.remindTime ??= rt;
  }

  /// Removes tasks completed longer ago than [taskAutoClearDays].
  /// Never removes un-done tasks or recurring masters still repeating.
  /// Unlinks events like `clearCompleted` and keeps bills' logged spends.
  @override
  int autoClearCompleted() {
    if (headless || noWrite) return 0;
    final days = taskAutoClearDays;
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
