// Home-screen widget bridge (Android). Pushes a snapshot of the weeks around
// today (events, tasks and money logged) to the native widget, hands widget
// taps back to the app, and applies what was done on the widget itself.
//
// Ticks and quick adds made on the widget wait in a queue on the phone until a
// copy of the app applies them: this one when it's open, otherwise a short-lived
// background one. Every action is safe to apply twice, so a retry after the app
// was closed mid-way never doubles anything.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/accent.dart';
import '../core/error_log.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';

/// A tap on the widget: type is 'event' (with id), 'day', 'add', 'task' or 'money'; day is YYYY-MM-DD.
typedef WidgetLaunch = Map<String, String?>;

abstract final class WidgetBridge {
  static const _ch = MethodChannel('subwayboard/widget');
  static Timer? _debounce;
  static String? _last;
  static bool get _on => debugOn || (!kIsWeb && Platform.isAndroid);

  /// Talks to the channel off Android too (tests mock it).
  @visibleForTesting
  static bool debugOn = false;

  /// The widget tap that started the app, if any. Asked for on its own so a
  /// launch can send the question early and do other work while it waits.
  static Future<WidgetLaunch?> takeLaunch() async {
    if (!_on) return null;
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('takeLaunch');
      return m == null ? null : Map<String, String?>.from(m);
    } on Exception catch (e, st) {
      errorLog.record('widget launch', e, st);
      return null;
    }
  }

  static void listen({void Function(WidgetLaunch)? onLaunch, Future<void> Function()? onKick}) {
    if (!_on) return;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'launch':
          if (call.arguments is Map && onLaunch != null) onLaunch(Map<String, String?>.from(call.arguments as Map));
        case 'kick':
          await onKick?.call();
      }
    });
  }

  /// Sends fresh data to the widget, coalescing bursts of saves.
  static void push(AppData Function() data) {
    if (!_on) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => pushNow(data()));
  }

  /// Sends fresh data now (after applying widget actions, so the widget never
  /// flips back to what it showed before).
  static Future<void> pushNow(AppData s) async {
    if (!_on) return;
    _debounce?.cancel();
    final snap = Timeline.timeSync('widget: snapshot', () => snapshot(s));
    // Unchanged since the last push (a resume, an edit off the widget's weeks): nothing to send.
    if (snap == _last) return;
    try {
      await _ch.invokeMethod('update', snap);
      _last = snap;
    } on Exception catch (e, st) {
      errorLog.record('widget update', e, st);
    }
  }

  // ---------- widget actions ----------

  /// What was done on the widget and not yet applied.
  static Future<List<Map<String, Object?>>> peekActions() async {
    if (!_on) return const [];
    try {
      final raw = await _ch.invokeMethod<List<Object?>>('peekActions') ?? const <Object?>[];
      return [
        for (final r in raw)
          if (r is String) jsonDecode(r) as Map<String, Object?>,
      ];
    } on Exception catch (e, st) {
      errorLog.record('widget actions', e, st);
      return const [];
    }
  }

  /// Applied and saved: the widget can forget these.
  static Future<void> ackActions(List<String> ids) async {
    if (!_on || ids.isEmpty) return;
    try {
      await _ch.invokeMethod('ackActions', ids);
    } on Exception catch (e, st) {
      errorLog.record('widget ack', e, st);
    }
  }

  /// From the widget's quick-add window: queue an add for the app to apply.
  static Future<void> enqueue(Map<String, Object?> action) async {
    if (!_on) return;
    try {
      await _ch.invokeMethod('enqueue', jsonEncode(action));
    } on Exception catch (e, st) {
      errorLog.record('widget quick add', e, st);
    }
  }

  /// The quick-add window's starting mode ('task' | 'event' | 'spend').
  static Future<String?> quickMode() async {
    if (!_on) return null;
    try {
      return await _ch.invokeMethod<String>('quickMode');
    } on Exception catch (e, st) {
      errorLog.record('widget quick-add mode', e, st);
      return null;
    }
  }

  /// Background worker: done for now, the widget can let it go.
  static Future<void> idle() async {
    if (!_on) return;
    try {
      await _ch.invokeMethod('idle');
    } on Exception catch (e, st) {
      errorLog.record('widget idle', e, st);
    }
  }

  // ---------- snapshot ----------

  /// With App lock on (and "Hide details on the widget", on by default), the
  /// home screen shows times and lines but no titles, places or amounts:
  /// an event reads as its line ("Work · 6:00 PM"), a task as "Task".
  static bool privateFor(AppData s) =>
      s.settings.extra['appLock'] == true && s.settings.extra['widgetPrivate'] != false;

  /// What stands in for an amount on a private widget.
  static const kHidden = '•••';

  /// The widget steps a week back to five weeks ahead, so it gets events (and
  /// repeat occurrences) for that window, open tasks due in it (and overdue
  /// ones), tasks ticked off in it, and what was spent or earned up to today.
  static String snapshot(AppData s) {
    final now = nowMs();
    final today = sod(now), from = addDays(today, -14), to = addDays(today, 38);
    final m = s.money;
    final hide = privateFor(s);
    String cash(int minor, {bool sign = false}) => hide ? kHidden : fmtMoney(minor, m.currency, sign: sign);
    final tasks = {for (final t in s.tasks) t.id: t};

    // Same rule as AppState.linkDone: a repeating task is done for days before its due day.
    bool linkDone(Task t, String day) => t.repeat.isEmpty ? t.done : (t.due.isNotEmpty && day.compareTo(t.due) < 0);

    final (txns, days) = _money(m, from, addDays(today, 1), cash, hide: hide);

    final tf = timeFormatFromSettings(s.settings);
    final accent = Accent.saved(s.settings.extra['accent']);
    return jsonEncode({
      'v': 2,
      if (hide) 'private': true,
      'theme': s.settings.theme,
      'weekStart': weekStartFromSettings(s.settings),
      'rollingWeek': rollingWeekFromSettings(s.settings),
      'timeFormat': tf,
      if (tf != 'system') 'use24h': tf == '24h',
      'accent': accentHex(accent.base),
      'accentHi': accentHex(accent.hi),
      // The accent as text on the cream board (ALL DEPARTED's letters, light).
      'accentInk': accentHex(accent.ink),
      // The header wash, as the app draws it: how much accent at the top,
      // scaled by Accent strength → Backgrounds. Dark: capped so the grey
      // header text keeps 4.5 : 1; 0 is pure black (Settings → Look & feel →
      // Colour in dark mode off). Light: .46 into the paper at the usual
      // strength. Worked out on the widget's own untinted page colours.
      'darkWash': s.settings.extra['darkWash'] == false ? 0 : _washPeak(accent, s, light: false),
      'lightWash': _washPeak(accent, s, light: true),
      'from': from,
      'to': to,
      'lines': [
        for (final l in s.lines) {'id': l.id, 'label': l.label, 'color': l.color, 'name': l.name},
      ],
      'events': [
        for (final e in occurrences(s, from, to))
          {
            'id': e.id,
            'title': hide ? s.lineOf(e.cat).name : e.title,
            'loc': hide ? '' : e.loc,
            'start': e.start,
            'end': e.end,
            'allDay': e.allDay,
            'cat': e.cat,
            'rep': e.seriesId != null,
            ..._link(e, tasks, linkDone, cash),
          },
      ],
      // A task's line is already in the line under its title.
      'tasks': _tasks(s.tasks, from, to, cash, hide ? (_) => 'Task' : null),
      'txns': txns,
      'days': days,
    });
  }

  /// The widget's header wash peak (see [headWashPeakFor]) on its page
  /// (WidgetData.kt Pal.bg: black or the paper) under its grey header text
  /// (Pal.sub), at the saved Accent strength → Backgrounds.
  static double _washPeak(Accent accent, AppData s, {required bool light}) => headWashPeakFor(
    light: light,
    accent: accent.base,
    bg: light ? const Color(0xFFFAF8F4) : const Color(0xFF000000),
    text: light ? const Color(0xFF57534E) : const Color(0xFFA1A1AA),
    k: AccentStrength.saved(s.settings.extra[AccentStrength.key]).backgrounds,
  );

  /// The money from [from] up to [until]: each entry, and per day what was
  /// spent and what came in (moves between accounts left out).
  static (List<Map<String, Object?>>, Map<String, Map<String, Object?>>) _money(
    Money m,
    int from,
    int until,
    String Function(int minor) cash, {
    bool hide = false,
  }) {
    final days = <String, Map<String, Object?>>{};
    final spentBy = <String, int>{}, inBy = <String, int>{};
    final txns = <Map<String, Object?>>[];
    for (final t in m.txns) {
      if (t.at < from || t.at >= until || t.isMove) continue;
      final day = dstr(t.at);
      final c = m.catOf(t.cat);
      spentBy[day] = (spentBy[day] ?? 0) + spendOf(t, m);
      if (t.income) inBy[day] = (inBy[day] ?? 0) + t.amount;
      final plus = t.income || t.type == 'refund';
      txns.add({
        'id': t.id,
        // Private: not even the category ("Medical" says too much).
        'title': hide ? (plus ? 'Money in' : 'Spent') : (t.title.trim().isEmpty ? c.name : t.title.trim()),
        'emoji': hide ? '•' : c.glyph,
        'cat': hide ? '' : c.name,
        'at': t.at,
        'amt': '${plus ? '+' : ''}${cash(t.amount)}',
        'plus': plus,
      });
    }
    for (final day in {...spentBy.keys, ...inBy.keys}) {
      final sp = spentBy[day] ?? 0, inc = inBy[day] ?? 0;
      days[day] = {if (sp != 0) 'spent': cash(sp), if (inc != 0) 'in': hide ? kHidden : '+${cash(inc)}'};
    }
    return (txns, days);
  }

  /// Open tasks due before [to] (overdue ones too) and tasks ticked off since
  /// [from]. With [privateTitle], each task shows that instead of its title.
  static List<Map<String, Object?>> _tasks(
    List<Task> all,
    int from,
    int to,
    String Function(int minor) cash, [
    String Function(Task)? privateTitle,
  ]) {
    final fromDay = dstr(from), toDay = dstr(to);
    // A done copy of a repeating task can't be un-ticked from the widget (that would duplicate it).
    final repeating = {
      for (final t in all)
        if (!t.done && t.repeat.isNotEmpty) '${t.cat}|${t.title}',
    };
    return [
      for (final t in all)
        if ((!t.done && t.due.isNotEmpty && t.due.compareTo(toDay) < 0) ||
            (t.done && t.doneAt >= from && dstr(t.doneAt).compareTo(fromDay) >= 0))
          {
            'id': t.id,
            'title': privateTitle?.call(t) ?? (t.prio == 1 && !t.done ? '⚑ ${t.title}' : t.title),
            'cat': t.cat,
            'due': t.due,
            'time': ?t.time,
            if (t.star) 'star': true,
            if (t.done) 'doneDay': dstr(t.doneAt),
            if (t.repeat.isNotEmpty) 'rep': true,
            if (t.done && repeating.contains('${t.cat}|${t.title}')) 'noUndo': true,
            if (t.isBill) 'amt': cash(t.amount),
            'created': t.created,
          },
    ];
  }

  /// A linked event's task: its tick (for this occurrence's day) and bill amount.
  static Map<String, Object?> _link(
    Event e,
    Map<String, Task> tasks,
    bool Function(Task, String) done,
    String Function(int) cash,
  ) {
    final t = e.task == null ? null : tasks[e.task];
    if (t == null) return const {};
    return {
      'task': t.id,
      'done': done(t, dstr(e.start)),
      if (t.repeat.isNotEmpty) 'trep': true,
      if (t.isBill) 'amt': cash(t.amount),
    };
  }

  /// Asks the launcher to place the widget. False when it can't (then add it from the widget picker).
  static Future<bool> pin() async {
    if (!_on) return false;
    try {
      return await _ch.invokeMethod<bool>('pin') ?? false;
    } on Exception catch (e, st) {
      errorLog.record('pin widget', e, st);
      return false;
    }
  }
}
