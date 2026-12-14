// Add / Edit tab.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/util.dart';
import '../services/resume.dart';
import 'form_rows.dart';
import 'haptics.dart';
import 'lines.dart';
import 'theme.dart';
import 'widgets.dart';

/// One-tap lengths, held down on the Ends chip.
const _durs = [15, 30, 45, 60, 90, 120, 180, 240, 300, 360, 480];
String durLabel(int m) => m < 60 ? '$m min' : (m % 60 != 0 ? '${m ~/ 60} hr ${m % 60} min' : '${m ~/ 60} hr');

/// The Ends chip: when an event starting at [start] and lasting [len] minutes
/// ends, and its length. "9:00 PM · 3 hr 30 min", "1:00 AM tomorrow · 7 hr".
String endsLabel(int start, int len, {bool use24h = false}) {
  final end = start + len * kMin;
  final days = ((sod(end) - sod(start)) / kDay).round();
  final day = switch (days) {
    0 => '',
    1 => ' tomorrow',
    _ => ' ${weekdayShort(end)}',
  };
  return '${fmtT(end, use24h: use24h)}$day · ${durLabel(len)}';
}

class EventForm extends StatefulWidget {
  const EventForm({super.key});
  @override
  State<EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<EventForm> with KeepsDraft<EventForm> {
  late final AppState app = context.read<AppState>();
  late final Event? view = app.editing;
  late final Event? master = view == null ? null : app.masterOf(view!);
  late final bool ro = view != null && app.readOnly(view!);

  final _name = TextEditingController();
  final _loc = TextEditingController();
  final _notes = TextEditingController();
  final _nameFocus = FocusNode();
  final _scroll = ScrollController();

  late bool allDay;
  late DateTime date; // local midnight
  late TimeOfDay time;
  late int dur; // minutes, or days when all-day
  late String cat;
  String repeat = '', until = '';
  int? remind;
  String calId = ''; // Google calendar to save to; '' = this device only
  bool locOpen = false, moreOpen = false, lineTouched = false;

  @override
  void initState() {
    super.initState();
    int start, end;
    allDay = false;
    // Quick add's "More options" hands over what it already read from the text.
    final d0 = view == null ? app.draft : null;
    app.draft = null;
    final v = view ?? d0;
    if (v != null) {
      start = v.start;
      end = v.end;
      allDay = v.allDay;
    } else if (app.sel == todayStr()) {
      start = (nowMs() / 900000).ceil() * 900000;
      end = start + app.calendarPrefs.defaultEventLength * kMin;
    } else {
      final d = DateTime.fromMillisecondsSinceEpoch(dms(app.sel));
      start = DateTime(d.year, d.month, d.day, 9).millisecondsSinceEpoch;
      end = start + app.calendarPrefs.defaultEventLength * kMin;
    }
    final sd = DateTime.fromMillisecondsSinceEpoch(start);
    date = DateTime(sd.year, sd.month, sd.day);
    time = TimeOfDay(hour: sd.hour, minute: sd.minute);
    dur = allDay ? math.max(1, ((end - start) / kDay).round()) : ((end - start) / kMin).round();
    cat = v?.cat ?? app.activeCat ?? app.calendarPrefs.defaultEventLine;
    _name.text = v?.title ?? '';
    _loc.text = v?.loc ?? '';
    _notes.text = v?.notes ?? '';
    final m = master ?? d0;
    repeat = m?.repeat?.freq ?? '';
    until = m?.repeat?.until ?? '';
    if (d0 != null) lineTouched = d0.catManual;
    remind = v?.remind;
    locOpen = v != null && (v.loc.isNotEmpty || v.notes.isNotEmpty);
    moreOpen = (m?.repeat != null) || remind != null;
    if (app.s.settings.mode == 'api') {
      calId = v == null ? app.s.settings.defaultCalId : (v.source == 'gapi' ? v.calId ?? '' : '');
    }
    _name.addListener(_autoLine);
    final r = app.resumeEvent;
    app.resumeEvent = null;
    if (r != null && r['edit'] == view?.id) _applyDraft(r);
  }

  @override
  String get draftKind => 'event';

  /// Kept when the app goes to the background: an edit, or a new event with
  /// anything typed. A read-only event has nothing to keep.
  @override
  Map<String, Object?>? draftData() {
    if (ro) return null;
    final v = _read();
    if (view == null && v.title.isEmpty && v.loc.isEmpty && v.notes.isEmpty) return null;
    return {
      'edit': view?.id,
      'title': _name.text,
      'loc': _loc.text,
      'notes': _notes.text,
      'cat': v.cat,
      'start': v.start,
      'dur': dur,
      'allDay': v.allDay,
      'repeat': repeat,
      'until': until,
      'remind': v.remind,
      'calId': calId,
      'lineTouched': lineTouched,
    };
  }

  /// Puts back what [draftData] kept.
  void _applyDraft(Map<String, Object?> r) {
    T? get<T>(String k) => r[k] is T ? r[k] as T : null;
    allDay = get<bool>('allDay') ?? allDay;
    if (get<int>('start') case final s?) {
      final d = DateTime.fromMillisecondsSinceEpoch(s);
      date = DateTime(d.year, d.month, d.day);
      time = TimeOfDay(hour: d.hour, minute: d.minute);
    }
    dur = get<int>('dur') ?? dur;
    if (get<String>('cat') case final c? when app.s.lines.any((l) => l.id == c)) cat = c;
    _name.text = get<String>('title') ?? _name.text;
    _loc.text = get<String>('loc') ?? _loc.text;
    _notes.text = get<String>('notes') ?? _notes.text;
    repeat = get<String>('repeat') ?? repeat;
    until = get<String>('until') ?? until;
    remind = get<int>('remind');
    calId = get<String>('calId') ?? calId;
    lineTouched = get<bool>('lineTouched') ?? lineTouched;
    locOpen = locOpen || _loc.text.isNotEmpty || _notes.text.isNotEmpty;
    moreOpen = moreOpen || repeat.isNotEmpty || remind != null;
  }

  @override
  void dispose() {
    _name.dispose();
    _loc.dispose();
    _notes.dispose();
    _nameFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _autoLine() {
    if (view != null || lineTouched) return;
    final c = matchLine(app.s, _name.text, _loc.text);
    if (c != null && c != cat) setState(() => cat = c);
  }

  List<(int, String)> get _durOptions {
    final opts = allDay
        ? [for (var n = 1; n <= 7; n++) (n, n == 1 ? '1 day' : '$n days')]
        : [for (final m in _durs) (m, durLabel(m))];
    if (!opts.any((o) => o.$1 == dur)) {
      opts
        ..add((dur, allDay ? '$dur days' : durLabel(dur)))
        ..sort((a, b) => a.$1.compareTo(b.$1));
    }
    return opts;
  }

  FormValues _read() {
    final start = allDay
        ? date.millisecondsSinceEpoch
        : DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch;
    return FormValues(
      title: _name.text.trim(),
      cat: cat,
      loc: _loc.text.trim(),
      notes: clip(_notes.text.trim(), 2000),
      start: start,
      end: allDay ? addDays(start, dur) : start + dur * kMin,
      allDay: allDay,
      repeat: repeat,
      until: repeat.isNotEmpty ? until : '',
      remind: remind,
      calId: app.s.settings.mode == 'api' ? calId : '',
    );
  }

  void _save() {
    final err = app.saveEvent(_read());
    if (err != null) {
      _nameFocus.requestFocus();
      app.showToast(err);
    }
  }

  Future<void> _delete() async {
    final v = view, m = master;
    if (v == null || m == null) return;
    String? c;
    if (!ro && v.seriesId != null) {
      c = await ask<String>(context, 'Delete repeating event', '"${m.title}" repeats.', const [
        AskBtn('Only this one', 'one'),
        AskBtn('Every occurrence', 'all', BtnKind.red),
      ]);
      if (c == null) return;
    } else if (app.isGoogleEvent(m)) {
      c = await ask<String>(context, 'Delete event', "It's also in your Google Calendar.", const [
        AskBtn('Delete everywhere', 'all', BtnKind.red),
        AskBtn('Hide on this board', 'hide'),
      ]);
      if (c == null) return;
    }
    // Made with a task: that goes too, or stays on its own.
    final t = c == 'one' ? null : app.taskOfEvent(m);
    var withTask = false;
    if (t != null) {
      if (!mounted) return;
      final w = await ask<String>(
        context,
        'Delete event',
        '"${t.title}" is also a task${t.isBill ? ' with a ${app.cash(t.amount)} bill' : ''}.',
        const [AskBtn('Delete event and task', 'both', BtnKind.red), AskBtn('Delete event, keep task', 'event')],
      );
      if (w == null) return;
      withTask = w == 'both';
    }
    app.deleteEvent(choice: c, withTask: withTask);
  }

  /// Made with a task (or will be, from quick add's "Also"): says so, and what
  /// a tick does.
  Widget? _linkNote(Pal pal) {
    final t = master != null ? app.taskOfEvent(master!) : (view == null ? app.draftTask : null);
    if (t == null) return null;
    final bill = t.isBill ? ' · ${app.cash(t.amount)} logged when it\'s ticked off' : '';
    final done = master != null && t.repeat.isEmpty && t.done;
    final text = master == null
        ? 'Also adds a to-do$bill.'
        : done
        ? 'Linked task · done${t.isBill ? ' · ${app.cash(t.amount)} paid' : ''}.'
        : 'Linked task$bill. Name, line, day and time stay in step.';
    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 4),
      padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
      decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? pal.accent : null,
              border: Border.all(color: pal.accentInk, width: 2),
            ),
            child: done ? Center(child: SvgIcon('check', size: 12, color: pal.onAccent)) : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: Typo.meta(height: 1.35, color: pal.ink).strong),
          ),
        ],
      ),
    );
  }

  /// "Save to" row: which Google calendar a new/local event goes to.
  Widget _saveTo() {
    final st = app.s.settings;
    final writable = st.calendars.where((c) => c.writable).toList();
    final opts = <(String, String)>[
      if (writable.isEmpty) (st.defaultCalId, 'Google Calendar') else for (final c in writable) (c.id, c.name),
      ('', 'This device only'),
    ];
    final label =
        opts.where((o) => o.$1 == calId).firstOrNull?.$2 ?? (calId.isEmpty ? 'This device only' : 'Google Calendar');
    final locked = view?.source == 'gapi'; // already in Google; moving between calendars isn't supported
    return FormRow(
      'Save to',
      FormChip(
        label,
        locked
            ? null
            : () async {
                final x = await pickOption<String>(context, 'Save to', opts, calId);
                if (x != null && mounted) setState(() => calId = x);
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final v = view;
    final note = _editNote();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHead(
          title: v == null ? 'Add Event' : (ro ? 'Synced Event' : 'Edit Event'),
          trailing: v == null
              ? CircleBtn(label: 'Reset', onTap: () => app.openForm(null), child: const SvgIcon('reset'))
              : CloseCircleBtn(onTap: () => app.switchTab('board')),
        ),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            ),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
              children: [
                _nameField(),
                ?_linkNote(pal),
                ..._whenRows(),
                _lineRow(),
                if (app.s.settings.mode == 'api') _saveTo(),
                _Expander('Location & notes', open: locOpen, onTap: () => setState(() => locOpen = !locOpen)),
                ..._locationRows(),
                _Expander('Repeat & reminder', open: moreOpen, onTap: () => setState(() => moreOpen = !moreOpen)),
                ..._repeatRows(),
                if (note.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    decoration: BoxDecoration(color: pal.infoBg, borderRadius: BorderRadius.circular(10)),
                    child: Text(note, style: Typo.meta(height: 1.4, color: pal.infoFg)),
                  ),
                ..._buttons(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Why some fields can't change, or where changes go ('' = nothing to say).
  String _editNote() {
    final v = view;
    if (ro) {
      return 'From your read-only iCal link. You can change its line and reminder here; edit everything else in Google Calendar.';
    }
    if (v?.seriesId != null) return 'Repeating event. Changes apply to every occurrence.';
    if (v?.source == 'gapi' && app.s.settings.mode == 'api') {
      return 'Synced with Google Calendar. Changes are sent back.';
    }
    return '';
  }

  Widget _nameField() {
    final pal = Pal.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('EVENT NAME', style: Typo.tag(color: pal.label)),
          TextField(
            controller: _name,
            focusNode: _nameFocus,
            enabled: !ro,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _save(),
            cursorColor: pal.accent,
            style: Typo.lead(color: pal.ink),
            decoration: InputDecoration(
              hintText: "What's happening?",
              hintStyle: Typo.lead(color: pal.placeholder),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(0, 6, 0, 2),
            ),
          ),
        ],
      ),
    );
  }

  /// All day, when it starts, and how long it lasts.
  List<Widget> _whenRows() {
    final dateLabel = dayHeading(date.millisecondsSinceEpoch, year: true);
    final timeMs = DateTime(2000, 1, 1, time.hour, time.minute).millisecondsSinceEpoch;
    return [
      FormRow(
        'All day',
        PillSwitch(
          value: allDay,
          onChanged: ro
              ? null
              : (x) => setState(() {
                  allDay = x;
                  dur = x ? 1 : app.calendarPrefs.defaultEventLength;
                }),
        ),
      ),
      FormRow(
        'Starts',
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.end,
          children: [
            FormChip(
              dateLabel,
              ro
                  ? null
                  : () async {
                      final d = await pickDate(context, date);
                      if (d != null && mounted) setState(() => date = DateTime(d.year, d.month, d.day));
                    },
            ),
            if (!allDay)
              FormChip(
                fmtT(timeMs, use24h: app.use24h),
                ro
                    ? null
                    : () async {
                        final t = await pickTime(context, time);
                        if (t != null && mounted) setState(() => time = t);
                      },
              ),
          ],
        ),
      ),
      if (allDay)
        FormRow('Lasts', FormChip(_durOptions.firstWhere((o) => o.$1 == dur).$2, ro ? null : _pickLength))
      else
        _endsRow(),
    ];
  }

  /// The start as it stands in the form.
  int get _startMs => DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch;

  /// When it ends and how long that is. Tap: the end time. Hold, or the
  /// "Quick lengths" link under it: a length from the quick list. Moving
  /// the start keeps the length.
  Widget _endsRow() {
    final label = endsLabel(_startMs, dur, use24h: app.use24h);
    final chip = FormChip(label, ro ? null : _pickEnd, wide: true);
    if (ro) return FormRow('Ends', chip);
    return FormRow(
      'Ends',
      hint: 'Quick lengths',
      hintBelow: true,
      // "Ends" is short: the chip takes 4/5 so "12:45 AM tomorrow · 1 hr 20 min" fits.
      controlFlex: 4,
      onHint: _pickLength,
      Semantics(
        button: true,
        label: 'Ends $label. Tap to pick the end time',
        onTap: _pickEnd,
        onLongPress: _pickLength,
        onLongPressHint: 'pick a length',
        excludeSemantics: true,
        child: GestureDetector(
          onLongPress: () {
            tick();
            _pickLength();
          },
          child: chip,
        ),
      ),
    );
  }

  /// The end time. One at or before the start is the next day.
  Future<void> _pickEnd() async {
    final start = DateTime.fromMillisecondsSinceEpoch(_startMs);
    final end = DateTime.fromMillisecondsSinceEpoch(_startMs + dur * kMin);
    final endMin = end.hour * 60 + end.minute;
    final t = await pickTime(
      context,
      TimeOfDay(hour: end.hour, minute: end.minute),
      helpText: 'ENDS',
    );
    if (t == null || !mounted || t.hour * 60 + t.minute == endMin) return;
    final len = lengthToEnd(start.hour * 60 + start.minute, t.hour * 60 + t.minute);
    if (len > kMaxEventMin) {
      app.showToast('An event can last up to 24 hr');
      return;
    }
    setState(() => dur = len);
  }

  /// A length from the quick list (days, for an all-day event).
  Future<void> _pickLength() async {
    final x = await pickOption<int>(context, allDay ? 'Lasts' : 'Length', _durOptions, dur);
    if (x != null && mounted) setState(() => dur = x);
  }

  Widget _lineRow() {
    final line = app.lineOf(cat);
    return FormRow(
      'Line',
      GestureDetector(
        onTap: tapped(() async {
          final x = await pickOption<String>(context, 'Line', [
            for (final l in app.s.lines) (l.id, '${l.label} · ${l.name}'),
          ], cat);
          if (x != null && mounted) {
            setState(() {
              cat = x;
              lineTouched = true;
            });
          }
        }),
        child: LineValue(line),
      ),
    );
  }

  List<Widget> _locationRows() => [
    if (locOpen)
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          children: [
            IgnorePointer(
              ignoring: ro,
              child: Opacity(
                opacity: ro ? .5 : 1,
                child: SheetField(controller: _loc, hint: 'Location or meeting link'),
              ),
            ),
            const SizedBox(height: 10),
            IgnorePointer(
              ignoring: ro,
              child: Opacity(
                opacity: ro ? .5 : 1,
                child: SheetField(controller: _notes, hint: 'Notes', maxLines: 6),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
  ];

  List<Widget> _repeatRows() {
    final pal = Pal.of(context);
    final v = view;
    final remDefault = kRemind[app.s.settings.remindDefault] ?? kRemind[0]!;
    return [
      if (moreOpen) ...[
        if (v?.source != 'gapi') ...[
          FormRow(
            'Repeat',
            FormChip(
              kRepeatLabels[repeat]!,
              ro
                  ? null
                  : () async {
                      final x = await pickOption<String>(
                        context,
                        'Repeat',
                        kRepeatLabels.entries.map((e) => (e.key, e.value)).toList(),
                        repeat,
                      );
                      if (x != null && mounted) setState(() => repeat = x);
                    },
            ),
          ),
          if (repeat.isNotEmpty)
            FormRow(
              'Until',
              Row(
                children: [
                  FormChip(
                    until.isEmpty ? 'Forever' : '${monthDay(dms(until))} ${until.substring(0, 4)}',
                    ro
                        ? null
                        : () async {
                            final d = await pickDate(
                              context,
                              until.isEmpty ? date : DateTime.fromMillisecondsSinceEpoch(dms(until)),
                            );
                            if (d != null && mounted) setState(() => until = dstr(d.millisecondsSinceEpoch));
                          },
                  ),
                  if (until.isNotEmpty && !ro)
                    IconButton(
                      tooltip: 'Repeat forever',
                      onPressed: tapped(() => setState(() => until = '')),
                      icon: Icon(Icons.close, size: 18, color: pal.label),
                    ),
                ],
              ),
            ),
        ],
        FormRow(
          'Reminder',
          FormChip(remind == null ? 'Default (${remDefault.toLowerCase()})' : kRemind[remind]!, () async {
            final x = await pickOption<int>(context, 'Reminder', [
              (-999, 'Default (${remDefault.toLowerCase()})'),
              ...kRemind.entries.map((e) => (e.key, e.value)),
            ], remind ?? -999);
            if (x != null && mounted) setState(() => remind = x == -999 ? null : x);
          }),
        ),
      ],
    ];
  }

  /// Save, and for an existing event delete (or hide, when it's read-only).
  List<Widget> _buttons() {
    final pal = Pal.of(context);
    final v = view;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Material(
          color: pal.accent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: tapped(_save),
            child: Container(
              padding: const EdgeInsets.all(18),
              alignment: Alignment.center,
              child: Text(v == null ? 'ADD TO BOARD' : 'SAVE CHANGES', style: Typo.label(color: pal.onAccent)),
            ),
          ),
        ),
      ),
      if (v != null)
        TextButton(
          onPressed: tapped(_delete),
          style: TextButton.styleFrom(padding: const EdgeInsets.all(14)),
          child: Text(ro ? 'Hide from board' : 'Delete event', style: Typo.body(color: pal.red).strong),
        ),
    ];
  }
}

/// "⊕ Location & notes": a row that opens or closes the fields under it.
class _Expander extends StatelessWidget {
  final String label;
  final bool open;
  final VoidCallback onTap;
  const _Expander(this.label, {required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return InkWell(
      onTap: tapped(onTap),
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinTap),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: pal.panelRule)),
        ),
        child: Row(
          children: [
            Text(open ? '⊖' : '⊕', style: Typo.body(color: pal.label)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: Typo.body(color: pal.label)),
            ),
          ],
        ),
      ),
    );
  }
}
