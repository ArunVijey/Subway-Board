// The task editor sheet.
part of 'tasks.dart';

/// Opens the task editor: [task] to edit, or a new one ([draft] fills it in,
/// e.g. from quick add's "More"; [onBoard] starts its board switch on).
void openTaskSheet(BuildContext context, Task? task, {String? due, Task? draft, bool onBoard = false}) {
  final app = context.read<AppState>();
  final t =
      task?.copy() ?? draft ?? Task(id: uid(), title: '', cat: app.activeCat ?? app.s.lines.first.id, due: due ?? '');
  showSheet<void>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _TaskSheet(t, isNew: task == null, startOnBoard: onBoard),
    ),
  );
}

class _TaskSheet extends StatefulWidget {
  final Task t;
  final bool isNew, startOnBoard;
  const _TaskSheet(this.t, {required this.isNew, this.startOnBoard = false});
  @override
  State<_TaskSheet> createState() => _TaskSheetState();
}

class _TaskSheetState extends State<_TaskSheet> {
  late final AppState app = context.read<AppState>();
  late final Task t = widget.t;
  late final _title = TextEditingController(text: t.title);
  late final _notes = TextEditingController(text: t.notes);
  late final _amount = TextEditingController(text: t.amount > 0 ? _plain(t.amount) : '');
  final _subCtl = <String, TextEditingController>{};
  final _newSub = TextEditingController();
  final _newSubFocus = FocusNode();
  late final TitleMemory _mem = TitleMemory(app.s.money);

  /// Has a linked event on the board (quick add's "Also: calendar").
  late final bool _wasOnBoard = app.s.events.any((e) => e.task == t.id);
  late bool _onBoard = _wasOnBoard || widget.startOnBoard;

  static String _plain(int minor) => minor % 100 == 0 ? '${minor ~/ 100}' : (minor / 100).toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    if (widget.isNew) app.applyDefaultTaskReminder(t);
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _amount.dispose();
    _newSub.dispose();
    _newSubFocus.dispose();
    for (final c in _subCtl.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(SubTask s) => _subCtl.putIfAbsent(s.id, () => TextEditingController(text: s.title));

  void _addSub() {
    final v = _newSub.text.trim();
    if (v.isEmpty) return;
    setState(() {
      t.subs.add(SubTask(id: uid(), title: v));
      _newSub.clear();
    });
    _newSubFocus.requestFocus();
  }

  /// The category a bill is logged under: the one set, else your usual one for this name.
  String _billCat() {
    final m = app.s.money;
    if (t.mcat.isNotEmpty && m.cats.any((c) => c.id == t.mcat && !c.income)) return t.mcat;
    final g = _mem.guess(_title.text);
    if (g.why == CatWhy.fallback && m.cats.any((c) => c.id == 'bills' && !c.archived)) return 'bills';
    return g.cat;
  }

  Task _read() {
    final out = t.copy()
      ..title = _title.text.trim()
      ..notes = clip(_notes.text.trim(), 2000)
      ..amount = parseAmount(_amount.text) ?? 0;
    out.subs = [
      for (final s in t.subs)
        if ((_subCtl[s.id]?.text ?? s.title).trim().isNotEmpty)
          SubTask(id: s.id, title: (_subCtl[s.id]?.text ?? s.title).trim(), done: s.done),
    ];
    if (_newSub.text.trim().isNotEmpty) out.subs.add(SubTask(id: uid(), title: _newSub.text.trim()));
    if (out.due.isEmpty) {
      out
        ..time = null
        ..remind = null
        ..remindTime = null;
    }
    // A bill is logged under a set category, so what you see is what you get.
    if (out.amount > 0 && out.mcat.isEmpty) out.mcat = _billCat();
    if (out.amount == 0) {
      out
        ..mcat = ''
        ..acct = '';
    }
    return out;
  }

  void _save() {
    final out = _read();
    if (out.title.isEmpty) {
      app.showToast('Give the task a name');
      return;
    }
    if (out.repeat.isNotEmpty && out.due.isEmpty) out.due = todayStr();
    Navigator.pop(context);
    app.saveTask(out, onBoard: _onBoard == _wasOnBoard ? null : _onBoard);
  }

  Future<void> _delete() async {
    var withEvent = false;
    if (_wasOnBoard) {
      final c = await ask<String>(context, 'Delete task', '"${t.title}" is also on the board.', const [
        AskBtn('Delete task and event', 'both', BtnKind.red),
        AskBtn('Delete task, keep event', 'task'),
      ]);
      if (c == null || !mounted) return;
      withEvent = c == 'both';
    }
    Navigator.pop(context);
    app.deleteTask(t.id, withEvent: withEvent);
  }

  void _setDue(String d) {
    final hadDue = t.due.isNotEmpty;
    setState(() {
      t.due = d;
      if (!hadDue && d.isNotEmpty) app.applyDefaultTaskReminder(t);
    });
  }

  Future<void> _pickDue() async {
    final now = nowMs();
    final d = await pickDate(
      context,
      t.due.isEmpty ? DateTime.fromMillisecondsSinceEpoch(sod(now)) : DateTime.fromMillisecondsSinceEpoch(dms(t.due)),
    );
    if (d != null) _setDue(dstr(d.millisecondsSinceEpoch));
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final line = app.lineOf(t.cat);
    final now = nowMs();
    final amount = parseAmount(_amount.text) ?? 0;
    final rowLabel = inter(16, FontWeight.w500, color: pal.rowLabel);
    final timed = t.time != null;

    Widget fr(String label, Widget control) => Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: rowLabel)),
          const SizedBox(width: 10),
          Flexible(
            flex: 3,
            child: Align(alignment: Alignment.centerRight, child: control),
          ),
        ],
      ),
    );
    Widget chip(String text, VoidCallback onTap, {VoidCallback? onClear, Widget? lead, Color? fill}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Pressable(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
              decoration: BoxDecoration(color: fill ?? pal.field, borderRadius: BorderRadius.circular(10)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (lead != null) ...[lead, const SizedBox(width: 7)],
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(15, FontWeight.w500, color: fill == null ? pal.ink : onColor(fill)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (onClear != null)
          Semantics(
            button: true,
            label: 'Clear',
            excludeSemantics: true,
            child: Pressable(
              scale: .8,
              onTap: onClear,
              child: SizedBox(
                width: kMinTap,
                height: kMinTap,
                child: Center(child: Icon(Icons.close, size: 18, color: pal.label)),
              ),
            ),
          ),
      ],
    );
    Widget head(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 2),
      child: Text(text, style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
    );

    final billCat = amount > 0 ? m.catOf(_billCat()) : null;
    final reminders = t.reminders;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(widget.isNew ? 'New task' : (t.done ? 'Done' : 'Task')),
        TextField(
          controller: _title,
          autofocus: widget.isNew && t.title.isEmpty,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          onChanged: (_) => setState(() {}),
          maxLines: null,
          style: inter(22, FontWeight.w700, color: pal.ink),
          cursorColor: kYellow,
          decoration: InputDecoration(
            hintText: 'What needs doing?',
            hintStyle: inter(22, FontWeight.w700, color: pal.placeholder),
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.only(bottom: 8),
          ),
        ),
        SheetField(controller: _notes, hint: 'Add details', maxLines: 4),

        // ---------- when ----------
        head('WHEN'),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: DatePresets(value: t.due.isEmpty ? null : t.due, onPick: _setDue, onMore: _pickDue),
        ),
        fr(
          'Due',
          chip(
            t.due.isEmpty ? 'No date' : dueLong(t.due, now),
            _pickDue,
            lead: SvgIcon('cal', size: 16, color: pal.label),
            onClear: t.due.isEmpty
                ? null
                : () => setState(
                    () => t
                      ..due = ''
                      ..time = null
                      ..repeat = ''
                      ..remind = null
                      ..remindTime = null,
                  ),
          ),
        ),
        if (t.due.isNotEmpty) ...[
          fr(
            'Time',
            chip(
              t.time == null ? 'Any time' : minLabel(t.time!, use24h: app.use24h),
              () async {
                final x = await pickTime(context, TimeOfDay(hour: (t.time ?? 540) ~/ 60, minute: (t.time ?? 540) % 60));
                if (x != null) setState(() => t.time = x.hour * 60 + x.minute);
              },
              lead: SvgIcon('clock', size: 16, color: pal.label),
              onClear: t.time == null ? null : () => setState(() => t.time = null),
            ),
          ),
          fr(
            'Repeat',
            chip(t.repeat.isEmpty ? 'Never' : repeatSentence(t), () async {
              final x = await pickRepeat(
                context,
                repeat: t.repeat,
                fromDone: t.repFromDone,
                until: t.repUntil,
                left: t.repLeft,
                due: t.due,
              );
              if (x == null) return;
              setState(
                () => t
                  ..repeat = x.repeat
                  ..repFromDone = x.fromDone
                  ..repUntil = x.until
                  ..repLeft = x.left,
              );
            }, lead: SvgIcon('repeat', size: 16, color: pal.label)),
          ),
          fr(
            t.time == null && _onBoard ? 'On the board · all day' : 'On the board',
            PillSwitch(value: _onBoard, onChanged: (x) => setState(() => _onBoard = x)),
          ),

          // ---------- reminders ----------
          head('REMIND ME'),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in reminders)
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.notifications_active_rounded, size: 15, color: pal.accentInk),
                        const SizedBox(width: 6),
                        Text(
                          '${remindLabel(r, timed: timed)}${!timed ? ', ${minLabel(t.remindTime ?? app.taskRemindTime ?? kTaskDayBase, use24h: app.use24h)}' : ''}',
                          style: inter(13.5, FontWeight.w600, color: pal.ink),
                        ),
                        Pressable(
                          scale: .8,
                          onTap: () => setState(() => t.remind = [...reminders]..remove(r)),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.close, size: 15, color: pal.label),
                          ),
                        ),
                      ],
                    ),
                  ),
                Pressable(
                  scale: .92,
                  onTap: () async {
                    final x = await pickReminders(
                      context,
                      reminders,
                      timed: timed,
                      dayTime: minLabel(t.remindTime ?? app.taskRemindTime ?? kTaskDayBase, use24h: app.use24h),
                    );
                    if (x != null) setState(() => t.remind = x);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.label.withValues(alpha: .6), width: 1.2),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add, size: 16, color: pal.ink),
                        const SizedBox(width: 4),
                        Text(
                          reminders.isEmpty ? 'Add a reminder' : 'Add',
                          style: inter(13.5, FontWeight.w600, color: pal.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(height: 1, color: pal.panelRule),
        ],

        // ---------- organise ----------
        head('ORGANISE'),
        fr(
          'Line',
          Pressable(
            onTap: () async {
              final x = await pickOption<String>(context, 'Line', [
                for (final l in app.s.lines) (l.id, '${l.label} · ${l.name}'),
              ], t.cat);
              if (x != null) setState(() => t.cat = x);
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LineBadge(line, size: 26, fontSize: 12),
                const SizedBox(width: 8),
                Text(line.name, style: inter(16, FontWeight.w600, color: pal.ink)),
                const SizedBox(width: 8),
                SvgIcon('chev', size: 14, color: pal.sub),
              ],
            ),
          ),
        ),
        fr('Priority', PrioPicker(value: t.prio, onChanged: (v) => setState(() => t.prio = v))),
        fr('Starred', PillSwitch(value: t.star, onChanged: (v) => setState(() => t.star = v))),

        // ---------- bill ----------
        head('BILL'),
        fr(
          'Amount',
          SizedBox(
            width: 150,
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.right,
              onChanged: (_) => setState(() {}),
              style: inter(16, FontWeight.w600, color: pal.ink),
              cursorColor: kYellow,
              decoration: InputDecoration(
                prefixText: m.currency,
                prefixStyle: inter(16, FontWeight.w600, color: pal.label),
                hintText: 'None',
                hintStyle: inter(16, FontWeight.w500, color: pal.placeholder),
                isDense: true,
                filled: true,
                fillColor: pal.field,
                contentPadding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        if (billCat != null) ...[
          fr(
            'Category',
            chip('${billCat.emoji}  ${billCat.name}', () async {
              final x = await pickMoneyCat(context, income: false, current: billCat.id, recent: _mem.recentCats);
              if (x != null) setState(() => t.mcat = x);
            }, fill: hexColor(billCat.color)),
          ),
          if (m.accounts.isNotEmpty)
            fr(
              'Pay from',
              chip(
                t.acct.isEmpty ? 'Default · ${acctText(m, m.newAcct, none: 'none')}' : acctText(m, t.acct),
                () async {
                  final x = await pickAccount(context, m, t.acct, title: 'Pay from', noneLabel: 'The default account');
                  if (x != null) setState(() => t.acct = x);
                },
              ),
            ),
        ],

        // ---------- steps ----------
        head('STEPS'),
        const SizedBox(height: 4),
        for (final s in t.subs)
          Row(
            children: [
              TaskCheck(
                done: s.done,
                color: inkFor(hexColor(line.color), pal),
                size: 20,
                onTap: () => setState(() => s.done = !s.done),
                label: s.title,
              ),
              Expanded(
                child: TextField(
                  controller: _ctl(s),
                  style: inter(
                    15,
                    FontWeight.w500,
                    color: s.done ? pal.label : pal.ink,
                  ).copyWith(decoration: s.done ? TextDecoration.lineThrough : null),
                  cursorColor: kYellow,
                  decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                ),
              ),
              Semantics(
                button: true,
                label: 'Remove step',
                excludeSemantics: true,
                child: Pressable(
                  scale: .8,
                  onTap: () => setState(() => t.subs.remove(s)),
                  child: SizedBox(
                    width: kMinTap,
                    height: kMinTap,
                    child: Center(child: Icon(Icons.close, size: 18, color: pal.label)),
                  ),
                ),
              ),
            ],
          ),
        Row(
          children: [
            Padding(
              padding: const EdgeInsets.all(9),
              child: Icon(Icons.add, size: 20, color: pal.label),
            ),
            Expanded(
              child: TextField(
                controller: _newSub,
                focusNode: _newSubFocus,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _addSub(),
                textInputAction: TextInputAction.next,
                style: inter(15, FontWeight.w500, color: pal.ink),
                cursorColor: kYellow,
                decoration: InputDecoration(
                  hintText: 'Add a step',
                  hintStyle: inter(15, FontWeight.w500, color: pal.placeholder),
                  border: InputBorder.none,
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SheetBtn(
          widget.isNew ? (amount > 0 ? 'Add bill · ${app.cash(amount)}' : 'Add task') : 'Save',
          kind: BtnKind.yellow,
          onTap: _save,
        ),
        if (!widget.isNew)
          SheetBtn(
            t.done ? 'Mark not done' : (t.isBill ? 'Mark paid' : 'Mark done'),
            onTap: () {
              Navigator.pop(context);
              app.saveTask(_read()..done = t.done);
              app.setTaskDone(t.id, !t.done);
            },
          ),
        if (!widget.isNew) SheetBtn('Delete task', kind: BtnKind.red, onTap: _delete),
      ],
    );
  }
}
