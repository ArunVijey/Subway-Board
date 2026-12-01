// Calendar preference getters and setters backed by Settings.extra.
part of 'store.dart';

mixin _StorePrefsCalendar on _AppStateBase {
  /// First day of the week as ISO weekday (1 = Monday, 6 = Saturday, 7 = Sunday).
  int get weekStart => weekStartFromSettings(s.settings);

  void setWeekStart(int day) {
    s.settings.extra['weekStart'] = weekStartKey(day);
    save();
    notifyListeners();
  }

  /// Week views show the next 7 days instead of the calendar week.
  bool get rollingWeek => rollingWeekFromSettings(s.settings);

  void setRollingWeek(bool on) {
    if (on) {
      s.settings.extra['weekView'] = 'next7';
    } else {
      s.settings.extra.remove('weekView');
    }
    save();
    notifyListeners();
  }

  /// The first day the week views show for the week containing [day].
  int weekViewFirst(int day) => weekViewStart(day, s.settings);

  /// Clock format preference: 'system' | '12h' | '24h'.
  String get timeFormat => timeFormatFromSettings(s.settings);

  void setTimeFormat(String v) {
    s.settings.extra['timeFormat'] = (v == '12h' || v == '24h') ? v : 'system';
    save();
    notifyListeners();
  }

  /// Default duration in minutes for new events (15..120, default 30).
  int get defaultEventLength => defaultEventLengthFromSettings(s.settings);

  void setDefaultEventLength(int minutes) {
    s.settings.extra['defaultEventLength'] = kDefaultEventLengths.contains(minutes) ? minutes : 30;
    save();
    notifyListeners();
  }

  /// Default line id for new events (falls back to the first line).
  String get defaultEventLine => defaultEventLineFromData(s);

  void setDefaultEventLine(String id) {
    if (!s.lines.any((l) => l.id == id)) return;
    s.settings.extra['defaultEventLine'] = id;
    save();
    notifyListeners();
  }
}
