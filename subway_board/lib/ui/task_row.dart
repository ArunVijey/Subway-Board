// One task: the row (also on the board and Today), its tick and swipe.
part of 'tasks.dart';

/// How long a ticked task stays to show its check before it moves to Done.
const _kTickHold = Duration(milliseconds: 420);

/// Line colors as ink: in light mode, darken until >= 4.5:1 against the cream board.
Color inkFor(Color c, Pal pal) {
  if (!pal.light) return c;
  var h = HSLColor.fromColor(c);
  var out = c;
  while (contrastRatio(out, pal.board) < 4.5 && h.lightness > .08) {
    h = h.withLightness((h.lightness - .03).clamp(0.0, 1.0));
    out = h.toColor();
  }
  return out;
}

/// "Today · Fri, Nov 20" / "Mon, Nov 23" for the editor.
String dueLong(String due, int now) {
  final d = dms(due);
  final s = dayHeading(
    d,
    year: DateTime.fromMillisecondsSinceEpoch(d).year != DateTime.fromMillisecondsSinceEpoch(now).year,
  );
  final short = dueLabel(due, now);
  return short == 'Today' || short == 'Tomorrow' || short == 'Yesterday' ? '$short · $s' : s;
}

/// Round checkbox in the line's color. Fills and ticks when done.
class TaskCheck extends StatelessWidget {
  final bool done;
  final Color color;
  final double size;
  final VoidCallback? onTap;
  final String label;
  const TaskCheck({
    super.key,
    required this.done,
    required this.color,
    this.size = 26,
    this.onTap,
    this.label = 'Done',
  });
  @override
  Widget build(BuildContext context) {
    final onC = onColor(color);
    return Semantics(
      checked: done,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .8,
        onTap: onTap,
        // Minimum 48x48dp tap target around the circle.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: AnimatedContainer(
              duration: Motion.tint,
              curve: Curves.easeOutCubic,
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? color : Colors.transparent,
                border: Border.all(color: color, width: size > 22 ? 2.4 : 2),
              ),
              child: AnimatedScale(
                duration: Motion.bouncyDur,
                curve: Motion.bouncy,
                scale: done ? 1 : 0,
                child: Center(
                  child: SvgIcon('check', size: size * .62, color: onC),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A task on a board-colored panel: check · title / due, line, repeat · amount, star.
class TaskRow extends StatefulWidget {
  final Task task;

  /// Swipe right = done, swipe left = tomorrow.
  final bool swipe;

  /// Show the due day in the meta line (off when the group already says it).
  final bool showDue;
  const TaskRow({super.key, required this.task, this.swipe = false, this.showDue = true});
  @override
  State<TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<TaskRow> {
  /// Ticked, waiting a beat so the check is seen before the row moves away.
  bool _ticking = false;

  void _toggle() {
    final app = context.read<AppState>();
    final t = widget.task;
    if (t.done) return app.setTaskDone(t.id, false);
    if (MediaQuery.disableAnimationsOf(context)) return app.setTaskDone(t.id, true);
    setState(() => _ticking = true);
    Future.delayed(_kTickHold, () {
      if (mounted) app.setTaskDone(t.id, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.clockRev, a.use24h));
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final t = widget.task;
    final line = app.lineOf(t.cat);
    final color = inkFor(hexColor(line.color), Pal.of(context));
    final now = nowMs();
    final done = t.done || _ticking;
    final overdue = t.overdue(now);

    final meta = _meta(app, pal, overdue: overdue);

    Widget row = Container(
      decoration: BoxDecoration(
        color: pal.row,
        border: Border(bottom: BorderSide(color: pal.rule)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      child: Row(
        children: [
          TaskCheck(
            done: done,
            color: color,
            onTap: _toggle,
            label: done ? 'Mark ${t.title} not done' : 'Complete ${t.title}',
          ),
          const SizedBox(width: 4),
          if (t.prio > 0 && !t.done)
            Padding(padding: const EdgeInsets.only(right: 4), child: PrioFlag(t.prio, size: 17)),
          Expanded(
            child: _texts(
              pal,
              meta,
              done: done,
              reschedule: widget.swipe && overdue && !done,
              low: done ? null : app.lowBalanceFor(t),
            ),
          ),
          if (t.isBill) ...[
            const SizedBox(width: 10),
            Text(app.cash(t.amount), style: Typo.heading(color: done ? pal.sub : pal.text).num.heavy),
          ],
          if (!t.done) _StarButton(t) else const SizedBox(width: 12),
        ],
      ),
    );

    // No label of its own: the row reads its texts (title, when, line,
    // amount) once. A label here made TalkBack say the title twice.
    // The swipes' twins for TalkBack: the same two moves, as actions.
    final swipe = widget.swipe && !t.done;
    row = Semantics(
      button: true,
      customSemanticsActions: swipe
          ? {
              const CustomSemanticsAction(label: 'Mark done'): () => app.setTaskDone(t.id, true),
              const CustomSemanticsAction(label: 'Move to tomorrow'): () => app.postponeTask(t.id),
            }
          : null,
      child: Pressable(scale: .985, onTap: () => openTaskSheet(context, t), child: row),
    );

    if (!widget.swipe || t.done) return row;
    return _swipeable(app, pal, row);
  }

  /// The title (struck through once done) and the line under it; an
  /// overdue task in a full list adds its one-tap reschedule chips, and a
  /// bill its account can't cover says so ([low]).
  Widget _texts(Pal pal, List<InlineSpan> meta, {required bool done, bool reschedule = false, LowBalance? low}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedDefaultTextStyle(
              duration: Motion.swap,
              style: Typo.rowTitle(height: 1.12, color: done ? pal.sub : pal.text).copyWith(
                decoration: done ? TextDecoration.lineThrough : TextDecoration.none,
                decorationColor: pal.sub,
                decorationThickness: 2,
              ),
              child: Text(widget.task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            if (meta.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text.rich(
                  TextSpan(children: meta),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.meta(color: pal.sub).strong,
                ),
              ),
            if (low != null) Padding(padding: const EdgeInsets.only(top: 4), child: LowBalanceNote(low)),
            if (reschedule) Padding(padding: const EdgeInsets.only(top: 6), child: _rescheduleChips()),
          ],
        ),
      );

  /// Overdue: "Tomorrow" and a later day ("This weekend" most days; see
  /// [laterChoice]), one tap each (UNDO in the toast).
  Widget _rescheduleChips() {
    final app = context.read<AppState>();
    final t = widget.task;
    final now = nowMs();
    final tomorrow = tomorrowDue(now), later = laterChoice(now);
    final day = '${weekdayShort(dms(later.due))}, ${monthDay(dms(later.due))}';
    return Wrap(
      spacing: 8,
      children: [
        SuggestChip(
          key: ValueKey('to-tomorrow-${t.id}'),
          count: 'to-tomorrow',
          countFor: t.id,
          dense: true,
          icon: Icons.arrow_forward_rounded,
          text: 'Tomorrow',
          semantics: 'Move ${t.title} to tomorrow',
          onTap: () {
            tick();
            app.moveTask(t.id, tomorrow);
          },
        ),
        SuggestChip(
          key: ValueKey('to-later-${t.id}'),
          count: 'to-later',
          countFor: t.id,
          dense: true,
          icon: later.label == 'Next week' ? Icons.next_week_rounded : Icons.weekend_rounded,
          text: later.label,
          semantics: 'Move ${t.title} to $day',
          onTap: () {
            tick();
            app.moveTask(t.id, later.due, msg: 'Moved to $day');
          },
        ),
      ],
    );
  }

  /// Swipe right: done. Swipe left: due tomorrow.
  Widget _swipeable(AppState app, Pal pal, Widget row) {
    final t = widget.task;
    return Dismissible(
      key: ValueKey('swipe-${t.id}|${t.due}'),
      background: const _SwipeBg(left: true, label: 'DONE', color: kGreen),
      secondaryBackground: _SwipeBg(left: false, label: 'TOMORROW', color: pal.blue),
      dismissThresholds: const {DismissDirection.startToEnd: .3, DismissDirection.endToStart: .3},
      confirmDismiss: (dir) async {
        await HapticFeedback.mediumImpact();
        app.seeHint(Hint.swipeTask.id);
        if (dir == DismissDirection.startToEnd) {
          app.setTaskDone(t.id, true);
        } else {
          app.postponeTask(t.id);
        }
        return true;
      },
      child: row,
    );
  }

  /// The line under the title: when (red if overdue) or when it was done,
  /// its line, and markers for the board, repeat, reminder, steps and note.
  List<InlineSpan> _meta(AppState app, Pal pal, {required bool overdue}) {
    final t = widget.task;
    final now = nowMs();
    final line = app.lineOf(t.cat);
    final meta = <InlineSpan>[];
    void add(String s, {Color? c}) {
      if (meta.isNotEmpty) {
        meta.add(
          TextSpan(
            text: '  ·  ',
            style: TextStyle(color: pal.sub.withValues(alpha: .6)),
          ),
        );
      }
      meta.add(
        TextSpan(
          text: s,
          style: c == null ? null : TextStyle(color: c),
        ),
      );
    }

    if (t.done && t.doneAt > 0) {
      add('Done ${dueLabel(dstr(t.doneAt), now).toLowerCase()}');
    } else {
      final when = dueWhen(widget.showDue || overdue ? dueLabel(t.due, now) : '', t.time, use24h: app.use24h);
      if (when.isNotEmpty) add(when, c: overdue ? pal.red : null);
    }
    add(line.name);
    if (!t.done && app.s.events.any((e) => e.task == t.id)) add('On board');
    if (t.repeat.isNotEmpty) add('↻ ${repeatLabel(t.repeat).toLowerCase()}');
    if (!t.done && t.due.isNotEmpty && t.remind != null && t.remind!.isNotEmpty) add('🔔');
    if (t.subs.isNotEmpty) add('${t.subs.where((x) => x.done).length}/${t.subs.length} steps');
    if (t.notes.isNotEmpty && t.subs.isEmpty) add('Note');
    return meta;
  }
}

class _SwipeBg extends StatelessWidget {
  final bool left;
  final String label;
  final Color color;
  const _SwipeBg({required this.left, required this.label, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    color: color,
    alignment: left ? Alignment.centerLeft : Alignment.centerRight,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (left) const SvgIcon('check'),
        if (left) const SizedBox(width: 8),
        Text(label, style: Typo.label(color: Colors.white)),
        if (!left) const SizedBox(width: 8),
        if (!left) const SvgIcon('arrow', size: 20),
      ],
    ),
  );
}

/// The star on a task row; tap to star or unstar.
class _StarButton extends StatelessWidget {
  final Task t;
  const _StarButton(this.t);

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      toggled: t.star,
      label: t.star ? 'Unstar' : 'Star',
      excludeSemantics: true,
      child: Pressable(
        scale: .75,
        onTap: () {
          tick();
          app.toggleStar(t.id);
        },
        child: SizedBox(
          width: kMinTap,
          height: kMinTap,
          child: Center(
            child: AnimatedSwitcher(
              duration: Motion.bouncyDur,
              switchInCurve: Motion.bouncy,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: SvgIcon(
                t.star ? 'star-on' : 'star',
                key: ValueKey(t.star),
                color: t.star ? pal.accentInk : pal.sub,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
