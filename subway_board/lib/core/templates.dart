// Quick add templates: a named set of events, tasks and spends with no date,
// dropped on any day. Kept in the saved settings (Settings.extra) under
// [kTemplatesKey], so saves and backups carry them and older builds pass
// them through untouched. Reading is forgiving: anything malformed is left out.
import 'logic.dart';
import 'model.dart';
import 'money.dart';
import 'quick.dart';
import 'util.dart';

const kTemplatesKey = 'quickTemplates';
const kMaxTemplates = 30;
const kMaxTemplateItems = 40;
const kMaxTemplateName = 60;
const _kMaxTitle = 160;
const _kMaxDur = 7 * 24 * 60;
const _kMaxDays = 31;

enum TplKind { event, task, spend }

/// One thing a template adds.
class TplItem {
  final TplKind kind;
  final String title;

  /// Minutes after midnight. An event without one is all day; a task without
  /// one is any time that day.
  final int? time;

  /// A timed event's length in minutes (it may run past midnight).
  final int dur;

  /// An all-day event's length in days.
  final int days;

  /// Line id and its name when saved ('' = the default). The name finds the
  /// line again if the id has gone.
  final String line, lineName;

  /// Minor units. A spend's amount, or a task's bill (logged when ticked off).
  final int amount;

  /// Money category and account ('' = worked out when it's added).
  final String mcat, acct;

  /// An event that comes with a to-do linked to it (which carries [amount]).
  final bool todo;

  /// A spend that's left out of budgets ([Txn.excluded]).
  final bool excluded;

  const TplItem({
    required this.kind,
    required this.title,
    this.time,
    this.dur = 30,
    this.days = 1,
    this.line = '',
    this.lineName = '',
    this.amount = 0,
    this.mcat = '',
    this.acct = '',
    this.todo = false,
    this.excluded = false,
  });

  bool get allDay => kind == TplKind.event && time == null;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'title': title,
    'time': ?time,
    if (kind == TplKind.event && time != null) 'dur': dur,
    if (allDay && days != 1) 'days': days,
    if (line.isNotEmpty) 'line': line,
    if (lineName.isNotEmpty) 'lineName': lineName,
    if (amount > 0) 'amount': amount,
    if (mcat.isNotEmpty) 'mcat': mcat,
    if (acct.isNotEmpty) 'acct': acct,
    if (todo) 'todo': true,
    if (excluded) 'excluded': true,
  };

  /// Null when [raw] isn't a usable item.
  static TplItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = TplKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final title = raw['title'];
    if (kind == null || title is! String) return null;
    int? number(String k) => switch (raw[k]) {
      final num n when n.isFinite => n.round(),
      _ => null,
    };
    String text(String k) => switch (raw[k]) {
      final String v => clip(v, _kMaxTitle),
      _ => '',
    };
    final time = number('time');
    final amount = number('amount') ?? 0;
    if (kind == TplKind.spend ? amount <= 0 : title.trim().isEmpty) return null;
    return TplItem(
      kind: kind,
      title: clip(title.trim(), _kMaxTitle),
      time: time != null && time >= 0 && time < 1440 ? time : null,
      dur: (number('dur') ?? 30).clamp(1, _kMaxDur),
      days: (number('days') ?? 1).clamp(1, _kMaxDays),
      line: text('line'),
      lineName: text('lineName'),
      amount: amount < 0 ? 0 : amount,
      mcat: text('mcat'),
      acct: text('acct'),
      todo: kind == TplKind.event && raw['todo'] == true,
      excluded: kind == TplKind.spend && raw['excluded'] == true,
    );
  }
}

/// A named set of items.
class Template {
  final String id, name;
  final List<TplItem> items;
  const Template({required this.id, required this.name, required this.items});

  Template renamed(String to) => Template(id: id, name: cleanTemplateName(to), items: items);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'items': [for (final i in items) i.toJson()],
  };
}

String cleanTemplateName(String s) => clip(s.replaceAll(RegExp(r'\s+'), ' ').trim(), kMaxTemplateName);

/// The templates saved in [raw] (the value under [kTemplatesKey]); entries
/// with no id, name or usable item are left out.
List<Template> templatesFrom(Object? raw) {
  if (raw is! List) return [];
  final out = <Template>[];
  final ids = <String>{};
  for (final t in raw) {
    if (out.length >= kMaxTemplates) break;
    if (t case {'id': final String id, 'name': final String name, 'items': final List<Object?> list}) {
      final items = list.map(TplItem.fromJson).nonNulls.take(kMaxTemplateItems).toList();
      final clean = cleanTemplateName(name);
      if (id.isEmpty || clean.isEmpty || items.isEmpty || !ids.add(id)) continue;
      out.add(Template(id: id, name: clean, items: items));
    }
  }
  return out;
}

// ---------- typing one ----------

final _kindPrefix = RegExp(r'^\s*(task|todo|event|spend|money)\s*:\s*', caseSensitive: false);
final _allDayWords = RegExp(r'(^|\s)all[- ]?day(?=\s|$)', caseSensitive: false);

/// One typed line as an item, read by the quick-add parser, or null when
/// there's nothing to add (no title, or "spend:" without an amount).
///
/// With no "task:", "event:" or "spend:" in front: a time (or "all day") makes
/// an event, an amount makes a spend, anything else is a task. A day in the
/// line is dropped, since the day is picked when the template is used.
TplItem? templateLine(String input, AppData s) {
  var text = input;
  TplKind? kind;
  if (_kindPrefix.firstMatch(text) case final m?) {
    kind = switch (m[1]!.toLowerCase()) {
      'event' => TplKind.event,
      'spend' || 'money' => TplKind.spend,
      _ => TplKind.task,
    };
    text = text.substring(m.end);
  }
  final allDay = kind != TplKind.spend && kind != TplKind.task && _allDayWords.hasMatch(text);
  if (allDay) text = text.replaceFirst(_allDayWords, ' ');
  if (text.trim().isEmpty) return null;
  if (kind == null) {
    if (allDay || parseQuick(text, QMode.event, s, s.money).time != null) {
      kind = TplKind.event;
    } else {
      final sp = parseQuick(text, QMode.spend, s, s.money);
      kind = sp.amount != null && !sp.income ? TplKind.spend : TplKind.task;
    }
  }
  return switch (kind) {
    TplKind.event => _eventLine(text, s, allDay: allDay),
    TplKind.task => _taskLine(text, s),
    TplKind.spend => _spendLine(text, s),
  };
}

TplItem? _eventLine(String text, AppData s, {required bool allDay}) {
  final q = parseQuick(text, QMode.event, s, s.money);
  if (q.title.isEmpty) return null;
  final line = quickEventLine(q, s);
  final amount = q.amount ?? 0;
  return TplItem(
    kind: TplKind.event,
    title: clip(q.title, _kMaxTitle),
    time: allDay ? null : (q.time ?? 9 * 60),
    dur: quickEventDur(q, s).clamp(1, _kMaxDur),
    line: line,
    lineName: s.lineOf(line).name,
    amount: amount,
    mcat: amount > 0 ? (matchMCat(s.money, q.title) ?? '') : '',
    todo: amount > 0, // an amount rides on a to-do, as in quick add
  );
}

TplItem? _taskLine(String text, AppData s) {
  final q = parseQuick(text, QMode.task, s, s.money);
  if (q.title.isEmpty) return null;
  final line = q.line ?? s.lines.first.id;
  return TplItem(
    kind: TplKind.task,
    title: clip(q.title, _kMaxTitle),
    time: q.time,
    line: line,
    lineName: s.lineOf(line).name,
    amount: q.amount ?? 0,
    mcat: q.amount != null ? (q.mcat ?? '') : '',
  );
}

TplItem? _spendLine(String text, AppData s) {
  final q = parseQuick(text, QMode.spend, s, s.money);
  final amount = q.amount;
  if (amount == null || amount <= 0 || q.income) return null;
  var title = q.title;
  var acct = '';
  for (final a in s.money.liveAccounts) {
    final re = RegExp('(^|\\s)((from|via|by)\\s+)?${RegExp.escape(a.name.trim())}(?=\\s|\$)', caseSensitive: false);
    if (a.name.trim().isEmpty || !re.hasMatch(title)) continue;
    acct = a.id;
    title = title.replaceFirst(re, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    break;
  }
  return TplItem(
    kind: TplKind.spend,
    title: clip(title, _kMaxTitle),
    amount: amount,
    mcat: q.has(QKind.mcat) ? q.mcat! : (matchMCat(s.money, title) ?? ''),
    acct: acct,
  );
}

// ---------- saving a day ----------

/// What [day] (YYYY-MM-DD) holds, as template items: the events that start on
/// it (with their to-do, if they were made with one), the other tasks due on
/// it, and what was spent on it. Payments a bill logged are left out: the
/// bill itself carries the amount.
List<TplItem> templateItemsOf(AppData s, String day) {
  final d0 = dms(day);
  final out = <TplItem>[];
  final linked = <String>{};
  final evs = occurrences(s, d0, addDays(d0, 1)).where((e) => dstr(e.start) == day).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  for (final e in evs) {
    final id = e.task ?? s.events.where((x) => x.id == e.seriesId).firstOrNull?.task;
    final t = id == null || linked.contains(id) ? null : s.tasks.where((x) => x.id == id).firstOrNull;
    if (t != null) linked.add(t.id);
    final at = DateTime.fromMillisecondsSinceEpoch(e.start);
    out.add(
      TplItem(
        kind: TplKind.event,
        title: clip(e.title, _kMaxTitle),
        time: e.allDay ? null : at.hour * 60 + at.minute,
        dur: ((e.end - e.start) / kMin).round().clamp(1, _kMaxDur),
        days: e.allDay ? ((e.end - e.start) / kDay).round().clamp(1, _kMaxDays) : 1,
        line: e.cat,
        lineName: s.lineOf(e.cat).name,
        amount: t?.amount ?? 0,
        mcat: t?.mcat ?? '',
        acct: t?.acct ?? '',
        todo: t != null,
      ),
    );
  }
  for (final t in s.tasks.where((t) => t.due == day && !linked.contains(t.id))) {
    out.add(
      TplItem(
        kind: TplKind.task,
        title: clip(t.title, _kMaxTitle),
        time: t.time,
        line: t.cat,
        lineName: s.lineOf(t.cat).name,
        amount: t.amount,
        mcat: t.mcat,
        acct: t.acct,
      ),
    );
  }
  for (final x in s.money.txns) {
    if (x.type != 'spend' || x.task != null || x.amount <= 0 || dstr(x.at) != day) continue;
    out.add(
      TplItem(
        kind: TplKind.spend,
        title: clip(x.title, _kMaxTitle),
        amount: x.amount,
        mcat: x.cat,
        acct: x.acct,
        excluded: x.excluded,
      ),
    );
  }
  return out.where((i) => i.kind == TplKind.spend || i.title.trim().isNotEmpty).toList();
}

// ---------- using one ----------

/// The line [i] goes on: the saved one, else the one with its name, else the default.
String templateLineId(TplItem i, AppData s) {
  final same = s.lines.where((l) => l.id == i.line).firstOrNull;
  if (same != null && (i.lineName.isEmpty || same.name == i.lineName)) return same.id;
  final named = s.lines.where((l) => i.lineName.isNotEmpty && l.name.toLowerCase() == i.lineName.toLowerCase());
  return named.firstOrNull?.id ?? same?.id ?? defaultEventLineFromData(s);
}

/// The spending category [i] is logged under: the saved one while it's still
/// there, else what [guess] makes of its title.
String templateCatId(TplItem i, Money m, String Function(String title) guess) {
  if (m.cats.any((c) => c.id == i.mcat && !c.archived && !c.income)) return i.mcat;
  return guess(i.title);
}

/// The event [i] becomes on [day].
Event templateEvent(TplItem i, String day, AppData s) {
  final d = DateTime.fromMillisecondsSinceEpoch(dms(day));
  final t = i.time;
  final start = t == null ? dms(day) : DateTime(d.year, d.month, d.day, t ~/ 60, t % 60).millisecondsSinceEpoch;
  return Event(
    id: uid(),
    title: i.title,
    cat: templateLineId(i, s),
    catManual: true,
    start: start,
    end: t == null ? addDays(start, i.days) : start + i.dur * kMin,
    allDay: t == null,
  );
}
