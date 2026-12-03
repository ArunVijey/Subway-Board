// The week and month views, and the agenda cards and day headers they share with Today.
part of 'board.dart';

List<Widget> _weekSlivers(BuildContext context, AppState app, {required int day0, required Animation<double> intro}) {
  final items = <Widget>[];
  var k = 0;
  Widget enter(Widget w) => Entrance(intro: intro, index: k++, child: w);
  final w0 = app.calendarPrefs.weekViewFirst(day0);

  for (var i = 0; i < 7; i++) {
    final d = addDays(w0, i), d1 = addDays(d, 1);
    final evs = occurrences(app.s, d, d1).where((e) => app.activeCat == null || e.cat == app.activeCat).toList();
    final allDay = evs.where((e) => e.allDay).toList()..sort((a, b) => a.start.compareTo(b.start));
    final timed = evs.where((e) => !e.allDay).toList()..sort((a, b) => a.start.compareTo(b.start));
    final tasks = app.tasksFor(dstr(d));
    // An empty day is just its heading, one quiet line, so the busy days
    // (and today) come up sooner.
    final empty = evs.isEmpty && tasks.isEmpty;
    items.add(
      enter(
        DayHeader(
          day: d,
          count: evs.length,
          first: i == 0,
          empty: empty,
          summary: empty ? 'NO DEPARTURES' : null,
          onTap: () {
            app.setSel(dstr(d));
            app.setBoardView('day');
          },
        ),
      ),
    );
    if (!empty) _addAgenda(items, enter, app, d, [...allDay, ...timed], tasks);
  }
  return [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      sliver: SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => items[i]),
    ),
  ];
}

/// One day's cards under its heading: events, then tasks, or "nothing" for neither.
void _addAgenda(
  List<Widget> items,
  Widget Function(Widget) enter,
  AppState app,
  int day,
  List<Event> evs,
  List<Task> tasks,
) {
  if (evs.isEmpty && tasks.isEmpty) items.add(enter(const _EmptyDay()));
  for (final ev in evs) {
    items.add(
      enter(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: AgendaCard(key: ValueKey('${ev.id}@$day'), ev: ev, day0: day, onTap: () => app.openForm(ev)),
        ),
      ),
    );
  }
  for (final t in tasks) {
    items.add(
      enter(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: AgendaTask(key: ValueKey('t${t.id}@$day'), task: t),
        ),
      ),
    );
  }
}

// Month view: a calendar grid (dots in each day's line colors, a ring for
// tasks due), and the picked day's agenda underneath.

List<Widget> _monthSlivers(
  BuildContext context,
  AppState app,
  Pal pal, {
  required int day0,
  required Animation<double> intro,
}) {
  final d = DateTime.fromMillisecondsSinceEpoch(day0);
  final first = DateTime(d.year, d.month).millisecondsSinceEpoch;
  final days = DateTime(d.year, d.month + 1, 0).day;
  final ws = app.calendarPrefs.weekStart;
  final lead = (DateTime(d.year, d.month).weekday - ws + 7) % 7;
  final today = todayStr();
  final (colors, taskDays) = _monthMarks(app, first, days);

  Widget cell(int i) {
    if (i < 0 || i >= days) return const Expanded(child: SizedBox(height: 56));
    final t = DateTime(d.year, d.month, i + 1).millisecondsSinceEpoch;
    final k = dstr(t);
    return _MonthCell(
      app: app,
      pal: pal,
      t: t,
      n: i + 1,
      cats: colors[k] ?? const [],
      hasTasks: (taskDays[k] ?? 0) > 0,
      isToday: k == today,
    );
  }

  final rows = ((lead + days) / 7).ceil();
  final headStyle = Typo.tag(color: pal.sub);
  final grid = Padding(
    padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
    child: Column(
      children: [
        Row(
          children: [
            for (final w in weekdayInitials(ws))
              Expanded(
                child: Center(child: Text(w, style: headStyle)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var r = 0; r < rows; r++) Row(children: [for (var c = 0; c < 7; c++) cell(r * 7 + c - lead)]),
      ],
    ),
  );

  // The picked day, as in the week agenda.
  final sel = dms(app.sel);
  final dayEvs =
      occurrences(app.s, sel, addDays(sel, 1)).where((e) => app.activeCat == null || e.cat == app.activeCat).toList()
        ..sort((a, b) => a.allDay != b.allDay ? (a.allDay ? -1 : 1) : a.start.compareTo(b.start));
  final items = <Widget>[];
  var k = 0;
  Widget enter(Widget w) => Entrance(intro: intro, index: k++, child: w);
  items.add(enter(DayHeader(day: sel, count: dayEvs.length, first: true, onTap: () => app.setBoardView('day'))));
  _addAgenda(items, enter, app, sel, dayEvs, app.tasksFor(app.sel));

  return [
    SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          grid,
          Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 16), color: pal.rule),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items),
          ),
        ],
      ),
    ),
  ];
}

/// For the month starting at [first] ([days] long): each day's line ids
/// (distinct, in board order) and how many open tasks fall due on it.
(Map<String, List<String>>, Map<String, int>) _monthMarks(AppState app, int first, int days) {
  final end = addDays(first, days);
  final evs = occurrences(app.s, first, end).where((e) => app.activeCat == null || e.cat == app.activeCat);
  final colors = <String, List<String>>{};
  for (final e in evs) {
    // Multi-day events mark every day they cover.
    for (var t = sod(e.start); t < e.end && t < end; t = addDays(t, 1)) {
      if (t < first) continue;
      final list = colors.putIfAbsent(dstr(t), () => []);
      if (!list.contains(e.cat)) list.add(e.cat);
    }
  }
  final taskDays = <String, int>{};
  for (final t in app.s.tasks) {
    if (t.done || t.due.isEmpty || (app.activeCat != null && t.cat != app.activeCat)) continue;
    taskDays[t.due] = (taskDays[t.due] ?? 0) + 1;
  }
  return (colors, taskDays);
}

/// One day in the month grid: its number (filled when picked, ringed for
/// today), then up to three line dots and a ring if tasks are due.
class _MonthCell extends StatelessWidget {
  final AppState app;
  final Pal pal;
  final int t, n;
  final List<String> cats;
  final bool hasTasks, isToday;
  const _MonthCell({
    required this.app,
    required this.pal,
    required this.t,
    required this.n,
    required this.cats,
    required this.hasTasks,
    required this.isToday,
  });

  @override
  Widget build(BuildContext context) {
    final k = dstr(t);
    final sel = k == app.sel;
    final lines = cats.map(app.lineOf).toList();
    final numColor = sel ? pal.onFg : (isToday ? pal.accentInk : pal.text);
    return Expanded(
      child: Semantics(
        button: true,
        selected: sel,
        label:
            '${weekdayLong(t)} ${monthDay(t)}${lines.isNotEmpty ? ', ${cats.length} lines busy' : ''}${hasTasks ? ', tasks due' : ''}',
        excludeSemantics: true,
        child: Pressable(
          scale: .9,
          onTap: () {
            if (sel) {
              app.setBoardView('day');
            } else {
              app.setSel(k);
            }
          },
          child: SizedBox(
            height: 56,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: Motion.tint,
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: sel ? pal.onBg : Colors.transparent,
                    border: isToday && !sel ? Border.all(color: pal.accentInk, width: 2) : null,
                  ),
                  child: Text('$n', style: Typo.heading(color: numColor).num.heavy),
                ),
                const SizedBox(height: 4),
                SizedBox(height: 6, child: _dots(lines)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _dots(List<Line> lines) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final l in lines.take(3))
        Container(
          width: 6,
          height: 6,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: BoxDecoration(color: hexColor(l.color), shape: BoxShape.circle),
        ),
      if (hasTasks)
        Container(
          width: 6,
          height: 6,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: pal.sub, width: 1.4),
          ),
        ),
    ],
  );
}

/// Day heading in the agenda; tapping it opens that day on the board.
class DayHeader extends StatelessWidget {
  final int day, count;
  final bool first;
  final VoidCallback onTap;

  /// Replaces "N DEPARTURES" (the Today tab's "3 DEPARTURES · 2 TO DO · ₹569").
  final String? summary;

  /// Nothing on this day: the heading stands alone, tighter and quieter,
  /// with [summary] saying so (instead of an empty card under it).
  final bool empty;
  const DayHeader({
    super.key,
    required this.day,
    required this.count,
    required this.first,
    required this.onTap,
    this.summary,
    this.empty = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final isToday = dstr(day) == todayStr();
    final dt = DateTime.fromMillisecondsSinceEpoch(day);
    final quiet = empty && !isToday;
    final big = Typo.rowTitle(color: isToday ? pal.accentInk : (quiet ? pal.sub : pal.text)).heavy;
    final said = summary ?? (count > 0 ? '$count ${count == 1 ? 'departure' : 'departures'}' : '');
    // One announcement: the day in words and what's on it (the texts would
    // repeat it in capitals).
    return Semantics(
      button: true,
      label:
          '${dayHeading(day, long: true)}${isToday ? ', today' : ''}${said.isEmpty ? '' : ', ${said.toLowerCase()}'}',
      hint: 'Open the day',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        scale: .98,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(2, first ? 14 : (empty ? 12 : 22), 2, empty ? 4 : 10),
          // The day keeps its natural width so the summary gets all the rest;
          // only on a very narrow screen does the day shrink to fit.
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - 28)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(weekdayShort(day).toUpperCase(), style: big),
                        const SizedBox(width: 7),
                        Text(
                          '${monthShort(day).toUpperCase()} ${dt.day}',
                          style: big.copyWith(color: quiet ? pal.placeholder : pal.sub),
                        ),
                        if (isToday) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 7),
                            decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(3)),
                            child: Text('TODAY', style: Typo.tag(color: pal.onAccent)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    summary ?? (count > 0 ? '$count ${count == 1 ? 'DEPARTURE' : 'DEPARTURES'}' : ''),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Typo.tag(color: empty ? pal.placeholder : pal.sub),
                  ),
                ),
                const SizedBox(width: 4),
                Opacity(
                  opacity: .5,
                  child: Transform.rotate(
                    angle: -math.pi / 2,
                    child: SvgIcon('chev', size: 14, color: pal.sub),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A task in the week agenda: an outlined card with a round check.
class AgendaTask extends StatelessWidget {
  final Task task;
  const AgendaTask({super.key, required this.task});
  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final t = task;
    final line = app.lineOf(t.cat);
    final overdue = t.overdue(nowMs());
    final sub = [
      if (dueWhen(overdue ? dueLabel(t.due, nowMs()) : '', t.time, use24h: app.use24h) case final w when w.isNotEmpty)
        w,
      if (t.isBill) app.cash(t.amount),
      if (t.repeat.isNotEmpty) '↻',
    ].join('  ·  ');
    return Semantics(
      button: true,
      // Just the kind: the card's own texts follow (the title once).
      label: 'Task',
      child: Pressable(
        scale: .97,
        onTap: () => openTaskSheet(context, t),
        child: Container(
          padding: const EdgeInsets.fromLTRB(2, 2, 14, 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.rule, width: 1.4),
          ),
          child: Row(
            children: [
              TaskCheck(
                done: false,
                color: inkFor(hexColor(line.color), pal),
                size: 22,
                onTap: () => app.setTaskDone(t.id, true),
                label: 'Complete ${t.title}',
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Typo.heading(height: 1.15, color: pal.text),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Typo.meta(color: overdue ? pal.red : pal.sub).strong,
                      ),
                  ],
                ),
              ),
              if (t.star) SvgIcon('star-on', size: 18, color: pal.accentInk),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Container(
      height: 46,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.rule, width: 1.4),
      ),
      child: Text('NO DEPARTURES', style: Typo.label(color: pal.placeholder)),
    );
  }
}

/// The line badge's fill on a line-coloured agenda card, for a letter in
/// [onC]: darker under white letters, lighter under black ones.
Color agendaBadgeShade(Color onC) => (onC == Colors.black ? Colors.white : Colors.black).withValues(alpha: .18);

/// How faded an ended agenda card is: its text on the line colour and on
/// the line badge keep 3:1 over the page ([fadedFor]).
double endedOpacity(Color c, Color onC, Pal pal) =>
    fadedFor([(onC, c), (onC, Color.alphaBlend(agendaBadgeShade(onC), c))], pal.bg);

/// Agenda card: filled with the line color (outlined for all-day events),
/// title over "time at place". The ongoing event turns yellow with progress.
class AgendaCard extends StatelessWidget {
  final Event ev;
  final int day0;
  final VoidCallback onTap;
  const AgendaCard({super.key, required this.ev, required this.day0, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    final line = app.lineOf(ev.cat);
    final c = hexColor(line.color);
    final onC = darkTextOn(line.color) ? Colors.black : Colors.white;
    final now = nowMs();
    final reduce = MediaQuery.disableAnimationsOf(context);
    final live = !ev.allDay && now >= ev.start && now <= ev.end;
    final past = !ev.allDay && ev.end < now;

    final fg = live
        ? Colors.black
        : ev.allDay
        ? pal.text
        : onC;
    final sub = _when(app);
    final link = meetLink(ev);
    final pct = live ? ((now - ev.start) / math.max(1, ev.end - ev.start)).clamp(0.0, 1.0) : 0.0;
    final task = app.taskOfEvent(ev);
    final ticked = task != null && app.linkDone(task, dstr(math.max(ev.start, day0)));
    final subLine = task != null && task.isBill ? '$sub · ${app.cash(task.amount)}${ticked ? ' paid' : ''}' : sub;

    final body = Stack(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(task != null ? 3 : 14, task != null ? 4 : 11, 12, task != null ? 5 : 12),
          child: Row(
            children: [
              if (task != null)
                TaskCheck(
                  done: ticked,
                  color: fg,
                  size: 22,
                  onTap: () => app.tickLinked(ev),
                  label: ticked
                      ? (task.repeat.isEmpty ? 'Mark ${task.title} not done' : '${task.title}, done')
                      : 'Complete ${task.title}',
                ),
              // The card's label says these; read out again they'd repeat it.
              Expanded(
                child: ExcludeSemantics(
                  child: _texts(fg: fg, live: live, ticked: ticked, subLine: subLine, reduce: reduce),
                ),
              ),
              if (link != null) ...[const SizedBox(width: 8), _JoinChip(link: link)],
              const SizedBox(width: 10),
              ExcludeSemantics(
                child: _badge(line.label, c: c, onC: onC, fg: fg, live: live),
              ),
            ],
          ),
        ),
        if (live) Positioned(left: 0, right: 0, bottom: 0, height: 3, child: _progress(pal, pct)),
      ],
    );
    final card = _card(pal, body, c: c, live: live, reduce: reduce);
    final label =
        '${live ? 'Live: ' : ''}${ev.title}, $subLine${task == null
            ? ''
            : ticked
            ? ', done'
            : ', to do'}';
    final tile = _tile(card, label: label, opacity: past ? endedOpacity(c, onC, pal) : 1);
    return _withStillGoing(tile, app, now);
  }

  /// The card as one button for TalkBack, faded once it has ended.
  Widget _tile(Widget card, {required String label, required double opacity}) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      scale: .97,
      onTap: onTap,
      child: AnimatedOpacity(duration: const Duration(milliseconds: 400), opacity: opacity, child: card),
    ),
  );

  /// Just ended today: "Still going?" under the card, not faded with it.
  Widget _withStillGoing(Widget tile, AppState app, int now) {
    if (!(dstr(day0) == todayStr() && app.canStillGo(ev, now))) return tile;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: StillGoingChip(ev: ev),
        ),
      ],
    );
  }

  /// The line's letter. On the yellow live card the badge keeps the line
  /// colour, so the line still reads. On a line-coloured card it's a shade of
  /// the card, pushed away from the letter's colour so the letter keeps its
  /// contrast (AA, theme_contrast_test).
  Widget _badge(String label, {required Color c, required Color onC, required Color fg, required bool live}) =>
      Container(
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: ev.allDay || live ? c : agendaBadgeShade(onC)),
        child: Text(label, style: Typo.tag(color: ev.allDay || live ? onC : fg).tight),
      );

  /// How far through the live event we are, along the card's bottom edge.
  static Widget _progress(Pal pal, double pct) => ColoredBox(
    color: pal.liveProgTrack,
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: pct),
      duration: Motion.smoothDur,
      curve: Motion.smooth,
      builder: (_, v, _) => FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: v.clamp(0.0, 1.0),
        child: ColoredBox(color: pal.liveProgFill),
      ),
    ),
  );

  /// The card behind [body]: the line colour, a tint with a border for
  /// all-day, or the breathing accent while live.
  Widget _card(Pal pal, Widget body, {required Color c, required bool live, required bool reduce}) {
    final radius = BorderRadius.circular(14);
    BoxDecoration deco(Color color) => BoxDecoration(
      color: color,
      borderRadius: radius,
      border: ev.allDay ? Border.all(color: c, width: 1.6) : null,
    );
    return ClipRRect(
      borderRadius: radius,
      child: live
          ? _Breathe(
              animate: !reduce,
              builder: (color) => DecoratedBox(
                decoration: deco(color),
                child: RepaintBoundary(child: body),
              ),
            )
          : DecoratedBox(
              decoration: deco(ev.allDay ? c.withValues(alpha: pal.light ? .14 : .16) : c),
              child: body,
            ),
    );
  }

  /// When (and where): "10:00 – 12:00", "Until 14:00 at Hangar 2", "Day 2 of 3".
  String _when(AppState app) {
    String t(int ms) => fmtT(ms, use24h: app.use24h);
    final String sub;
    if (ev.allDay) {
      final tot = ((ev.end - ev.start) / kDay).round();
      final when = tot > 1 ? 'Day ${((day0 - ev.start) / kDay).round() + 1} of $tot' : 'All day';
      sub = ev.loc.isNotEmpty ? '$when · ${ev.loc}' : when;
    } else {
      final when = ev.start < day0 ? 'Until ${t(ev.end)}' : t(ev.start);
      sub = ev.loc.isNotEmpty
          ? '$when at ${ev.loc}'
          : ev.start < day0
          ? when
          : '$when – ${t(ev.end)}';
    }
    return sub;
  }

  /// LIVE tag and title (struck through once its task is done), and the line under it.
  Widget _texts({
    required Color fg,
    required bool live,
    required bool ticked,
    required String subLine,
    required bool reduce,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (live) ...[_LiveTag(onYellow: true, pulse: !reduce, compact: true), const SizedBox(width: 7)],
            Flexible(
              child: Text(
                ev.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Typo.heading(height: 1.15, color: fg).copyWith(
                  decoration: ticked ? TextDecoration.lineThrough : TextDecoration.none,
                  decorationColor: fg,
                  decorationThickness: 2,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          '${ev.seriesId != null ? '↻ ' : ''}$subLine',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Typo.meta(color: fg).strong,
        ),
      ],
    );
  }
}

/// The accent breathing towards its glow, [Pal.accentHi] (3 s), like the live row.
class _Breathe extends StatefulWidget {
  final bool animate;
  final Widget Function(Color) builder;
  const _Breathe({required this.animate, required this.builder});
  @override
  State<_Breathe> createState() => _BreatheState();
}

class _BreatheState extends State<_Breathe> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.glow);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return !widget.animate
        ? widget.builder(pal.accent)
        : AnimatedBuilder(
            animation: _c,
            builder: (_, _) =>
                widget.builder(Color.lerp(pal.accent, pal.accentHi, Curves.easeInOutSine.transform(_c.value))!),
          );
  }
}
