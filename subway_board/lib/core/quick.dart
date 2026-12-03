// Quick add: reads a date, time, repeat, duration, amount, #line/#category and
// a star out of one line of text, and leaves the rest as the title.
//   "Pay rent ₹15000 1st monthly"   → bill, due the 1st, repeats monthly
//   "Gym tomorrow 6pm for 1h"        → event
//   "Lunch 180"                      → spend under Food
//   "Laptop service 3pm 3700"        → task (+ calendar slot, + ₹3,700 when done)
import 'logic.dart';
import 'model.dart';
import 'money.dart';
import 'tasks.dart';
import 'util.dart';

enum QMode { task, event, spend }

enum QKind { date, time, repeat, dur, amount, line, mcat, star, prio }

/// One thing the parser recognised; shown as a chip under the field.
class QToken {
  final QKind kind;
  final String text; // the words it came from
  const QToken(this.kind, this.text);
}

/// What quick add read from the typed line: title, day, time, amount, line,
/// repeat… and where each was found ([tokens]).
class Quick {
  String title = '';
  String? due; // YYYY-MM-DD
  int? time; // minutes after midnight
  int? dur; // minutes
  String? repeat;
  int? amount; // minor units
  String? line; // line id
  String? mcat; // money category id
  bool star = false;
  int prio = 0; // 1 = highest … 3
  bool income = false;
  final tokens = <QToken>[];

  /// Whether the line said a [k] (a day, a time, an amount…).
  bool has(QKind k) => tokens.any((t) => t.kind == k);
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const _wdays = {'mon': 1, 'tue': 2, 'wed': 3, 'thu': 4, 'fri': 5, 'sat': 6, 'sun': 7};

/// Month names as people write them: "mar", "march", "sept". Not any word that
/// starts like one ("marathon", "novels", "decorate").
const _monthRe =
    r'(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?';

const _billWords = r'pay|paid|bill|rent|emi|recharge|fee|fees|subscription|due|renew';

/// A plain number at the very end of the text. No "k": without a currency
/// mark "Morning run 5k" is a distance, not ₹5,000.
final _tailAmount = RegExp(r'\s(\d[\d,]*(?:\.\d{1,2})?)\s*$');

/// Words that make the number after them a count or a label, not money.
final _countWords = RegExp(
  r'^(chapter|chapters|ch|chap|page|pages|pg|pp|lesson|unit|week|day|days|room|no|num|part|step|steps|level|exercise|ex|q|question|questions|set|sets|rep|reps|x|lecture|lec|section|sec|problem|problems|hw|assignment|lab|floor|gate|platform|bus|route|flight|train|version|v|class|grade|top|km|m|kg|g|ml|l|min|mins|words|lines|slides|times|pushups|squats|steps|item|items|ticket|seat|batch|roll|id|pin|code|ext)\.?$',
  caseSensitive: false,
);

/// Parses [input]. Kinds in [ignore] are left in the title (the user tapped
/// that chip away). [now] is the clock; spends read dates as past, plans as future.
Quick parseQuick(String input, QMode mode, AppData s, Money money, {Set<QKind> ignore = const {}, int? now}) {
  final p = _QuickParser(input, mode, ignore, sod(now ?? nowMs()))
    ..repeat()
    ..date()
    ..range()
    ..time()
    ..duration()
    ..tags(s, money)
    ..prioAndStar()
    ..amount()
    ..finishTitle(s, money);
  return p.q;
}

/// One parse. [text] shrinks as each part is found and blanked out of it.
class _QuickParser {
  final QMode mode;
  final Set<QKind> ignore;
  final bool past;
  final DateTime today;
  final q = Quick();
  String text;

  /// The length came from a time range ("6-7pm"); a length typed as well wins.
  QToken? _rangeDur;

  _QuickParser(String input, this.mode, this.ignore, int t0)
    : past = mode == QMode.spend,
      today = DateTime.fromMillisecondsSinceEpoch(t0),
      text = ' ${input.replaceAll(RegExp(r'\s+'), ' ')} ';

  /// Finds [re] once; on a match, records it and blanks it out of the text.
  bool take(QKind kind, RegExp re, bool Function(RegExpMatch m) use) {
    if (ignore.contains(kind) || q.has(kind)) return false;
    for (final m in re.allMatches(text)) {
      if (use(m)) {
        q.tokens.add(QToken(kind, m[0]!.trim()));
        text = text.replaceRange(m.start, m.end, ' ');
        return true;
      }
    }
    return false;
  }

  String day(DateTime d) => dstr(d.millisecondsSinceEpoch);

  // A calendar date that's already gone means next year for plans. For spends a
  // date well ahead means last year; a few days ahead is a slip, kept as typed.
  DateTime get soon => DateTime(today.year, today.month, today.day + 7);
  String fixYear(int month, int dayN) {
    var d = DateTime(today.year, month, dayN);
    if (d.month != month) return '';
    if (!past && d.isBefore(today)) d = DateTime(today.year + 1, month, dayN);
    if (past && d.isAfter(soon)) d = DateTime(today.year - 1, month, dayN);
    if (d.month != month) return ''; // Feb 29 in a year without one
    return day(d);
  }

  // ---------- repeat ----------
  void repeat() {
    if (mode != QMode.spend) {
      // "every 3 days", "every 2 weeks", "every other month" (tasks; the board keeps to presets)
      if (mode == QMode.task) {
        take(
          QKind.repeat,
          RegExp(
            r'\s(?:repeat\s+)?every\s+(\d{1,3}|other|second)\s*(days?|d|weeks?|w|wks?|months?|mo|mths?|years?|yrs?|y)(?=\s)',
            caseSensitive: false,
          ),
          (m) {
            final raw = m[1]!.toLowerCase();
            final n = raw == 'other' || raw == 'second' ? 2 : int.parse(raw);
            if (n < 1) return false;
            final u = m[2]!.toLowerCase();
            final unit = u.startsWith('d') ? 'd' : (u.startsWith('w') ? 'w' : (u.startsWith('m') ? 'm' : 'y'));
            q.repeat = makeRepeat(n, unit);
            return true;
          },
        );
      }
      take(
        QKind.repeat,
        RegExp(
          r'\s(every\s*day|daily|every\s*week\s*days?|weekdays|every\s*week|weekly|every\s*month|monthly|every\s*year|yearly|annually)(?=\s)',
          caseSensitive: false,
        ),
        (m) {
          final w = m[1]!.toLowerCase().replaceAll(RegExp(r'\s'), '');
          q.repeat = w.contains('weekday')
              ? 'weekdays'
              : (w.contains('day') || w == 'daily')
              ? 'daily'
              : (w.contains('week'))
              ? 'weekly'
              : (w.contains('month'))
              ? 'monthly'
              : 'yearly';
          return true;
        },
      );
    }
  }

  // ---------- date ----------
  void date() {
    for (final (re, fn) in _dateRules()) {
      if (take(QKind.date, re, (m) {
        final d = fn(m);
        if (d == null) return false;
        q.due = d;
        return true;
      })) {
        break;
      }
    }
  }

  /// The ways a date can be written, tried in this order; each gives the
  /// day ('YYYY-MM-DD') or null when the match isn't a real date.
  List<(RegExp, String? Function(RegExpMatch))> _dateRules() => [
    (RegExp(r'\s(?:on\s+|by\s+)?(today|tonight|tod)(?=\s)', caseSensitive: false), (m) => day(today)),
    (
      RegExp(r'\s(?:on\s+|by\s+)?(tomorrow|tmrw|tmr)(?=\s)', caseSensitive: false),
      (m) => day(DateTime(today.year, today.month, today.day + 1)),
    ),
    (
      RegExp(r'\s(yesterday|yday)(?=\s)', caseSensitive: false),
      (m) => day(DateTime(today.year, today.month, today.day - 1)),
    ),
    (
      RegExp(r'\s(?:on\s+|by\s+)?next\s+week(?=\s)', caseSensitive: false),
      (m) => day(DateTime(today.year, today.month, today.day + 7)),
    ),
    (
      RegExp(r'\sin\s+(\d{1,3})\s*(days?|d|weeks?|w)(?=\s)', caseSensitive: false),
      (m) {
        final n = int.parse(m[1]!) * (m[2]!.toLowerCase().startsWith('w') ? 7 : 1);
        return day(DateTime(today.year, today.month, today.day + n));
      },
    ),
    (
      RegExp(
        r'\s(?:on\s+|by\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+'
        '$_monthRe'
        r'(?=\s)',
        caseSensitive: false,
      ),
      (m) => _orNull(fixYear(_months.indexOf(m[2]!.toLowerCase().substring(0, 3)) + 1, int.parse(m[1]!))),
    ),
    (
      RegExp(
        r'\s(?:on\s+|by\s+)?'
        '$_monthRe'
        r'\s+(\d{1,2})(?:st|nd|rd|th)?(?=\s)',
        caseSensitive: false,
      ),
      (m) => _orNull(fixYear(_months.indexOf(m[1]!.toLowerCase().substring(0, 3)) + 1, int.parse(m[2]!))),
    ),
    (
      RegExp(r'\s(?:on\s+|by\s+)?(\d{1,2})/(\d{1,2})(?=\s)'),
      (m) {
        final dd = int.parse(m[1]!), mm = int.parse(m[2]!);
        return mm >= 1 && mm <= 12 ? _orNull(fixYear(mm, dd)) : null;
      },
    ),
    // "1st", "15th": the next such day (the last one, for spends). A month
    // without it is skipped: "31st" in November is Dec 31, never Dec 1.
    (
      RegExp(r'\s(?:on\s+(?:the\s+)?|by\s+(?:the\s+)?)?(\d{1,2})(st|nd|rd|th)(?=\s)', caseSensitive: false),
      _nthOfMonth,
    ),
    (
      RegExp(
        r'\s(?:on\s+|by\s+)?(next\s+|this\s+|last\s+)?(mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)(?:day|sday|nesday|rsday|urday)?(?=\s)',
        caseSensitive: false,
      ),
      _weekdayNamed,
    ),
  ];

  /// "15th": the next such day (the last one, for spends); a month without
  /// it is skipped.
  String? _nthOfMonth(RegExpMatch m) {
    final n = int.parse(m[1]!);
    if (n < 1 || n > 31) return null;
    for (var i = 0; i < 12; i++) {
      final k = past ? -i : i;
      final d = DateTime(today.year, today.month + k, n);
      if (d.day != n) continue; // that month is too short
      if (!past && d.isBefore(today)) continue;
      if (past && d.isAfter(soon)) continue;
      return day(d);
    }
    return null;
  }

  /// "fri", "next monday", "last sat": the coming one (the last one, for spends).
  String? _weekdayNamed(RegExpMatch m) {
    final wd = _wdays[m[2]!.toLowerCase().substring(0, 3)]!;
    final mod = (m[1] ?? '').trim().toLowerCase();
    var diff = (wd - today.weekday) % 7;
    if (past || mod == 'last') {
      diff = -((today.weekday - wd) % 7);
      if (mod == 'last' && diff == 0) diff = -7;
    } else if (mod == 'next' && diff == 0) {
      diff = 7;
    }
    return day(DateTime(today.year, today.month, today.day + diff));
  }

  // ---------- a time range: "6-7pm", "9am–1pm", "18:00-19:30", "from 6 to 8pm" ----------
  /// Sets the start ([Quick.time]) and the length ([Quick.dur]) from one range;
  /// its words are a token of each kind, so either can be dropped on its own.
  void range() {
    if (mode == QMode.spend) return;
    final wantTime = !ignore.contains(QKind.time), wantDur = !ignore.contains(QKind.dur);
    if (!wantTime && !wantDur) return;
    for (final re in _rangeRes) {
      for (final m in re.allMatches(text)) {
        final r = _readRange(m);
        if (r == null) continue;
        final words = m[0]!.trim();
        if (wantTime) {
          q.time = r.start;
          q.tokens.add(QToken(QKind.time, words));
        }
        if (wantDur) {
          q.dur = r.len;
          q.tokens.add(_rangeDur = QToken(QKind.dur, words));
        }
        text = text.replaceRange(m.start, m.end, ' ');
        return;
      }
    }
  }

  // ---------- time ----------
  void time() {
    if (mode != QMode.spend) {
      final timeRes = <(RegExp, int? Function(RegExpMatch))>[
        (
          RegExp(r'\s(?:at\s+|@\s*)?(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)(?=\s)', caseSensitive: false),
          (m) {
            var h = int.parse(m[1]!);
            final mi = int.parse(m[2] ?? '0');
            if (h < 1 || h > 12 || mi > 59) return null;
            final pm = m[3]!.toLowerCase().startsWith('p');
            if (h == 12) h = 0;
            return (h + (pm ? 12 : 0)) * 60 + mi;
          },
        ),
        (
          RegExp(r'\s(?:at\s+|@\s*)?([01]?\d|2[0-3])[:.]([0-5]\d)(?=\s)'),
          (m) => int.parse(m[1]!) * 60 + int.parse(m[2]!),
        ),
        (RegExp(r'\s(?:at\s+)?(noon|midday)(?=\s)', caseSensitive: false), (m) => 12 * 60),
        (RegExp(r'\s(?:at\s+)?midnight(?=\s)', caseSensitive: false), (m) => 0),
        // "at 5": before 8 means the evening.
        (
          RegExp(r'\s(?:at|@)\s*(\d{1,2})(?=\s)', caseSensitive: false),
          (m) {
            final h = int.parse(m[1]!);
            if (h > 23) return null;
            return (h >= 1 && h < 8 ? h + 12 : h) * 60;
          },
        ),
      ];
      for (final (re, fn) in timeRes) {
        if (take(QKind.time, re, (m) {
          final v = fn(m);
          if (v == null) return false;
          q.time = v;
          return true;
        })) {
          break;
        }
      }
    }
  }

  // ---------- duration (events) ----------
  void duration() {
    if (mode != QMode.spend) {
      // "6-7pm for 2h": the typed length wins and its words leave the title;
      // the range still gives the start.
      final fromRange = _rangeDur;
      if (fromRange != null) q.tokens.remove(fromRange);
      // A task needs the "for" ("Study for 2h"), so "Run 5 km in 1h" stays a title.
      final f = mode == QMode.event ? r'(?:for\s+)?' : r'for\s+';
      final hours = take(
        QKind.dur,
        RegExp(
          '\\s$f(\\d+(?:\\.\\d+)?)\\s*(h|hr|hrs|hour|hours)(?:\\s*(\\d{1,2})\\s*(?:m|min|mins))?(?=\\s)',
          caseSensitive: false,
        ),
        (m) {
          final d = (double.parse(m[1]!) * 60).round() + int.parse(m[3] ?? '0');
          if (d <= 0 || d > 24 * 60) return false; // "25h" stays in the title and sets nothing
          q.dur = d;
          return true;
        },
      );
      final minutes = take(QKind.dur, RegExp('\\s$f(\\d{1,3})\\s*(m|min|mins|minutes)(?=\\s)', caseSensitive: false), (
        m,
      ) {
        final d = int.parse(m[1]!);
        if (d <= 0) return false;
        q.dur = d;
        return true;
      });
      // No length typed: the range's length stands.
      if (!hours && !minutes && fromRange != null) q.tokens.add(fromRange);
    }
  }

  // ---------- #tags: a line, or a money category ----------
  void tags(AppData s, Money money) {
    for (final m in RegExp(r'\s#([\p{L}\p{N}_-]+)(?=\s)', unicode: true).allMatches(text).toList().reversed) {
      final tag = m[1]!.toLowerCase();
      bool starts(String name) => name.toLowerCase().replaceAll(' ', '').startsWith(tag);
      if (!ignore.contains(QKind.mcat) && q.mcat == null && (mode == QMode.spend || mode == QMode.task)) {
        final c = money.cats.where((c) => starts(c.name) || c.id == tag).firstOrNull;
        if (c != null && (mode == QMode.spend || !s.lines.any((l) => starts(l.name)))) {
          q.mcat = c.id;
          q.tokens.add(QToken(QKind.mcat, m[0]!.trim()));
          text = text.replaceRange(m.start, m.end, ' ');
          continue;
        }
      }
      if (!ignore.contains(QKind.line) && q.line == null && mode != QMode.spend) {
        final l = s.lines.where((l) => starts(l.name) || l.label.toLowerCase() == tag).firstOrNull;
        if (l != null) {
          q.line = l.id;
          q.tokens.add(QToken(QKind.line, m[0]!.trim()));
          text = text.replaceRange(m.start, m.end, ' ');
        }
      }
    }
  }

  // ---------- priority (!1 !2 !3 or p1 p2 p3) and star ----------
  void prioAndStar() {
    if (mode == QMode.task) {
      take(QKind.prio, RegExp(r'\s(?:!|p)([1-3])(?=\s)', caseSensitive: false), (m) {
        q.prio = int.parse(m[1]!);
        return true;
      });
    }
    if (mode == QMode.task) {
      take(QKind.star, RegExp(r'\s(!+|\*)(?=\s)'), (m) => q.star = true);
    }
  }

  // ---------- amount ----------
  void amount() {
    // With a currency mark it's always money. A bare number: for spends and
    // bills anywhere; otherwise only closing the line ("Laptop service 3pm 3700").
    final marked = RegExp(
      r'\s(?:(₹|rs\.?|inr|\$|€|£)\s*(\d[\d,]*(?:\.\d{1,2})?\s*[kK]?)|(\d[\d,]*(?:\.\d{1,2})?)\s*(?:₹|rs\.?|inr|/-|bucks))(?=\s)',
      caseSensitive: false,
    );
    final bare = RegExp(r'\s(\+)?(\d[\d,]*(?:\.\d{1,2})?\s*[kK]?)(?=\s)');
    final billy = RegExp('(^|\\s)($_billWords)(?=\\s)', caseSensitive: false).hasMatch(text);
    if (!take(QKind.amount, marked, (m) {
      final v = parseAmount(m[2] ?? m[3]!);
      if (v == null || v == 0) return false;
      q.amount = v;
      return true;
    })) {
      if (mode == QMode.spend || billy) {
        take(QKind.amount, bare, (m) {
          final v = parseAmount(m[2]!);
          if (v == null || v == 0) return false;
          if (mode != QMode.spend && v < 1000) return false; // "Read chapter 3" isn't a bill
          q.amount = v;
          if (m[1] != null) q.income = true;
          return true;
        });
      } else {
        take(QKind.amount, _tailAmount, (m) {
          final raw = m[1]!.trim();
          final v = parseAmount(raw);
          if (v == null || v < 10000) return false; // under 100: a count, not a price
          if (RegExp(r'^(19|20)\d\d$').hasMatch(raw)) return false; // a year
          final before = RegExp(r'(\S+)\s*$').firstMatch(text.substring(0, m.start))?[1];
          if (before != null && _countWords.hasMatch(before)) return false; // "Read page 120"
          q.amount = v;
          return true;
        });
      }
    }
    if (mode == QMode.spend &&
        RegExp(r'\s(salary|income|received|refund|got paid|cashback)(?=\s)', caseSensitive: false).hasMatch(text)) {
      q.income = true;
    }
  }

  // ---------- what's left is the title ----------
  void finishTitle(AppData s, Money money) {
    var title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    title = title
        .replaceAll(
          RegExp(r'^(on|at|by|for|and|-|–|,|\.)\s+|\s+(on|at|by|for|and|the|-|–|,)$', caseSensitive: false),
          '',
        )
        .trim();
    title = title.replaceAll(RegExp(r'\s+(on|at|by|for)$', caseSensitive: false), '').trim();
    q.title = title;

    if (q.line == null && mode != QMode.spend && !ignore.contains(QKind.line)) q.line = matchLine(s, title, '');
    if (q.mcat == null && (mode == QMode.spend || q.amount != null) && !ignore.contains(QKind.mcat)) {
      q.mcat =
          matchMCat(money, title) ??
          (mode == QMode.task && q.amount != null ? (money.cats.any((c) => c.id == 'bills') ? 'bills' : null) : null);
    }
  }
}

String? _orNull(String s) => s.isEmpty ? null : s;

/// One side of a typed range: "6", "7:30 pm", "18:00".
const _clockRe = r'(\d{1,2})(?:([:.])(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?';

/// Time ranges: dashes (hyphen, en or em), or "from … to/till/until". The
/// groups line up: from, then each side's hour, separator, minutes, am/pm.
final _rangeRes = [
  RegExp('\\s(from\\s+)?$_clockRe\\s*[-–—]\\s*$_clockRe(?=\\s)', caseSensitive: false),
  RegExp('\\s(from)\\s+$_clockRe\\s+(?:to|till|until)\\s+$_clockRe(?=\\s)', caseSensitive: false),
];

/// One side of a range, as typed.
class _Clock {
  final int h, m;
  final bool? pm; // null: no am/pm
  final bool colon, lead0;
  const _Clock(this.h, this.m, this.pm, {required this.colon, required this.lead0});

  /// Null when it isn't a time of day ("25", "7:75", "13pm").
  static _Clock? of(String hh, String? sep, String? mm, String? ap) {
    final h = int.parse(hh), m = int.parse(mm ?? '0');
    final pm = ap?.toLowerCase().startsWith('p');
    if (m > 59 || h > 23 || (pm != null && (h < 1 || h > 12))) return null;
    return _Clock(h, m, pm, colon: sep == ':', lead0: hh.length == 2 && hh.startsWith('0'));
  }

  /// Said outright: am/pm, a 24-hour hour ("18", "0") or a leading zero ("09:00").
  bool get fixed => pm != null || h > 12 || h == 0 || lead0;

  /// Minutes after midnight, read as written (a 12-hour hour without am/pm: as in 24-hour time).
  int get minutes => pm == null ? h * 60 + m : ((h % 12) + (pm! ? 12 : 0)) * 60 + m;

  /// The two times a bare "6" or "12:30" can be: before and after noon.
  List<int> get halves => [(h % 12) * 60 + m, (h % 12 + 12) * 60 + m];
}

/// A typed range as start (minutes after midnight) and length, or null when
/// it isn't one. It needs am/pm, a colon or "from" ("6-7" alone is text: a
/// score, a count, "5-6 people"). A side without am/pm takes the half that
/// makes the range shortest: "6-7pm" is 6 to 7 PM, "11-1pm" 11 AM to 1 PM,
/// "10-2am" 10 PM to 2 AM. An end at or before the start is the next day.
({int start, int len})? _readRange(RegExpMatch m) {
  final from = m[1] != null;
  final a = _Clock.of(m[2]!, m[3], m[4], m[5]), b = _Clock.of(m[6]!, m[7], m[8], m[9]);
  if (a == null || b == null) return null;
  if (!from && a.pm == null && b.pm == null && !a.colon && !b.colon) return null;
  int pick(List<int> options, int Function(int) len) => options.reduce((x, y) => len(y) < len(x) ? y : x);
  final int start, end;
  if (a.fixed && b.fixed) {
    start = a.minutes;
    end = b.minutes;
  } else if (a.fixed) {
    start = a.minutes;
    end = pick(b.halves, (e) => lengthToEnd(start, e));
  } else if (b.fixed) {
    end = b.minutes;
    start = pick(a.halves, (st) => lengthToEnd(st, end));
  } else {
    // Neither said: "from 6 to 8" is the evening (like "at 6"); "6:30-7:30" reads as written.
    start = !a.colon && a.h >= 1 && a.h < 8 ? (a.h + 12) * 60 + a.m : a.minutes;
    end = pick(b.halves, (e) => lengthToEnd(start, e));
  }
  if (start == end) return null;
  return (start: start, len: lengthToEnd(start, end));
}

/// Resolved event duration in minutes: parsed duration or the user's default.
int quickEventDur(Quick q, AppData s) => q.dur ?? defaultEventLengthFromSettings(s.settings);

/// Resolved event line id: parsed #line/keyword, [activeCat], or the user's default.
String quickEventLine(Quick q, AppData s, {String? activeCat}) => q.line ?? activeCat ?? defaultEventLineFromData(s);
