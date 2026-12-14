// Board tab: the departure list for the selected day, or a 7-day agenda.
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/store.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/money.dart' show monthKey;
import '../core/tasks.dart';
import '../core/util.dart';
import 'all_departed.dart';
import 'first_hint.dart';
import 'haptics.dart';
import 'motion.dart';
import 'settings.dart';
import 'suggest_chip.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

part 'board_agenda.dart';
part 'board_row.dart';

/// Line filter: the lines not picked fade back this far.
const _kOtherLineOpacity = .3;

class BoardView extends StatefulWidget {
  const BoardView({super.key});
  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with SingleTickerProviderStateMixin {
  /// Drives the staggered entrance; replayed whenever the board epoch changes.
  late final AnimationController _intro = AnimationController(vsync: this, duration: Entrance.total);
  int? _epoch;

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => a.viewSig);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    _epoch = Entrance.sync(context, _intro, seen: _epoch, epoch: app.boardEpoch);
    final month = app.boardView == 'month';
    // Week and month views share what the day-only controls hide.
    final week = app.boardView == 'week' || month;

    // The all-day toggle belongs to the selected day (day view only).
    final d0 = dms(app.sel);
    // The day's departures, worked out once per build (the clock rebuilds it every minute).
    final day = week ? const <Event>[] : _dayEvents(app, d0);
    final allDayCount = day.where((e) => e.allDay).length;
    final showAllDay = !week && app.showAllDay && allDayCount > 0;
    final thisMonth = monthKey(d0) == monthKey(nowMs());
    // The week's name is in the header already, so the week view's list is just departures.
    final label = month
        ? (thisMonth ? 'THIS MONTH' : 'MONTH')
        : week
        ? 'DEPARTURES'
        : showAllDay
        ? 'ALL-DAY'
        : 'DEPARTURES';
    // Today only: an arrow by DEPARTURES folds the finished departures in and out.
    final doneCount = week || showAllDay || app.sel != todayStr() ? 0 : _ended(app, day, nowMs()).folded.length;

    return CollapsingPage(
      scrollKey: PageStorageKey('board-${app.boardView}-$d0-${month ? monthKey(d0) : ''}-$showAllDay'),
      head: _boardHeadConfig(context, app, pal),
      subHeader: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _LineFilter(allDayCount: week ? 0 : allDayCount, showAllDay: showAllDay),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 0, 10),
          child: _headingRow(app, label: label, doneCount: doneCount),
        ),
      ],
      bottomPad: 48,
      wrapScroll: (child) => _Swipe(
        onSwipe: (n) {
          app.seeHint(Hint.swipeDay.id);
          _step(app, n, day0: d0, week: week, month: month);
        },
        child: child,
      ),
      panelSlivers: month
          ? _monthSlivers(context, app, pal, day0: d0, intro: _intro)
          : week
          ? _weekSlivers(context, app, day0: d0, intro: _intro)
          : _daySlivers(context, app, pal, day0: d0, all: day, intro: _intro),
    );
  }

  /// DEPARTURES (or N ENDED ⌄, ALL-DAY, THIS MONTH) and the DAY / WEEK /
  /// MONTH switch; under each other when large text won't fit them side by side.
  Widget _headingRow(AppState app, {required String label, required int doneCount}) => LayoutBuilder(
    builder: (context, box) {
      final heading = AnimatedSwitcher(
        duration: Motion.tint,
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
        child: doneCount == 0
            ? Align(
                key: ValueKey(label),
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(label, style: Typo.label(color: Pal.of(context).sub)),
                ),
              )
            : Align(
                key: ValueKey('$label-done'),
                alignment: Alignment.centerLeft,
                child: _EndedHeading(label: label, doneCount: doneCount),
              ),
      );
      final seg = Segmented<String>(
        options: const [('day', 'DAY'), ('week', 'WEEK'), ('month', 'MONTH')],
        value: app.boardView,
        onChanged: app.setBoardView,
      );
      final scale = MediaQuery.textScalerOf(context).scale(1.0);
      if (box.maxWidth <= 380 && scale > 1.25) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: seg),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: heading),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: seg),
          ),
        ],
      );
    },
  );

  /// A swipe: [n] days, weeks or months on. A month keeps the day of the
  /// month, inside shorter months (Jan 31 → Feb 28).
  void _step(AppState app, int n, {required int day0, required bool week, required bool month}) {
    if (!month) return app.shiftDay(n * (week ? 7 : 1));
    final d = DateTime.fromMillisecondsSinceEpoch(day0);
    final last = DateTime(d.year, d.month + n + 1, 0).day;
    app.setSel(dstr(DateTime(d.year, d.month + n, math.min(d.day, last)).millisecondsSinceEpoch));
  }
}

/// Horizontal swipe = next/previous day (same thresholds as the web app).
class _Swipe extends StatefulWidget {
  final Widget child;
  final ValueChanged<int> onSwipe;
  const _Swipe({required this.child, required this.onSwipe});
  @override
  State<_Swipe> createState() => _SwipeState();
}

class _SwipeState extends State<_Swipe> {
  Offset? _start, _last;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: (d) => _start = _last = d.globalPosition,
    onHorizontalDragUpdate: (d) => _last = d.globalPosition,
    onHorizontalDragEnd: (_) {
      final s = _start, l = _last;
      _start = _last = null;
      if (s == null || l == null) return;
      final dx = l.dx - s.dx, dy = l.dy - s.dy;
      if (dx.abs() > 60 && dx.abs() > dy.abs() * 1.5) {
        buzz();
        widget.onSwipe(dx < 0 ? 1 : -1);
      }
    },
    child: widget.child,
  );
}

/// The departures on the day starting [d0], with the line filter applied.
List<Event> _dayEvents(AppState app, int d0) =>
    occurrences(app.s, d0, addDays(d0, 1)).where((e) => app.activeCat == null || e.cat == app.activeCat).toList();

/// The timed departures in [all] that have already ended, in order: the ones
/// that just ended and offer "Still going?" (`going`, they stay out on the
/// board) and the rest (`folded`, away until the arrow by DEPARTURES).
({List<Event> folded, List<Event> going}) _ended(AppState app, List<Event> all, int now) {
  final ended = all.where((e) => !e.allDay && e.end < now).toList()..sort((a, b) => a.start.compareTo(b.start));
  final going = ended.where((e) => app.canStillGo(e, now)).toList();
  return (folded: ended.where((e) => !going.contains(e)).toList(), going: going);
}

/// Departures that just ended and offer "Still going?": out on the board,
/// marked ENDED, above what's next.
List<Widget> _goingRows(AppState app, List<Event> going, {required int day0}) => [
  for (final ev in going)
    BoardRow(
      key: ValueKey('going-${ev.id}'),
      ev: ev,
      day0: day0,
      isToday: true,
      done: true,
      primaryLive: false,
      next: false,
      onTap: () => app.openForm(ev),
    ),
];

/// One day of the departure board as slivers inside [CollapsingPage].
List<Widget> _daySlivers(
  BuildContext context,
  AppState app,
  Pal pal, {
  required int day0,
  required List<Event> all,
  required Animation<double> intro,
}) {
  final now = nowMs(), d0 = day0, isToday = dstr(d0) == todayStr();
  final allDay = all.where((e) => e.allDay).toList();
  final showAllDay = app.showAllDay && allDay.isNotEmpty;
  final list = showAllDay
      ? allDay
      : (all.where((e) => !e.allDay && !(isToday && e.end < now)).toList()..sort((a, b) => a.start.compareTo(b.start)));

  // Yellow = first live departure. Highlighted = the one right after it (or the first if nothing is live).
  final liveIdx = isToday && !showAllDay ? list.indexWhere((e) => now >= e.start && now <= e.end) : -1;
  final nextIdx = isToday && !showAllDay ? (liveIdx == 0 ? 1 : 0) : -1;

  // Finished departures, folded away until the arrow by DEPARTURES opens them.
  final ended = isToday && !showAllDay ? _ended(app, all, now) : (folded: const <Event>[], going: const <Event>[]);
  final done = ended.folded;
  final doneGroup = done.isEmpty ? null : _doneGroup(app, done, day0: d0, isToday: isToday, intro: intro);
  final going = _goingRows(app, ended.going, day0: d0);

  // Tasks due this day (and overdue ones, today) ride below the departures.
  final tasks = showAllDay ? const <Task>[] : app.tasksFor(dstr(d0));
  final todo = <Widget>[
    if (tasks.isNotEmpty) GroupHead('TO DO', count: tasks.length),
    for (final t in tasks) TaskRow(key: ValueKey('todo-${t.id}|${t.due}'), task: t, swipe: true, showDue: false),
    if (tasks.isNotEmpty) const FirstHint(Hint.swipeTask),
    const FirstHint(Hint.swipeDay),
  ];

  if (list.isEmpty) {
    // Today had departures and the last one has gone: the end-of-day board.
    final departed = isToday && !showAllDay ? all.where((e) => !e.allDay).length : 0;
    final items = <Widget>[
      ?doneGroup,
      for (final (i, w) in going.indexed) Entrance(intro: intro, index: i, child: w),
      if (departed > 0)
        Padding(
          padding: EdgeInsets.only(bottom: tasks.isEmpty ? 24 : 0),
          child: AllDeparted(count: departed),
        )
      else
        Entrance(
          intro: intro,
          index: 0,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: tasks.isEmpty ? 60 : 34, horizontal: 24),
            child: Text(
              showAllDay
                  ? 'NO ALL-DAY EVENTS'
                  : isToday
                  ? 'NO MORE DEPARTURES TODAY'
                  : 'NO SCHEDULED DEPARTURES',
              textAlign: TextAlign.center,
              style: Typo.label(color: pal.sub),
            ),
          ),
        ),
      for (var i = 0; i < todo.length; i++) Entrance(intro: intro, index: i + 1, child: todo[i]),
    ];
    return [SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => items[i])];
  }
  return _dayList(
    app,
    list,
    todo,
    doneGroup,
    going: going,
    day0: d0,
    isToday: isToday,
    liveIdx: liveIdx,
    nextIdx: nextIdx,
    intro: intro,
  );
}

/// How faded today's finished board rows are: their title, time and line
/// letter keep 3:1 on the row ([fadedFor]).
double doneRowsOpacity(Pal pal, Iterable<String> lineColors) => fadedFor([
  (pal.text, pal.row),
  (pal.sub, pal.row),
  for (final hex in lineColors) (darkTextOn(hex) ? Colors.black : Colors.white, hexColor(hex)),
], pal.board);

/// Today's finished departures, folded away until the arrow by DEPARTURES opens them.
Widget _doneGroup(
  AppState app,
  List<Event> done, {
  required int day0,
  required bool isToday,
  required Animation<double> intro,
}) => Entrance(
  intro: intro,
  index: 0,
  child: Builder(
    builder: (context) => Fold(
      open: app.showDone,
      dimTo: doneRowsOpacity(Pal.of(context), [for (final ev in done) app.lineOf(ev.cat).color]),
      child: Column(
        children: [
          for (final ev in done)
            BoardRow(
              key: ValueKey('done-${ev.id}'),
              ev: ev,
              day0: day0,
              isToday: isToday,
              done: true,
              primaryLive: false,
              next: false,
              onTap: () => app.openForm(ev),
            ),
        ],
      ),
    ),
  ),
);

/// The day's departures (after the folded finished ones), then its tasks.
List<Widget> _dayList(
  AppState app,
  List<Event> list,
  List<Widget> todo,
  Widget? doneGroup, {
  List<Widget> going = const [],
  required int day0,
  required bool isToday,
  required int liveIdx,
  required int nextIdx,
  required Animation<double> intro,
}) {
  final d0 = day0;
  final lead = (doneGroup == null ? 0 : 1) + going.length;
  return [
    SliverList.builder(
      itemCount: list.length + lead + todo.length,
      itemBuilder: (ctx, j) {
        if (j < lead) {
          if (doneGroup != null && j == 0) return doneGroup;
          final g = j - (doneGroup == null ? 0 : 1);
          return Entrance(intro: intro, index: g, child: going[g]);
        }
        if (j >= lead + list.length) {
          final i = j - lead - list.length;
          return Entrance(intro: intro, index: list.length + i, child: todo[i]);
        }
        final i = j - lead;
        final ev = list[i];
        return Entrance(
          intro: intro,
          index: i,
          child: BoardRow(
            key: ValueKey(ev.id),
            ev: ev,
            day0: d0,
            isToday: isToday,
            primaryLive: i == liveIdx,
            next: i == nextIdx,
            onTap: () => app.openForm(ev),
          ),
        );
      },
    ),
  ];
}

PageHeadConfig _boardHeadConfig(BuildContext context, AppState app, Pal pal) {
  final d = dms(app.sel);
  final isToday = app.sel == todayStr();

  final String top, bottom;
  if (app.boardView == 'month') {
    top = monthLong(d);
    bottom = '${DateTime.fromMillisecondsSinceEpoch(d).year}';
  } else if (app.boardView == 'week') {
    final w0 = app.calendarPrefs.weekViewFirst(d);
    final end = addDays(w0, 6);
    top = weekTitle(app, w0);
    bottom = rangeLabel(w0, end);
  } else {
    // One line, like Today's header: "TODAY DEC 1", "WED DEC 2".
    top = isToday ? 'TODAY' : weekdayShort(d);
    bottom = shortDate(d);
  }

  return PageHeadConfig(
    title: top,
    titleMuted: bottom,
    titleKey: ValueKey('${app.boardView}|${app.sel}'),
    titleLabel: 'Pick a date',
    onTitleTap: () async {
      final picked = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(d));
      if (picked != null) app.setSel(dstr(picked.millisecondsSinceEpoch));
    },
    action: JumpBackPill(label: 'TODAY', show: !isToday, onTap: () => app.setSel(todayStr())),
    trailing: const GearButton(),
  );
}

class LineChips extends StatelessWidget {
  final List<Line> lines;
  final String? active;
  final ValueChanged<String> onTap;
  const LineChips({super.key, required this.lines, required this.active, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          for (final l in lines)
            Tooltip(
              message: '${l.label} · ${l.name}',
              child: Semantics(
                button: true,
                selected: active == l.id,
                label: 'Line ${l.label}, ${l.name}',
                excludeSemantics: true,
                child: Pressable(
                  scale: .88,
                  onTap: () => onTap(l.id),
                  child: SizedBox(
                    width: kMinTap,
                    height: kMinTap,
                    child: Center(
                      child: AnimatedOpacity(
                        duration: Motion.swap,
                        opacity: active == null || active == l.id ? 1 : _kOtherLineOpacity,
                        child: AnimatedScale(
                          duration: Motion.bouncyDur,
                          curve: Motion.bouncy,
                          scale: active == l.id ? 1.12 : 1,
                          child: AnimatedContainer(
                            duration: Motion.tint,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.transparent,
                              border: Border.all(color: active == l.id ? pal.text : Colors.transparent, width: 2),
                            ),
                            child: LineBadge(l, size: 34, fontSize: 15),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AllDayBtn extends StatelessWidget {
  final int count;
  final bool on;
  final VoidCallback? onTap;
  const _AllDayBtn({required this.count, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      selected: on,
      enabled: onTap != null,
      label: '$count all-day events',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
          child: Center(
            widthFactor: 1,
            child: AnimatedOpacity(
              duration: Motion.tint,
              opacity: onTap == null ? .35 : 1,
              child: AnimatedContainer(
                duration: Motion.swap,
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                decoration: BoxDecoration(color: on ? pal.onBg : pal.track, borderRadius: BorderRadius.circular(20)),
                child: AnimatedDefaultTextStyle(
                  duration: Motion.swap,
                  style: Typo.label(color: on ? pal.onFg : pal.chipOffText),
                  child: Text('◆ $count ALL-DAY'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The week view's heading for the week starting [first]: THIS WEEK (or NEXT
/// 7 DAYS, from today) for the current one, else WEEK.
String weekTitle(AppState app, int first) {
  final today = sod(nowMs());
  if (app.calendarPrefs.rollingWeek) return first == today ? 'NEXT 7 DAYS' : 'WEEK';
  return first == app.calendarPrefs.weekViewFirst(today) ? 'THIS WEEK' : 'WEEK';
}

/// The line filters, and beside them (or under them, if they don't fit) the
/// day's ALL-DAY button. [allDayCount] is 0 when there's no button.
class _LineFilter extends StatelessWidget {
  final int allDayCount;
  final bool showAllDay;
  const _LineFilter({required this.allDayCount, required this.showAllDay});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.activeCat));
    final app = context.read<AppState>();
    return LayoutBuilder(
      builder: (context, box) {
        if (allDayCount == 0) {
          return LineChips(lines: app.s.lines, active: app.activeCat, onTap: app.toggleCat);
        }
        final allDayBtn = _AllDayBtn(count: allDayCount, on: showAllDay, onTap: app.toggleAllDay);
        final scaler = MediaQuery.textScalerOf(context);
        final btnTp = TextPainter(
          text: TextSpan(text: '◆ $allDayCount ALL-DAY', style: Typo.label()),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final chipsNeed = math.max(0.0, app.s.lines.length * kMinTap - 4.0);
        final btnNeed = math.max(kMinTap, btnTp.width + 20.0);
        if (chipsNeed + 6.0 + btnNeed <= box.maxWidth) {
          return Row(
            children: [
              Expanded(
                child: LineChips(lines: app.s.lines, active: app.activeCat, onTap: app.toggleCat),
              ),
              const SizedBox(width: 6),
              allDayBtn,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LineChips(lines: app.s.lines, active: app.activeCat, onTap: app.toggleCat),
            const SizedBox(height: 6),
            Align(alignment: Alignment.centerRight, child: allDayBtn),
          ],
        );
      },
    );
  }
}

/// DEPARTURES · N ENDED ⌄ on today: tap to show or fold away what's over.
class _EndedHeading extends StatelessWidget {
  final String label;
  final int doneCount;
  const _EndedHeading({required this.label, required this.doneCount});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, bool>((a) => a.showDone);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final labelStyle = Typo.label(color: pal.sub);
    return Semantics(
      button: true,
      expanded: app.showDone,
      label: app.showDone
          ? 'Hide finished departures'
          : 'Show $doneCount finished ${doneCount == 1 ? 'departure' : 'departures'}',
      excludeSemantics: true,
      child: Pressable(
        onTap: () {
          tick();
          app.toggleDone();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: labelStyle),
                    const SizedBox(width: 10),
                    // Same words as Today's: "2 ENDED", "HIDE ENDED".
                    Text(app.showDone ? 'HIDE ENDED' : '$doneCount ENDED', style: Typo.label(color: pal.sub)),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: app.showDone ? .5 : 0,
                      duration: Motion.snappyDur,
                      curve: Motion.snappy,
                      child: SvgIcon('chev', size: 14, color: pal.sub),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
