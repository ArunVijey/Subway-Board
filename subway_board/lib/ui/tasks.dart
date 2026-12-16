// Tasks tab, the task row (also used on the board), and the task editor.
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/bill_warnings.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import '../services/resume.dart';
import 'board.dart';
import 'first_hint.dart';
import 'form_rows.dart';
import 'haptics.dart';
import 'lines.dart';
import 'low_balance.dart';
import 'motion.dart';
import 'pickers.dart';
import 'settings.dart';
import 'suggest_chip.dart';
import 'theme.dart';
import 'widgets.dart';

part 'task_row.dart';
part 'task_sheet.dart';

/// Done tasks listed under COMPLETED; older ones stay out of the way.
const kCompletedShown = 60;

class TasksView extends StatefulWidget {
  const TasksView({super.key});
  @override
  State<TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<TasksView> with SingleTickerProviderStateMixin {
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
    final now = nowMs(), today = dstr(now), tomorrow = dstr(addDays(sod(now), 1));
    bool keep(Task t) => (app.activeCat == null || t.cat == app.activeCat) && (!app.starOnly || t.star);
    final byPrio = app.taskSort == 'prio';
    final open = app.s.tasks.where((t) => !t.done && keep(t)).toList()
      ..sort(byPrio ? compareTasksByPrio : compareTasks);
    final done = app.s.tasks.where((t) => t.done && keep(t)).toList()..sort((a, b) => b.doneAt.compareTo(a.doneAt));

    final groups = <(String, List<Task>, bool)>[
      ('OVERDUE', open.where((t) => t.due.isNotEmpty && t.due.compareTo(today) < 0).toList(), true),
      ('TODAY', open.where((t) => t.due == today).toList(), false),
      ('TOMORROW', open.where((t) => t.due == tomorrow).toList(), false),
      ('UPCOMING', open.where((t) => t.due.compareTo(tomorrow) > 0).toList(), false),
      ('SOMEDAY', open.where((t) => t.due.isEmpty).toList(), false),
    ];
    final overdue = groups.first.$2.length;
    final sub = open.isEmpty
        ? (done.isEmpty ? 'NOTHING ON THE LIST' : 'ALL CLEAR')
        : '${open.length} OPEN${overdue > 0 ? ' · $overdue OVERDUE' : ''}${groups[1].$2.isNotEmpty ? ' · ${groups[1].$2.length} TODAY' : ''}';

    final items = _items(app, pal, groups, open: open, done: done);

    return CollapsingPage(
      scrollKey: const PageStorageKey('tasks'),
      head: PageHeadConfig(title: 'Tasks', sub: sub, trailing: const GearButton()),
      subHeader: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _filters(app, pal, byPrio: byPrio),
        ),
      ],
      panelSlivers: [SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => items[i])],
    );
  }

  /// The groups (OVERDUE … SOMEDAY), what to show when nothing's open, and
  /// the folded COMPLETED list, each sliding in on the page's entrance.
  List<Widget> _items(
    AppState app,
    Pal pal,
    List<(String, List<Task>, bool)> groups, {
    required List<Task> open,
    required List<Task> done,
  }) {
    final items = <Widget>[];
    var k = 0;
    Widget enter(Widget w) => Entrance(intro: _intro, index: k++, child: w);
    for (final (label, list, red) in groups) {
      if (list.isEmpty) continue;
      items.add(enter(GroupHead(label, count: list.length, color: red ? pal.red : null, first: items.isEmpty)));
      for (final t in list) {
        items.add(
          enter(
            TaskRow(
              key: ValueKey('${t.id}|${t.due}'),
              task: t,
              swipe: true,
              showDue: label != 'TODAY' && label != 'TOMORROW',
            ),
          ),
        );
      }
    }
    if (open.isNotEmpty) items.add(enter(const FirstHint(Hint.swipeTask)));
    if (open.isEmpty) {
      items.add(enter(_Empty(anyDone: done.isNotEmpty, filtered: app.activeCat != null || app.starOnly)));
    }
    if (done.isNotEmpty) {
      items.add(enter(_CompletedHead(count: done.length, open: app.showCompleted)));
      items.add(
        Fold(
          open: app.showCompleted,
          child: Column(
            children: [for (final t in done.take(kCompletedShown)) TaskRow(key: ValueKey('done-${t.id}'), task: t)],
          ),
        ),
      );
    }
    return items;
  }

  /// The line chips, with ★ STARRED and the sort beside them (or under them
  /// when they don't fit).
  Widget _filters(AppState app, Pal pal, {required bool byPrio}) => LayoutBuilder(
    builder: (context, box) {
      final chips = LineChips(lines: app.s.lines, active: app.activeCat, onTap: app.toggleCat);
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilterPill(label: '★ STARRED', on: app.starOnly, onTap: app.toggleStarOnly),
          const SizedBox(width: 8),
          _sortButton(app, pal, byPrio: byPrio),
        ],
      );
      final textScale = MediaQuery.textScalerOf(context).scale(1.0);
      final chipsNeed = app.s.lines.length * kMinTap + 4;
      final ctrlNeed = 104.0 * textScale.clamp(1.0, 1.8) + 56.0;
      if (chipsNeed + 10 + ctrlNeed <= box.maxWidth) {
        return Row(
          children: [
            Expanded(child: chips),
            const SizedBox(width: 10),
            controls,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          chips,
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerRight, child: controls),
        ],
      );
    },
  );

  /// Sort: by due day (off) or priority first (on).
  Widget _sortButton(AppState app, Pal pal, {required bool byPrio}) => Semantics(
    button: true,
    toggled: byPrio,
    label: byPrio ? 'Sorted by priority. Tap to sort by due day' : 'Sort by priority',
    excludeSemantics: true,
    child: Pressable(
      scale: .88,
      onTap: () {
        tick();
        app.taskSort = byPrio ? 'due' : 'prio';
        app.showToast(byPrio ? 'Sorted by due day' : 'Priority first');
      },
      child: AnimatedContainer(
        duration: Motion.swap,
        width: kMinTap,
        height: kMinTap,
        decoration: BoxDecoration(color: byPrio ? pal.onBg : pal.track, shape: BoxShape.circle),
        child: Icon(
          byPrio ? Icons.flag_rounded : Icons.outlined_flag_rounded,
          size: 20,
          color: byPrio ? pal.red : pal.chipOffText,
        ),
      ),
    ),
  );
}

/// The board-colored panel that runs edge to edge, past the page's side padding.
class EdgePanel extends StatelessWidget {
  final Widget child;
  const EdgePanel({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return LayoutBuilder(
      builder: (context, box) => OverflowBox(
        minWidth: box.maxWidth + 36,
        maxWidth: box.maxWidth + 36,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: pal.board,
            border: Border(top: BorderSide(color: pal.rule, width: 2)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Rounded toggle pill next to the line chips (★ STARRED).
class FilterPill extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback? onTap;
  const FilterPill({super.key, required this.label, required this.on, this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: Motion.swap,
              curve: Curves.easeOutCubic,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
              decoration: BoxDecoration(color: on ? pal.onBg : pal.track, borderRadius: BorderRadius.circular(22)),
              child: AnimatedDefaultTextStyle(
                duration: Motion.swap,
                style: Typo.label(color: on ? pal.onFg : pal.chipOffText),
                child: Text(label),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Section label on the panel: "TODAY · 3".
class GroupHead extends StatelessWidget {
  final String label;
  final int? count;
  final Color? color;
  final bool first;
  final Widget? trailing;
  const GroupHead(this.label, {super.key, this.count, this.color, this.first = false, this.trailing});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    // Section heads carry the accent's hue (Pal.label), like the form's.
    final c = color ?? pal.label;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, first ? 16 : 26, 20, 8),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              // A heading for TalkBack (swipe between sections), said in words.
              child: Semantics(
                header: true,
                label: spoken(count != null ? '$label · $count' : label),
                excludeSemantics: true,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Typo.label(color: c),
                      ),
                    ),
                    if (count != null) ...[
                      const SizedBox(width: 8),
                      Text('$count', style: Typo.label(color: color ?? pal.placeholder)),
                    ],
                  ],
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .58),
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: trailing),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CompletedHead extends StatelessWidget {
  final int count;
  final bool open;
  const _CompletedHead({required this.count, required this.open});
  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      expanded: open,
      label: '${open ? 'Hide' : 'Show'} $count completed',
      excludeSemantics: true,
      child: Pressable(
        scale: .98,
        onTap: () {
          tick();
          app.toggleCompleted();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 12, 4),
          child: Row(
            children: [
              Text('COMPLETED', style: Typo.label(color: pal.sub)),
              const SizedBox(width: 8),
              Text('$count', style: Typo.label(color: pal.placeholder)),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: open ? .5 : 0,
                duration: Motion.snappyDur,
                curve: Motion.snappy,
                child: SvgIcon('chev', size: 14, color: pal.sub),
              ),
              const Spacer(),
              AnimatedOpacity(
                duration: Motion.tint,
                opacity: open ? 1 : 0,
                child: IgnorePointer(
                  ignoring: !open,
                  child: Pressable(
                    onTap: () async {
                      final ok = await ask<bool>(
                        context,
                        'Clear completed?',
                        'Removes $count finished task${count == 1 ? '' : 's'}. Logged payments stay in Money.',
                        const [AskBtn('Clear them', true, BtnKind.red)],
                      );
                      if (ok == true) app.clearCompleted();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                      child: Text('CLEAR', style: Typo.label(color: pal.red)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final bool anyDone, filtered;
  const _Empty({required this.anyDone, required this.filtered});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 56, 28, 24),
      child: Column(
        children: [
          Text(
            filtered ? 'NOTHING HERE' : (anyDone ? 'ALL CLEAR' : 'NO TASKS YET'),
            style: Typo.headline(color: pal.text),
          ),
          const SizedBox(height: 8),
          Text(
            filtered
                ? 'No open tasks match this filter.'
                : 'Tap + and type it the way you’d say it:\n“Submit HW fri 5pm” or “Pay rent ₹15000 1st monthly”.',
            textAlign: TextAlign.center,
            style: Typo.body(height: 1.5, color: pal.sub),
          ),
        ],
      ),
    );
  }
}
