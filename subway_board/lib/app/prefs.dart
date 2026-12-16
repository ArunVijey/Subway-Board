// Preferences kept in the saved settings (Settings.extra), one object per
// area. Each reads its keys with defaults and bad values handled, and writes
// them back through `changed`, which saves the data and tells the screens
// (preferences change what the data screens show, so they go through AppState).
import '../core/announce.dart';
import '../core/bill_warnings.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/recurring.dart';
import '../core/summary.dart';

/// Calendar: week start and view, clock format, new-event defaults.
class CalendarPrefs {
  CalendarPrefs({required this._data, required this._changed});
  final AppData Function() _data;
  final void Function() _changed;

  AppData get _s => _data();
  Map<String, Object?> get _x => _s.settings.extra;

  /// First day of the week as ISO weekday (1 = Monday, 6 = Saturday, 7 = Sunday).
  int get weekStart => weekStartFromSettings(_s.settings);

  void setWeekStart(int day) {
    _x['weekStart'] = weekStartKey(day);
    _changed();
  }

  /// Week views show the next 7 days instead of the calendar week.
  bool get rollingWeek => rollingWeekFromSettings(_s.settings);

  void setRollingWeek(bool on) {
    if (on) {
      _x['weekView'] = 'next7';
    } else {
      _x.remove('weekView');
    }
    _changed();
  }

  /// The first day the week views show for the week containing [day].
  int weekViewFirst(int day) => weekViewStart(day, _s.settings);

  /// Clock format preference: 'system' | '12h' | '24h'.
  String get timeFormat => timeFormatFromSettings(_s.settings);

  void setTimeFormat(String v) {
    _x['timeFormat'] = (v == '12h' || v == '24h') ? v : 'system';
    _changed();
  }

  /// Default duration in minutes for new events (15..120, default 30).
  int get defaultEventLength => defaultEventLengthFromSettings(_s.settings);

  void setDefaultEventLength(int minutes) {
    _x['defaultEventLength'] = kDefaultEventLengths.contains(minutes) ? minutes : 30;
    _changed();
  }

  /// Default line id for new events (falls back to the first line).
  String get defaultEventLine => defaultEventLineFromData(_s);

  void setDefaultEventLine(String id) {
    if (!_s.lines.any((l) => l.id == id)) return;
    _x['defaultEventLine'] = id;
    _changed();
  }

  /// Platform announcements: a notice [announceLead] minutes before each
  /// event. Off unless turned on (events already have their own reminders,
  /// so existing users aren't sent a second notice they never asked for).
  bool get announce => _x[kAnnounceKey] == true;

  void setAnnounce(bool on) {
    if (on) {
      _x[kAnnounceKey] = true;
    } else {
      _x.remove(kAnnounceKey);
    }
    _changed();
  }

  /// Minutes before the start (one of [kAnnounceLeads], default 10).
  int get announceLead {
    final v = _x[kAnnounceLeadKey];
    final m = v is num ? v.round() : null;
    return kAnnounceLeads.contains(m) ? m! : kAnnounceLeadDefault;
  }

  void setAnnounceLead(int minutes) {
    if (!kAnnounceLeads.contains(minutes) || minutes == kAnnounceLeadDefault) {
      _x.remove(kAnnounceLeadKey);
    } else {
      _x[kAnnounceLeadKey] = minutes;
    }
    _changed();
  }

  /// Line ids with announcements muted.
  Set<String> get announceMuted => switch (_x[kAnnounceMuteKey]) {
    final List<Object?> l => {
      for (final v in l)
        if (v is String) v,
    },
    _ => <String>{},
  };

  void setAnnounceMuted(String lineId, bool muted) {
    final m = announceMuted;
    if (muted) {
      m.add(lineId);
    } else {
      m.remove(lineId);
    }
    if (m.isEmpty) {
      _x.remove(kAnnounceMuteKey);
    } else {
      _x[kAnnounceMuteKey] = m.toList()..sort();
    }
    _changed();
  }
}

/// Tasks: default reminder time, auto-clear, done tasks on Today.
class TaskPrefs {
  TaskPrefs({required this._data, required this._changed});
  final AppData Function() _data;
  final void Function() _changed;

  Map<String, Object?> get _x => _data().settings.extra;

  /// Default reminder time (minutes after midnight) for dated tasks without a
  /// time or explicit reminder; null = Off.
  int? get taskRemindTime {
    final v = _x['taskRemindTime'];
    if (v is num) {
      final m = v.round();
      if (m >= 0 && m < 1440) return m;
    }
    return null;
  }

  void setTaskRemindTime(int? minutes) {
    if (minutes == null) {
      _x.remove('taskRemindTime');
    } else {
      _x['taskRemindTime'] = minutes.clamp(0, 1439);
    }
    _changed();
  }

  /// Auto-clear completed tasks older than N days (0 = Never, 1, 7, 30).
  int get taskAutoClearDays {
    final v = _x['taskAutoClearDays'];
    if (v is num) {
      final d = v.round();
      if (d == 1 || d == 7 || d == 30) return d;
    }
    return 0;
  }

  void setTaskAutoClearDays(int days) {
    if (days == 1 || days == 7 || days == 30) {
      _x['taskAutoClearDays'] = days;
    } else {
      _x.remove('taskAutoClearDays');
    }
    _changed();
  }

  /// Whether Today's TO DO list shows tasks completed on that day (default true).
  bool get showDoneOnToday {
    final v = _x['showDoneOnToday'];
    return v is bool ? v : true;
  }

  void setShowDoneOnToday(bool v) {
    if (v) {
      _x.remove('showDoneOnToday');
    } else {
      _x['showDoneOnToday'] = false;
    }
    _changed();
  }
}

/// Daily summary: the morning timetable and the evening wrap-up, each off
/// unless turned on, each at its own time. Off and the default times save
/// nothing, so the keys only exist once someone changes them.
class SummaryPrefs {
  SummaryPrefs({required this._data, required this._changed});
  final AppData Function() _data;
  final void Function() _changed;

  Map<String, Object?> get _x => _data().settings.extra;

  bool get morning => _x[kSummaryMorningKey] == true;
  bool get evening => _x[kSummaryEveningKey] == true;

  /// Minutes after midnight (default 7:00 AM and 9:00 PM).
  int get morningAt => _time(kSummaryMorningAtKey, kSummaryMorningDefault);
  int get eveningAt => _time(kSummaryEveningAtKey, kSummaryEveningDefault);

  void setMorning(bool on) => _flag(kSummaryMorningKey, on);
  void setEvening(bool on) => _flag(kSummaryEveningKey, on);
  void setMorningAt(int minutes) => _setTime(kSummaryMorningAtKey, minutes, kSummaryMorningDefault);
  void setEveningAt(int minutes) => _setTime(kSummaryEveningAtKey, minutes, kSummaryEveningDefault);

  int _time(String key, int fallback) {
    final v = _x[key];
    final m = v is num ? v.round() : null;
    return m != null && m >= 0 && m < 1440 ? m : fallback;
  }

  void _flag(String key, bool on) {
    if (on) {
      _x[key] = true;
    } else {
      _x.remove(key);
    }
    _changed();
  }

  void _setTime(String key, int minutes, int fallback) {
    final m = minutes.clamp(0, 1439);
    if (m == fallback) {
      _x.remove(key);
    } else {
      _x[key] = m;
    }
    _changed();
  }
}

const kDefaultSpendAcctKey = 'defaultSpendAcct';
const kBudgetStartDayKey = 'budgetStartDay';
const kHideAmountsKey = 'hideAmounts';

/// Money: default spend account, budget cycle start, amounts hidden on launch.
class MoneyPrefs {
  /// `onBudgetStartDay` and `onHideAmounts` let the app update what's on
  /// screen (the budget month, amounts hidden now) before `changed` runs.
  MoneyPrefs({
    required this._data,
    required this._changed,
    required this._onBudgetStartDay,
    required this._onHideAmounts,
  });
  final AppData Function() _data;
  final void Function() _changed;
  final void Function(int day) _onBudgetStartDay;
  final void Function(bool hidden) _onHideAmounts;

  AppData get _s => _data();
  Map<String, Object?> get _x => _s.settings.extra;

  /// Explicit account id for new spends, or `''` for "Learned from history".
  /// Falls back to `''` if the chosen account was deleted or archived.
  String get defaultSpendAcct {
    final v = _x[kDefaultSpendAcctKey];
    if (v is! String || v.isEmpty) return '';
    return _s.money.acctOf(v)?.archived == false ? v : '';
  }

  void setDefaultSpendAcct(String id) {
    if (id.isEmpty) {
      _x.remove(kDefaultSpendAcctKey);
    } else {
      _x[kDefaultSpendAcctKey] = id;
    }
    _changed();
  }

  /// Day of the month (1..28, default 1) on which each budget cycle starts.
  int get budgetStartDay {
    final v = _x[kBudgetStartDayKey];
    if (v is num) return v.round().clamp(1, 28);
    if (v is String) return (int.tryParse(v) ?? 1).clamp(1, 28);
    return 1;
  }

  void setBudgetStartDay(int day) {
    final clamped = day.clamp(1, 28);
    if (clamped == 1) {
      _x.remove(kBudgetStartDayKey);
    } else {
      _x[kBudgetStartDayKey] = clamped;
    }
    _onBudgetStartDay(clamped);
    _changed();
  }

  /// Whether amounts start hidden on launch (Money net worth + Today money hero).
  bool get hideAmountsByDefault => _x[kHideAmountsKey] == true;

  void setHideAmountsByDefault(bool v) {
    if (v) {
      _x[kHideAmountsKey] = true;
      _s.settings.hideNet = true;
    } else {
      _x.remove(kHideAmountsKey);
    }
    _onHideAmounts(v);
    _changed();
  }

  /// Low-balance bill warnings on the bill's row (default on: it only shows
  /// when a bill really can't be covered, and says nothing otherwise).
  bool get lowBalWarn => _x[kLowBalWarnKey] != false;

  void setLowBalWarn(bool on) {
    if (on) {
      _x.remove(kLowBalWarnKey);
    } else {
      _x[kLowBalWarnKey] = false;
    }
    _changed();
  }

  /// Days ahead a bill is checked (one of [kLowBalDays], default 3).
  int get lowBalDays {
    final v = _x[kLowBalDaysKey];
    final d = v is num ? v.round() : null;
    return kLowBalDays.contains(d) ? d! : kLowBalDaysDefault;
  }

  void setLowBalDays(int days) {
    if (!kLowBalDays.contains(days) || days == kLowBalDaysDefault) {
      _x.remove(kLowBalDaysKey);
    } else {
      _x[kLowBalDaysKey] = days;
    }
    _changed();
  }

  /// One notification per low bill occurrence. Off unless turned on: it's a
  /// new kind of notification (existing users aren't sent one they never
  /// asked for), and balances are only as right as what's been logged, so a
  /// false alarm is likelier than with a due date.
  bool get lowBalNotify => _x[kLowBalNotifyKey] == true;

  void setLowBalNotify(bool on) {
    if (on) {
      _x[kLowBalNotifyKey] = true;
    } else {
      _x.remove(kLowBalNotifyKey);
    }
    _changed();
  }

  /// Bill occurrences already notified (see [kLowBalSentKey]).
  Map<String, int> get lowBalSent => switch (_x[kLowBalSentKey]) {
    final Map<Object?, Object?> m => {
      for (final MapEntry(:key, :value) in m.entries)
        if ((key, value) case (final String k, final num v)) k: v.round(),
    },
    _ => <String, int>{},
  };

  /// "Looks recurring" suggestions on the Money tab (default on: they only
  /// show for a clear beat, and each can be dismissed).
  bool get recurOn => _x[kRecurOffKey] != true;

  void setRecurOn(bool on) {
    if (on) {
      _x.remove(kRecurOffKey);
    } else {
      _x[kRecurOffKey] = true;
    }
    _changed();
  }

  /// Patterns dismissed with "Not a bill" (see [recurDismissed]).
  Map<String, RecurNo> get recurNo => recurNoFrom(_x[kRecurNoKey]);

  /// "Not a bill": [r] is remembered (the record pruned, see [recurDismiss]).
  void dismissRecur(Recurring r, int now) {
    _putRecurNo(recurDismiss(recurNo, r, now));
  }

  /// UNDO for "Not a bill": [key] is suggested again.
  void undismissRecur(String key) => _putRecurNo(recurNo..remove(key));

  /// Every dismissed pattern is suggested again.
  void clearRecurNo() => _putRecurNo({});

  void _putRecurNo(Map<String, RecurNo> no) {
    if (no.isEmpty) {
      _x.remove(kRecurNoKey);
    } else {
      _x[kRecurNoKey] = {for (final e in no.entries) e.key: e.value.toJson()};
    }
    _changed();
  }

  /// Saves the record without telling the screens (nothing on them changes).
  /// Returns whether it changed.
  bool putLowBalSent(Map<String, int> sent) {
    final old = lowBalSent;
    if (old.length == sent.length && sent.entries.every((e) => old[e.key] == e.value)) return false;
    if (sent.isEmpty) {
      _x.remove(kLowBalSentKey);
    } else {
      _x[kLowBalSentKey] = Map.of(sent);
    }
    return true;
  }
}
