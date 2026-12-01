// Pickers shared by quick add and the full editors: money categories (a strip
// and a searchable grid, after Cashew's), accounts, task reminders, custom
// repeats, priority flags and one-tap due days.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'money.dart';
import 'money_sections.dart' show kAcctEmoji;
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

part 'pickers_category.dart';

// ---------------------------------------------------------------------------
// Accounts

/// A sideways row of account chips; the selected one is filled, and scrolled
/// into view when it changes (a default account can sit past the edge).
class AcctChips extends StatefulWidget {
  final Money m;
  final String selected;
  final ValueChanged<String> onPick;
  const AcctChips({super.key, required this.m, required this.selected, required this.onPick});

  @override
  State<AcctChips> createState() => _AcctChipsState();
}

class _AcctChipsState extends State<AcctChips> {
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  String? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls only this row (not the sheet around it) so the selected chip shows.
  void _reveal() => revealInRow(_scroll, context, _keys[widget.selected]?.currentContext);

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = widget.m, selected = widget.selected, onPick = widget.onPick;
    if (_shown != selected) {
      _shown = selected;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal();
      });
    }
    final list = [
      for (final a in m.accounts)
        if (!a.archived || a.id == selected) a,
    ];
    final h = (MediaQuery.textScalerOf(context).scale(14) + 34).clamp(kMinTap, 84.0);
    return SizedBox(
      height: h,
      child: ListView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        children: [
          for (final a in list) ...[
            Semantics(
              key: _keys.putIfAbsent(a.id, GlobalKey.new),
              button: true,
              selected: a.id == selected,
              label: a.name,
              excludeSemantics: true,
              child: Pressable(
                scale: .92,
                onTap: () {
                  tick();
                  onPick(a.id);
                },
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : Motion.snappyDur,
                  curve: Motion.snappy,
                  constraints: const BoxConstraints(minHeight: kMinTap),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: a.id == selected ? pal.onBg : pal.field,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${kAcctEmoji[a.type] ?? '•'}  ${a.name}',
                    style: inter(13.5, FontWeight.w700, color: a.id == selected ? pal.onFg : pal.ink),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

String acctText(Money m, String id, {String none = 'No account'}) {
  final a = m.acctOf(id);
  return a == null ? none : '${kAcctEmoji[a.type] ?? '•'}  ${a.name}';
}

/// Picks an account from a list ('' = none / the default, as [noneLabel] says).
Future<String?> pickAccount(
  BuildContext context,
  Money m,
  String current, {
  String title = 'Account',
  String noneLabel = 'No account',
}) {
  return pickOption<String>(context, title, [
    for (final a in m.accounts)
      if (!a.archived || a.id == current) (a.id, acctText(m, a.id)),
    ('', noneLabel),
  ], current);
}

// ---------------------------------------------------------------------------
// Priority

/// A small flag for a task row (nothing for no priority).
class PrioFlag extends StatelessWidget {
  final int prio;
  final double size;
  const PrioFlag(this.prio, {super.key, this.size = 15});
  @override
  Widget build(BuildContext context) {
    if (prio < 1 || prio > 3) return const SizedBox.shrink();
    final pal = Pal.of(context);
    final c = switch (prio) {
      1 => pal.red,
      2 => pal.amber,
      _ => pal.prioBlue,
    };
    return Semantics(
      label: 'Priority $prio',
      child: Icon(Icons.flag_rounded, size: size, color: c),
    );
  }
}

/// P1 P2 P3 — as four small buttons.
class PrioPicker extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const PrioPicker({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    Widget b(int p, String label) {
      final on = value == p;
      final col = switch (p) {
        0 => pal.onBg,
        1 => pal.red,
        2 => pal.amber,
        _ => pal.prioBlue,
      };
      return Padding(
        padding: const EdgeInsets.only(left: 5),
        child: Semantics(
          button: true,
          selected: on,
          label: p == 0 ? 'No priority' : 'Priority $p',
          excludeSemantics: true,
          child: Pressable(
            scale: .88,
            onTap: () {
              tick();
              onChanged(p);
            },
            child: AnimatedContainer(
              duration: Motion.snappyDur,
              constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: on ? col : pal.field, borderRadius: BorderRadius.circular(10)),
              // Centred but sized to the label: a plain `alignment` would make
              // each button as wide as the Wrap's row.
              child: Align(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(label, style: cond(15, FontWeight.w800, color: on ? onColor(col) : pal.label)),
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 2,
      runSpacing: 6,
      alignment: WrapAlignment.end,
      children: [b(1, 'P1'), b(2, 'P2'), b(3, 'P3'), b(0, '—')],
    );
  }
}

// ---------------------------------------------------------------------------
// Due-day shortcuts

/// Today · Tomorrow · the weekend · Next week (Monday) · Pick…
class DatePresets extends StatefulWidget {
  final String? value;
  final ValueChanged<String> onPick;
  final VoidCallback onMore;

  /// One line that scrolls sideways instead of wrapping, so it's always the
  /// same height (the quick-add sheet keeps one height across its modes).
  final bool oneLine;
  const DatePresets({super.key, required this.value, required this.onPick, required this.onMore, this.oneLine = false});

  @override
  State<DatePresets> createState() => _DatePresetsState();

  static List<(String, String)> presets(int now, {int weekStart = DateTime.monday}) {
    final t0 = DateTime.fromMillisecondsSinceEpoch(sod(now));
    String d(int add) => dstr(DateTime(t0.year, t0.month, t0.day + add).millisecondsSinceEpoch);
    final toSat = (6 - t0.weekday) % 7;
    final nextWk = (normalizeWeekStart(weekStart) - t0.weekday + 7) % 7;
    final toNext = nextWk == 0 ? 7 : nextWk;
    final out = <(String, String)>[('Today', d(0)), ('Tomorrow', d(1))];
    if (toSat > 1 && toSat != toNext) out.add(('Sat', d(toSat)));
    if (toNext > 1) out.add(('Next week', d(toNext)));
    return out;
  }
}

int _weekStartOf(BuildContext context) {
  try {
    return context.watch<AppState>().weekStart;
  } on ProviderNotFoundException catch (_) {
    return DateTime.monday;
  }
}

class _DatePresetsState extends State<DatePresets> {
  final _scroll = ScrollController();
  final _onKey = GlobalKey();
  String? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls the one-line row (not the sheet) so the picked day's chip shows:
  /// a picked or typed date sits at the end, past the edge on narrow screens.
  void _reveal() => revealInRow(_scroll, context, _onKey.currentContext);

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final now = nowMs();
    final value = widget.value, onPick = widget.onPick, onMore = widget.onMore;
    final list = DatePresets.presets(now, weekStart: _weekStartOf(context));
    final custom = value != null && value.isNotEmpty && !list.any((p) => p.$2 == value);
    if (widget.oneLine && _shown != value) {
      _shown = value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reveal();
      });
    }
    Widget chip(String label, bool on, VoidCallback tap, {Widget? lead}) => Pressable(
      key: on ? _onKey : null,
      scale: .92,
      onTap: () {
        tick();
        tap();
      },
      child: AnimatedContainer(
        duration: Motion.snappyDur,
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: on ? pal.onBg : pal.field, borderRadius: BorderRadius.circular(10)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 5)],
            Text(label, style: inter(13, FontWeight.w700, color: on ? pal.onFg : pal.ink)),
          ],
        ),
      ),
    );
    final chips = [
      for (final (label, day) in list) chip(label, value == day, () => onPick(day)),
      // Another year: "Mar 21 '27", short enough for the row.
      chip(
        custom ? dueLabel(value, now).replaceFirstMapped(RegExp(r', \d\d(\d\d)$'), (m) => " '${m[1]}") : 'Pick…',
        custom,
        onMore,
        lead: Icon(Icons.calendar_month_rounded, size: 15, color: custom ? pal.onFg : pal.label),
      ),
    ];
    if (widget.oneLine) {
      final h = (MediaQuery.textScalerOf(context).scale(13) + 34).clamp(kMinTap, 84.0);
      return SizedBox(
        height: h,
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => Center(child: chips[i]),
        ),
      );
    }
    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }
}

// ---------------------------------------------------------------------------
// Reminders

/// Toggles which reminders a task has. Returns the new list (sorted, largest
/// offset first), or null when dismissed.
/// [dayTime]: when untimed reminders fire, as shown to the user (default 9:00).
Future<List<int>?> pickReminders(
  BuildContext context,
  List<int> current, {
  required bool timed,
  String dayTime = '9:00',
}) {
  return showSheet<List<int>>(context, (_) => _RemindSheet(current: current, timed: timed, dayTime: dayTime));
}

class _RemindSheet extends StatefulWidget {
  final List<int> current;
  final bool timed;
  final String dayTime;
  const _RemindSheet({required this.current, required this.timed, required this.dayTime});
  @override
  State<_RemindSheet> createState() => _RemindSheetState();
}

class _RemindSheetState extends State<_RemindSheet> {
  late final Set<int> on = widget.current.toSet();

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final opts = {...(widget.timed ? kRemindTimed : kRemindDay), ...widget.current}.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Remind me'),
        if (!widget.timed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              'No time set, so reminders come at ${widget.dayTime}.',
              style: inter(13, FontWeight.w500, color: pal.label),
            ),
          ),
        for (final r in opts)
          InkWell(
            onTap: tapped(() => setState(() => on.contains(r) ? on.remove(r) : on.add(r))),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: pal.panelRule)),
              ),
              child: Row(
                children: [
                  Icon(
                    on.contains(r) ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                    size: 20,
                    color: on.contains(r) ? pal.accentInk : pal.label,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      remindLabel(r, timed: widget.timed),
                      style: inter(16, FontWeight.w500, color: pal.ink),
                    ),
                  ),
                  if (on.contains(r)) Icon(Icons.check, color: pal.accentInk, size: 20),
                ],
              ),
            ),
          ),
        const SizedBox(height: 6),
        SheetBtn(
          on.isEmpty ? 'No reminders' : 'Done',
          kind: BtnKind.yellow,
          onTap: () => Navigator.pop(context, on.toList()..sort((a, b) => b.compareTo(a))),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Repeat

typedef RepeatPick = ({String repeat, bool fromDone, String until, int? left});

/// The repeat sheet: presets, or every N days/weeks/months/years (weeks on
/// chosen weekdays), counted from the due day or from when it's done, with an
/// optional end. [due] is the task's due day (for the summary).
Future<RepeatPick?> pickRepeat(
  BuildContext context, {
  required String repeat,
  bool fromDone = false,
  String until = '',
  int? left,
  String due = '',
}) {
  return showSheet<RepeatPick>(
    context,
    (_) => _RepeatSheet(repeat: repeat, fromDone: fromDone, until: until, left: left, due: due),
  );
}

class _RepeatSheet extends StatefulWidget {
  final String repeat, until, due;
  final bool fromDone;
  final int? left;
  const _RepeatSheet({
    required this.repeat,
    required this.fromDone,
    required this.until,
    required this.left,
    required this.due,
  });
  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  late String preset = widget.repeat.isEmpty
      ? ''
      : (kTaskRepeats.contains(widget.repeat) &&
                const ['daily', 'weekdays', 'weekly', 'monthly', 'yearly'].contains(widget.repeat)
            ? widget.repeat
            : 'custom');
  late int n = repeatParts(widget.repeat)?.n ?? 1;
  late String unit = repeatParts(widget.repeat)?.unit ?? 'w';
  late Set<int> days = {...?repeatParts(widget.repeat)?.days};
  late bool fromDone = widget.fromDone;
  late String ends = widget.until.isNotEmpty ? 'until' : (widget.left != null ? 'count' : 'never');
  late String until = widget.until;
  late int count = (widget.left ?? 9) + 1;

  String get rule => switch (preset) {
    '' => '',
    'custom' => makeRepeat(n, unit, unit == 'w' ? days.toList() : const []),
    _ => preset,
  };

  String _summary() {
    final r = rule;
    if (r.isEmpty) return 'Doesn’t repeat.';
    final t = Task(
      id: '',
      title: '',
      cat: '',
      due: widget.due.isEmpty ? todayStr() : widget.due,
      repeat: r,
      repFromDone: fromDone,
      repUntil: ends == 'until' ? until : '',
      repLeft: ends == 'count' ? count - 1 : null,
    );
    final next = fromDone ? null : nextDue(t.due, r);
    final s = repeatSentence(t).replaceAll(' · last one', '').replaceAll(RegExp(r' · \d+ more$'), '');
    final tail = ends == 'count' ? ' · $count times in all' : '';
    String when(String d) {
      final l = dueLabel(d, nowMs());
      return const ['Today', 'Tomorrow', 'Yesterday'].contains(l) ? l.toLowerCase() : l;
    }

    return '$s$tail${next != null && (until.isEmpty || ends != 'until' || next.compareTo(until) <= 0) ? ' · then ${when(next)}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Repeat'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (k, l) in const [
              ('', 'Never'),
              ('daily', 'Daily'),
              ('weekdays', 'Weekdays'),
              ('weekly', 'Weekly'),
              ('monthly', 'Monthly'),
              ('yearly', 'Yearly'),
              ('custom', 'Custom'),
            ])
              _Pill(l, on: preset == k, onTap: () => setState(() => preset = k)),
          ],
        ),
        AnimatedSize(
          duration: Motion.snappyDur,
          curve: Motion.snappy,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [if (preset == 'custom') ..._customRows(), if (preset.isNotEmpty) ..._endRows()],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_summary(), style: inter(13, FontWeight.w500, height: 1.4, color: pal.label)),
        ),
        SheetBtn(
          'Done',
          kind: BtnKind.yellow,
          onTap: () {
            final r = rule;
            Navigator.pop<RepeatPick>(context, (
              repeat: r,
              fromDone: r.isNotEmpty && fromDone,
              until: r.isNotEmpty && ends == 'until' ? until : '',
              left: r.isNotEmpty && ends == 'count' ? count - 1 : null,
            ));
          },
        ),
      ],
    );
  }

  /// Custom: every N days, weeks, months or years, and for weeks which days.
  List<Widget> _customRows() => [
    const _PickHead('EVERY'),
    Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Stepper(value: n, max: 999, onChanged: (v) => setState(() => n = v)),
        Segmented<String>(
          options: const [('d', 'DAYS'), ('w', 'WEEKS'), ('m', 'MONTHS'), ('y', 'YEARS')],
          value: unit,
          onChanged: (v) => setState(() => unit = v),
        ),
      ],
    ),
    if (unit == 'w') ...[
      const _PickHead('ON (OPTIONAL)'),
      _WeekdayPicker(
        order: weekOrder(_weekStartOf(context)),
        selected: days,
        onToggle: (d) => setState(() => days.contains(d) ? days.remove(d) : days.add(d)),
      ),
    ],
  ];

  /// Where the next one counts from, and when the repeat stops.
  List<Widget> _endRows() {
    final pal = Pal.of(context);
    return [
      const _PickHead('NEXT ONE COUNTS FROM'),
      Align(
        alignment: Alignment.centerLeft,
        child: Segmented<bool>(
          options: const [(false, 'DUE DATE'), (true, 'WHEN I FINISH')],
          value: fromDone,
          onChanged: (v) => setState(() => fromDone = v),
        ),
      ),
      const _PickHead('ENDS'),
      for (final (k, l) in const [('never', 'Never'), ('until', 'On a date'), ('count', 'After')])
        InkWell(
          onTap: tapped(() async {
            if (k == 'until' && until.isEmpty) {
              final d = await pickDate(context, DateTime.now().add(const Duration(days: 90)));
              if (d == null) return;
              until = dstr(d.millisecondsSinceEpoch);
            }
            setState(() => ends = k);
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: pal.panelRule)),
            ),
            child: Row(
              children: [
                Icon(
                  ends == k ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  size: 20,
                  color: ends == k ? pal.accentInk : pal.label,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(l, style: inter(15, FontWeight.w500, color: pal.ink)),
                ),
                if (k == 'until' && ends == 'until')
                  Pressable(
                    onTap: () async {
                      final d = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(dms(until)));
                      if (d != null) setState(() => until = dstr(d.millisecondsSinceEpoch));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(8)),
                      child: Text(dueLabel(until, nowMs()), style: inter(14, FontWeight.w600, color: pal.ink)),
                    ),
                  ),
                if (k == 'count' && ends == 'count')
                  _Stepper(value: count, suffix: '×', min: 2, max: 999, onChanged: (v) => setState(() => count = v)),
              ],
            ),
          ),
        ),
    ];
  }
}

/// A choice in the repeat sheet's preset row; filled when picked.
class _Pill extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Pill(this.label, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Pressable(
      scale: .92,
      onTap: () {
        tick();
        onTap();
      },
      child: AnimatedContainer(
        duration: Motion.snappyDur,
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? pal.onBg : pal.field, borderRadius: BorderRadius.circular(10)),
        child: Text(label, style: inter(13.5, FontWeight.w700, color: on ? pal.onFg : pal.ink)),
      ),
    );
  }
}

/// A caption over a group in a picker sheet ("EVERY", "ENDS").
class _PickHead extends StatelessWidget {
  final String text;
  const _PickHead(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(text, style: inter(11, FontWeight.w800, ls: .1, color: Pal.of(context).label)),
  );
}

/// − value + between [min] and [max].
class _Stepper extends StatelessWidget {
  final int value, min, max;
  final String suffix;
  final ValueChanged<int> onChanged;
  const _Stepper({required this.value, required this.onChanged, this.suffix = '', this.min = 1, this.max = 365});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    Widget step(IconData icon, int to) => Pressable(
      scale: .85,
      onTap: () {
        tick();
        onChanged(to.clamp(min, max));
      },
      child: Container(
        width: kMinTap,
        height: kMinTap,
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: pal.ink),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(Icons.remove, value - 1),
          Container(
            constraints: const BoxConstraints(minWidth: 44),
            alignment: Alignment.center,
            child: Text('$value$suffix', style: cond(20, FontWeight.w800, color: pal.ink)),
          ),
          step(Icons.add, value + 1),
        ],
      ),
    );
  }
}

/// The days of the week as round toggles, in the user's week order.
class _WeekdayPicker extends StatelessWidget {
  final List<int> order;
  final Set<int> selected;
  final ValueChanged<int> onToggle;
  const _WeekdayPicker({required this.order, required this.selected, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Row(
      children: [
        for (final d in order)
          Expanded(
            child: Semantics(
              button: true,
              selected: selected.contains(d),
              label: weekdayName(d),
              excludeSemantics: true,
              child: Pressable(
                scale: .88,
                onTap: () {
                  tick();
                  onToggle(d);
                },
                child: SizedBox(
                  height: kMinTap,
                  child: Center(
                    child: AnimatedContainer(
                      duration: Motion.snappyDur,
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected.contains(d) ? kYellow : pal.field,
                      ),
                      child: Text(
                        'MTWTFSS'[d - 1],
                        style: cond(15, FontWeight.w800, color: selected.contains(d) ? pal.onAccent : pal.label),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
