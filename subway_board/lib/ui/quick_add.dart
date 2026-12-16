// The + sheet: one line of text becomes a task, an event or a spend. What the
// parser picks up shows as chips you can tap away; the controls below set the
// rest by hand. "Also" makes more than one from the same line: a task with a
// time gets a calendar slot, an amount becomes a spend logged when it's ticked
// off; an event can carry a to-do (and that spend) the same way. All linked.
//
// Spends always show their category and account. The category starts on what
// you picked for the same title before (your history), then a keyword match,
// and it never changes once you've picked one yourself.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart' show lengthToEnd;
import '../core/model.dart';
import '../core/money.dart';
import '../core/quick.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import '../services/health_store.dart';
import '../services/resume.dart';
import 'haptics.dart';
import 'lines.dart' show SheetField;
import 'money.dart';
import 'motion.dart';
import 'pickers.dart';
import 'suggest_chip.dart';
import 'tasks.dart';
import 'templates.dart';
import 'theme.dart';
import 'widgets.dart';

part 'quick_add_logic.dart';
part 'quick_add_parts.dart';

/// What was typed when the sheet was closed without adding it (back gesture,
/// ✕, tap outside), put back the next time it opens.
String _draft = '', _draftNote = '';

/// Forgets the kept draft, so each test's sheet starts empty.
@visibleForTesting
void clearQuickDraft() => _draft = _draftNote = '';

/// Quick add as it was when Android closed the app: [text] and [note] typed.
Future<void> resumeQuickAdd(BuildContext context, QMode mode, String text, String note) {
  _draft = text;
  _draftNote = note;
  return openQuickAdd(context, mode: mode, resumed: true);
}

/// A bill to open the sheet on (Money's LOOKS RECURRING → "Make it a bill"):
/// the line (title and amount), its money category and pay-from account, the
/// first due day and the repeat, as if picked by hand. '' leaves one to the
/// sheet, as usual.
typedef QuickBill = ({String text, String mcat, String acct, String due, String repeat});

/// [resumed]: brought back after Android closed the app. It opens with the
/// keyboard down: asking for it while the app is still starting leaves
/// Flutter thinking it's up after it goes (and the tab bar hidden).
/// [bill]: opens in TASK with that bill filled in, ready to add (a kept draft
/// stays kept for next time).
Future<void> openQuickAdd(BuildContext context, {QMode? mode, bool resumed = false, QuickBill? bill}) {
  final app = context.read<AppState>();
  return showSheet<void>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _QuickSheet(
        bill != null ? QMode.task : (mode ?? app.quickDefault),
        host: context,
        resumed: resumed,
        bill: bill,
      ),
    ),
    scrolls: false, // the button stays pinned under the scrolling part
  );
}

class _QuickSheet extends StatefulWidget {
  final QMode mode;

  /// The screen that opened the sheet. Not for opening the next sheet: the
  /// tab bar with the + is taken down while the keyboard is up.
  final BuildContext host;

  /// Brought back after Android closed the app: no keyboard until tapped.
  final bool resumed;

  /// Opened on this bill (see [openQuickAdd]).
  final QuickBill? bill;
  const _QuickSheet(this.mode, {required this.host, this.resumed = false, this.bill});
  @override
  State<_QuickSheet> createState() => _QuickSheetState();
}

class _QuickSheetState extends State<_QuickSheet> with _QuickSheetLogic, KeepsDraft<_QuickSheet> {
  @override
  String get draftKind => 'quick';

  /// The line and note as typed, and the mode (not the picks: they're redone
  /// from the text, and a sheet is a few seconds' work).
  @override
  Map<String, Object?>? draftData() =>
      _used || _text.text.trim().isEmpty ? null : {'mode': mode.name, 'text': _text.text, 'note': _note.text};

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final q = _q;
    final kind = _kindOf(q);
    final suggestions = _suggestionsFor(q, kind);
    // Everything but the button scrolls; the button is pinned under it, so it
    // always shows in full above the keyboard (2.14.2 audit #1: the controls'
    // matched height plus a typed range pushed it half out of the sheet).
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _body(pal, q, kind, suggestions)),
          ),
        ),
        // "Log and add another" sits beside the button, not under it, so the
        // keyboard never covers it.
        if (mode == QMode.spend && app.relay == null && (q.amount != null || _logged > 0))
          Row(
            children: [
              Expanded(
                child: SheetBtn(_cta(q, kind), kind: BtnKind.yellow, onTap: _submit),
              ),
              const SizedBox(width: 8),
              _LogAnother(logged: _logged, onTap: q.amount != null ? () => _submit(again: true) : null),
            ],
          )
        else
          SheetBtn(_cta(q, kind), kind: BtnKind.yellow, onTap: _submit),
      ],
    );
  }

  /// The mode switch, the field and the controls: the part that scrolls.
  List<Widget> _body(Pal pal, Quick q, String kind, List<String> suggestions) => [
    Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Segmented<QMode>(
              options: const [(QMode.task, 'TASK'), (QMode.event, 'EVENT'), (QMode.spend, 'MONEY')],
              value: mode,
              onChanged: _setMode,
              tone: SegmentedTone.accent,
            ),
          ),
        ),
        const SizedBox(width: 8),
        _CloseButton(onTap: () => Navigator.pop(context)),
      ],
    ),
    const SizedBox(height: 12),
    // Templates sit at the end of the line until something is typed (not in
    // the widget's window, which only relays single adds).
    Row(
      children: [
        Expanded(child: _field(pal, kind)),
        if (_text.text.isEmpty && _logged == 0 && widget.bill == null && app.relay == null) ...[
          const SizedBox(width: 8),
          TemplatesChip(onTap: _openTemplates),
        ],
      ],
    ),
    if (_modeDateNote case final note?) _ModeDateNote(note),
    const SizedBox(height: 6),

    // The controls: every mode is as tall as the tallest one gets while
    // typing (a spend with past titles and its amount chip, a task or an
    // event with its ALSO and bill rows), so neither switching modes nor
    // typing moves the sheet's top edge. Only steps and notes add height.
    _MatchHeight(
      ghosts: _measure
          ? [_moneyBody(q, ghost: true), _planBody(q, ghost: QMode.task), _planBody(q, ghost: QMode.event)]
          : const [],
      // The examples sit at its foot, above the button, in room the
      // typed rows take over once there's text.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyedSubtree(
            key: ValueKey(mode),
            child: mode == QMode.spend ? _moneyBody(q, suggestions: suggestions) : _planBody(q),
          ),
          if (_text.text.isEmpty && _logged == 0) _ExampleHint(_example(kind)),
        ],
      ),
    ),

    if (mode != QMode.spend && _steps.isNotEmpty)
      Padding(padding: const EdgeInsets.only(top: 10), child: _stepsEditor(q)),
    if (_showNote)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: SheetField(controller: _note, hint: mode == QMode.task ? 'Details' : 'Note', maxLines: 3),
      ),
  ];

  void _openTemplates() {
    final host = Navigator.of(context).context; // outlives this sheet
    Navigator.pop(context);
    if (host.mounted) openTemplates(host);
  }

  /// Placeholder in the empty field.
  String _hint(String kind) => switch (mode) {
    QMode.task => 'Submit HW fri 5pm',
    QMode.event => 'Gym tomorrow 6pm for 1h',
    QMode.spend => switch (kind) {
      'income' => 'Salary 50000',
      'transfer' => 'Card bill 2000',
      _ => 'Lunch 180',
    },
  };

  /// Examples under the button until something is typed.
  String _example(String kind) => switch (mode) {
    QMode.task => 'Try “Rent ₹15000 1st monthly”, “Gym every 2 days !1”',
    QMode.event => 'Try “Lab meeting wed 3pm for 90m” or “Dinner fri 8pm ₹1200”',
    QMode.spend => switch (kind) {
      'income' => 'Try “Salary 50000” or “Refund 1.2k yesterday”',
      'transfer' => 'Try “Card bill 2000” or “Savings 5k”',
      _ => 'Try “Metro 40”, “Groceries 1.2k yesterday”, “+5000 refund”',
    },
  };

  /// The button says what will happen: "Add task + event · ₹3,700".
  String _cta(Quick q, String kind) {
    final m = app.s.money;
    final spend = _spendOn(q);
    final money = spend ? ' · ${app.cash(q.amount!)}' : '';
    switch (mode) {
      case QMode.task:
        return _calOn(q) ? 'Add task + event$money' : (spend ? 'Add bill$money' : 'Add task');
      case QMode.event:
        return 'Add to board${_todoOn(q) ? ' + task' : ''}$money';
      case QMode.spend:
        final income = kind == 'income';
        if (q.amount == null) return kind == 'transfer' ? 'Log transfer' : (income ? 'Log income' : 'Log spend');
        if (kind == 'transfer') {
          final mv = _moveOf();
          return 'Move ${app.cash(q.amount!)} · ${m.acctOf(mv.from)?.name ?? ''} → ${m.acctOf(mv.to)?.name ?? ''}';
        }
        final acctName = m.acctOf(_acctOf(q))?.name;
        return '${income ? 'Log income' : 'Log'} ${app.cash(q.amount!)} · ${m.catOf(_catOf(q).cat).name}'
            '${acctName != null ? ' · $acctName' : ''}';
    }
  }

  /// Past titles that start like the one typed (spends and income only).
  List<String> _suggestionsFor(Quick q, String kind) {
    if (mode != QMode.spend || kind == 'transfer' || _text.text.trim().isEmpty) return const [];
    final title = q.title.toLowerCase();
    return _mem(kind == 'income').complete(q.title).where((s) => s.toLowerCase() != title).toList();
  }

  /// The amount read in Money, with its ✕ (null: none).
  Widget? _amountChip(Quick q, String kind) => mode == QMode.spend && q.amount != null
      ? _ParsedChip(
          key: const ValueKey(QKind.amount),
          label: '${kind == 'income' ? '+' : ''}${app.cash(q.amount!)}',
          onClear: () => _drop(QKind.amount),
        )
      : null;

  /// What the parser read that no control below shows: for now, the amount
  /// in Money (every other kind has its own control).
  Widget _parsedChips(Quick q, String kind) {
    final chips = [?_amountChip(q, kind)];
    return AnimatedSize(
      duration: Motion.snappyDur,
      curve: Motion.snappy,
      alignment: Alignment.topLeft,
      child: chips.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 2),
              child: Wrap(spacing: 8, runSpacing: 8, children: chips),
            ),
    );
  }

  /// Why the category is what it is, in words (null: nothing to say yet).
  String? _catReason(Quick q, ({String cat, CatWhy? why, int times, String key}) pick) => switch (pick.why) {
    null => 'Your pick',
    CatWhy.history =>
      pick.times > 1
          ? 'What you picked for “${pick.key}” · ${pick.times} times'
          : 'What you picked for “${pick.key}” last time',
    CatWhy.keyword => pick.key == '#' ? 'From the #tag' : 'Matched a keyword of ${app.s.money.catOf(pick.cat).name}',
    CatWhy.fallback => q.title.isEmpty ? null : 'Default category · tap to change',
  };

  /// The one line everything is typed into.
  Widget _field(Pal pal, String kind) => TextField(
    controller: _text,
    focusNode: _focus,
    autofocus: !widget.resumed,
    textCapitalization: TextCapitalization.sentences,
    keyboardType: TextInputType.text,
    textInputAction: TextInputAction.done,
    onSubmitted: (_) => _submit(),
    maxLines: null,
    style: Typo.lead(color: pal.ink),
    cursorColor: pal.accent,
    decoration: InputDecoration(
      hintText: _hint(kind),
      hintMaxLines: 1,
      hintStyle: Typo.lead(color: pal.placeholder),
      border: InputBorder.none,
      isDense: true,
      // 48 dp tall: Android's smallest tap target.
      contentPadding: const EdgeInsets.symmetric(vertical: 9),
    ),
  );

  /// A task's or event's steps, in its line's colour.
  Widget _stepsEditor(Quick q) => _StepsEditor(
    steps: _steps,
    color: hexColor(app.lineOf(_lineOf(q)).color),
    onNext: _addStep,
    onRemove: (i) => setState(() {
      final (c, f) = _steps.removeAt(i);
      c.dispose();
      f.dispose();
    }),
  );

  // ---------- money: kind, category (or the two accounts), date ----------

  /// [ghost] builds a plain spend, never shown: every mode is at least as
  /// tall as it, so switching modes doesn't make the sheet jump.
  /// It carries the past titles that match ([suggestions]) and the amount
  /// chip; the ghost keeps room for both.
  Widget _moneyBody(Quick q, {bool ghost = false, List<String> suggestions = const []}) {
    final pal = Pal.of(context);
    final due = _dueOf(q);
    final k = ghost ? 'spend' : _kindOf(q);
    final inc = k == 'income';
    final bill = ghost ? null : _billLike(q, k);
    final top = <Widget>[
      // Past titles that start the same way: one tap fills it in (and its
      // category). The amount read rides at the front of their row, so the
      // two never take two rows.
      if (ghost)
        // As tall as the taller of the two: the amount chip's own row.
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: _TitleSuggestions(
            leads: [_ParsedChip(label: app.cash(25000), onClear: () {})],
            titles: const ['Lunch'],
            onPick: (_) {},
          ),
        )
      else if (suggestions.isNotEmpty || bill != null)
        // One sideways row, never two: the sheet keeps its height.
        _TitleSuggestions(
          leads: [
            ?_amountChip(q, k),
            if (bill != null)
              SuggestChip(
                key: const ValueKey('make-bill'),
                count: 'make-bill',
                countFor: '${identityHashCode(this)}',
                text: 'Make it a bill · ${repeatLabel(bill)}',
                semantics: 'Make it a bill that repeats ${repeatLabel(bill).toLowerCase()}, in tasks',
                onTap: () => _makeBill(q),
              ),
          ],
          titles: suggestions,
          onPick: (s) => _useTitle(q, s),
        )
      else
        _parsedChips(q, k),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Segmented<String>(
                  options: [('spend', 'SPEND'), ('income', 'INCOME'), if (_canMove) ('transfer', 'TRANSFER')],
                  value: k,
                  onChanged: ghost ? (_) {} : _setKind,
                  tone: inc ? SegmentedTone.positive : SegmentedTone.neutral,
                ),
              ),
            ),
            if (k != 'transfer') ...[const SizedBox(width: 4), _AllCategories(onTap: ghost ? null : () => _pickCat(q))],
          ],
        ),
      ),
    ];
    top.addAll(k == 'transfer' ? _transferRows(q) : _categoryRows(q, income: inc, ghost: ghost));
    final tools = _moneyTools(q, pal, k, due: due, ghost: ghost);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
        Padding(padding: const EdgeInsets.only(top: 12), child: _ToolGrid(tools)),
      ],
    );
  }

  /// FROM and TO account chips, and what the move does to both balances.
  List<Widget> _transferRows(Quick q) {
    final m = app.s.money;
    final mv = _moveOf();
    final bal = app.balancesNow();
    return [
      const _FieldLabel('FROM ACCOUNT'),
      AcctChips(
        m: m,
        selected: mv.from,
        onPick: (id) => setState(() {
          if (id == mv.to) _to = mv.from; // the same one both sides: swap them
          _acct = id;
        }),
      ),
      const _FieldLabel('TO ACCOUNT'),
      AcctChips(
        m: m,
        selected: mv.to,
        onPick: (id) => setState(() {
          if (id == mv.from) _acct = mv.to;
          _to = id;
        }),
      ),
      const SizedBox(height: 4),
      _TransferPreview(
        from: m.acctOf(mv.from),
        to: m.acctOf(mv.to),
        fromBalance: bal[mv.from] ?? 0,
        toBalance: bal[mv.to] ?? 0,
        amount: q.amount ?? 0,
        cash: app.cash,
      ),
    ];
  }

  /// The category strip and why it's picked, then the account.
  List<Widget> _categoryRows(Quick q, {required bool income, required bool ghost}) {
    final m = app.s.money;
    final pick = ghost ? null : _catOf(q);
    final sel = pick?.cat ?? m.fallbackCat;
    return [
      const SizedBox(height: 10),
      CatStrip(
        cats: stripOrder(m, income: income, selected: sel, recent: _mem(income).recentCats),
        selected: sel,
        tag: ghost || pick?.why == CatWhy.history ? 'USUAL' : null, // the ghost keeps room for the tag
        onPick: (id) {
          if (ghost) return;
          tick();
          setState(() => _mcat = id);
        },
        onAll: () {
          if (!ghost) _pickCat(q);
        },
      ),
      _CatReasonLine(
        text: pick == null ? 'Default category · tap to change' : _catReason(q, pick),
        unsure: pick?.why == CatWhy.fallback,
      ),
      if (m.accounts.any((a) => !a.archived)) ...[
        _FieldLabel(income ? 'INTO ACCOUNT' : 'FROM ACCOUNT'),
        AcctChips(
          m: m,
          selected: ghost ? app.effectiveSpendAcct : _acctOf(q),
          onPick: (id) {
            if (!ghost) setState(() => _acct = id);
          },
        ),
      ],
    ];
  }

  /// Date, Note and More under a spend.
  List<_Tool> _moneyTools(Quick q, Pal pal, String k, {required String? due, required bool ghost}) => [
    _Tool(
      due == null ? 'Today' : dueLabel(due, nowMs()),
      SvgIcon('cal', size: 15, color: _toolIconColor(pal, on: due != null)),
      ghost ? null : () => _pickDate(q),
      on: due != null,
      onClear: ghost ? null : () => _drop(QKind.date),
    ),
    _Tool(
      'Note',
      Icon(Icons.notes_rounded, size: 16, color: _toolIconColor(pal, on: _showNote)),
      ghost ? null : () => setState(() => _showNote = !_showNote),
      on: _showNote,
    ),
    if (app.relay == null)
      _Tool('More', Icon(Icons.tune, size: 16, color: pal.ink), ghost ? null : () => _moreMoney(q, k)),
  ];

  /// Opens the full transaction form with everything filled in.
  void _moreMoney(Quick q, String kind) {
    final host = Navigator.of(context).context; // the tab bar that opened this is gone while typing
    final due = _dueOf(q);
    final move = kind == 'transfer' ? _moveOf() : null;
    final c = _mcatOf(q), a = _acctOf(q), note = _note.text.trim();
    _used = true;
    Navigator.pop(context);
    if (!host.mounted) return;
    openTxnSheet(
      host,
      null,
      title: q.title.trim(),
      amount: q.amount,
      cat: move != null ? null : c,
      type: kind,
      acct: move?.from ?? a,
      to: move?.to,
      note: note,
      at: due == null || due == todayStr() ? null : dms(due) + 13 * kHour,
    );
  }

  // ---------- task / event: when, the tools, and what else it makes ----------

  /// [ghost]: built only to be measured, as that mode with its ALSO and
  /// bill rows showing (the tallest it gets while typing).
  Widget _planBody(Quick q, {QMode? ghost}) {
    final md = ghost ?? mode;
    final due = _dueOf(q), time = _timeOf(q);
    final tools = _planTools(q, md);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: DatePresets(
            value: due,
            onPick: (d) => setState(() {
              _due = due == d ? null : d;
              if (_due == null) {
                _ignoreKind(QKind.date);
              } else {
                _ignore.remove(QKind.date);
              }
            }),
            onMore: () => _pickDate(q),
            oneLine: true,
          ),
        ),
        // Events nearly always need a time: the usual ones, one tap each.
        if (md == QMode.event)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _TimePresets(
              value: time,
              use24h: app.use24h,
              onOther: () => _pickTime(q),
              onPick: (t) => setState(() {
                _time = time == t ? null : t;
                if (_time == null) {
                  _ignoreKind(QKind.time);
                } else {
                  _ignore.remove(QKind.time);
                }
              }),
            ),
          ),
        Padding(padding: const EdgeInsets.only(top: 10), child: _ToolGrid(tools)),
        _planExtras(q, md, full: ghost != null),
      ],
    );
  }

  /// What else it makes (ALSO …), and for a bill, its category and account.
  /// [full]: both rows, whatever was typed (for measuring).
  Widget _planExtras(Quick q, QMode md, {bool full = false}) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final also = _alsoChips(q, md, full: full);
    final cat = _spendOn(q) || full ? m.catOf(full ? m.fallbackCat : _catOf(q).cat) : null;
    final spendLike = full ? (md == QMode.task ? m.fallbackCat : null) : _spendLike(q);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (also.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Text('ALSO', style: Typo.tag(color: pal.label)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Wrap(spacing: 8, runSpacing: 8, children: also)),
              ],
            ),
          ),
        // "lunch 250" typed as a task: you've logged it as a spend before. The
        // switch says the category, so it stands in for the bill row.
        if (spendLike != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SuggestChip(
                count: 'log-as-spend',
                countFor: '${identityHashCode(this)}',
                text: 'Log as spend · ${m.catOf(spendLike).name}',
                semantics: 'Log as a spend under ${m.catOf(spendLike).name} instead',
                onTap: () => _logAsSpend(q, spendLike),
              ),
            ),
          )
        // A bill: which category it's logged under and which account pays.
        else if (cat != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _MiniChip(text: '${cat.glyph}  ${cat.name}', color: hexColor(cat.color), onTap: () => _pickCat(q)),
                if (m.accounts.any((a) => !a.archived))
                  _MiniChip(text: acctText(m, _acctOf(q)), onTap: () => _pickAcct(q)),
                Text('when paid', style: Typo.caption(color: pal.label)),
              ],
            ),
          ),
      ],
    );
  }

  /// The task or event tools: time, reminder and repeat (or length and
  /// repeat), line, priority, star, steps, note, and the full form.
  List<Widget> _planTools(Quick q, QMode md) {
    final pal = Pal.of(context);
    final time = _timeOf(q);
    final line = app.lineOf(_lineOf(q));
    final prio = _prioOf(q);
    final rep = _repOf(q);
    final dur = _dur ?? q.dur;
    Color ic(bool on) => _toolIconColor(pal, on: on);
    return [
      if (md == QMode.task) ...[
        _Tool(
          time == null ? 'Time' : minLabel(time, use24h: app.use24h),
          SvgIcon('clock', size: 15, color: ic(time != null)),
          () => _pickTime(q),
          on: time != null,
          onClear: () => _drop(QKind.time),
        ),
        _remindTool(q, pal),
        _Tool(
          rep.isEmpty ? 'Repeat' : repeatLabel(rep),
          SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
          () => _pickRepeat(q),
          on: rep.isNotEmpty,
          onClear: () => _drop(QKind.repeat),
        ),
      ] else ...[
        _Tool(
          dur != null
              ? _durText(dur)
              : (app.calendarPrefs.defaultEventLength != 30
                    ? _durText(app.calendarPrefs.defaultEventLength)
                    : 'Length'),
          Icon(Icons.timelapse_rounded, size: 16, color: ic(dur != null)),
          () => _pickLength(q),
          on: dur != null,
          onClear: () => _drop(QKind.dur),
        ),
        _Tool(
          rep.isEmpty ? 'Repeat' : repeatLabel(rep),
          SvgIcon('repeat', size: 15, color: ic(rep.isNotEmpty)),
          () => _pickEventRepeat(q),
          on: rep.isNotEmpty,
          onClear: () => _drop(QKind.repeat),
        ),
      ],
      _Tool(
        line.name,
        LineBadge(line, size: 20, fontSize: 10),
        () => _pickLine(q),
        on: _line != null || q.has(QKind.line),
        onClear: () => _drop(QKind.line),
      ),
      if (md == QMode.task) ...[
        _Tool(
          prio == 0 ? 'Priority' : 'P$prio',
          prio == 0 ? Icon(Icons.outlined_flag_rounded, size: 16, color: pal.ink) : PrioFlag(prio, size: 16),
          () => _pickPrio(q),
          on: prio > 0,
          onClear: () => _drop(QKind.prio),
        ),
        _Tool('Star', SvgIcon(_starOf(q) ? 'star-on' : 'star', size: 15, color: ic(_starOf(q))), () {
          tick();
          setState(() => _star = !_starOf(q));
        }, on: _starOf(q)),
        _Tool('Steps', Icon(Icons.checklist_rounded, size: 16, color: pal.ink), _addStep),
      ],
      _Tool(
        'Note',
        Icon(Icons.notes_rounded, size: 16, color: ic(_showNote)),
        () => setState(() => _showNote = !_showNote),
        on: _showNote,
      ),
      // "More" opens the full form, which the widget's quick-add window doesn't have.
      if (app.relay == null) _Tool('More', Icon(Icons.tune, size: 16, color: pal.ink), () => _morePlan(q)),
    ];
  }

  /// The reminder tool: an explicit pick, else the default reminder time
  /// (untimed tasks with a date), else none.
  Widget _remindTool(Quick q, Pal pal) {
    final due = _dueOf(q), time = _timeOf(q);
    final defRt = app.taskPrefs.taskRemindTime;
    final defaultOn = due != null && time == null && defRt != null;
    final usingDefault = _remind == null && defaultOn;
    final on = usingDefault || (_remind?.isNotEmpty ?? false);
    final picked = _remind;
    final text = switch (picked) {
      null => usingDefault ? minLabel(defRt, use24h: app.use24h) : 'Remind',
      [] => 'No reminder',
      [final first, ...final rest] =>
        '${remindLabel(first, timed: time != null)}${rest.isNotEmpty ? ' +${rest.length}' : ''}',
    };
    return _Tool(
      text,
      Icon(
        on ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
        size: 16,
        color: _toolIconColor(pal, on: on),
      ),
      () => _pickRemind(q),
      on: on,
      onClear: () => setState(() => _remind = defaultOn ? const [] : null),
    );
  }

  /// "Also": what else this line makes, each a switch.
  /// [full]: every chip that can show, with an amount (for measuring).
  List<Widget> _alsoChips(Quick q, QMode md, {bool full = false}) {
    final cal = _calOn(q), spend = _spendOn(q), todo = _todoOn(q);
    final time = full ? 17 * 60 : _timeOf(q);
    final amount = full ? 120000 : q.amount;
    final len = _durOf(q);
    return [
      if (md == QMode.task)
        _AlsoChip(
          key: const ValueKey('also-cal'),
          on: cal,
          label: (cal || full) && time != null
              ? 'Calendar · ${len != app.calendarPrefs.defaultEventLength ? _spanText(time, len, use24h: app.use24h) : minLabel(time, use24h: app.use24h)}'
              : 'Calendar',
          semantics: cal ? 'Also on the calendar, on. Tap to turn off' : 'Also add to the calendar',
          onTap: () => _toggleCal(q),
        ),
      if (md == QMode.event)
        _AlsoChip(
          key: const ValueKey('also-todo'),
          on: todo,
          label: 'To-do',
          semantics: todo ? 'Also a to-do, on. Tap to turn off' : 'Also add a to-do to tick off',
          onTap: () => _toggleTodo(q),
        ),
      if (md != QMode.spend && amount != null)
        _AlsoChip(
          key: const ValueKey('also-spend'),
          on: spend,
          label: '${app.cash(amount)}${spend || full ? ' when done' : ' spend'}',
          semantics: spend
              ? 'Also log ${app.cash(amount)} when it is done, on. Tap to turn off'
              : 'Also log ${app.cash(amount)} as a spend when done',
          onTap: () => _toggleSpend(q),
        ),
    ];
  }

  /// Opens the full task or event form with everything filled in.
  void _morePlan(Quick q) {
    if (mode == QMode.task) return _more(q);
    final ev = _event(q, q.title.trim());
    final t = _todoOn(q) ? _taskFor(ev, q) : null;
    _used = true;
    Navigator.pop(context);
    app.openDraft(ev, task: t);
  }
}
