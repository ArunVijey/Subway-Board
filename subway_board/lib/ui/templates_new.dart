// Making a template: from what a day already holds, or typed, one item a line.
part of 'templates.dart';

class _SaveDaySheet extends StatefulWidget {
  const _SaveDaySheet();
  @override
  State<_SaveDaySheet> createState() => _SaveDaySheetState();
}

class _SaveDaySheetState extends State<_SaveDaySheet> {
  late final AppState app = context.read<AppState>();
  late String _day = app.tab == 'board' || app.tab == 'today' ? app.sel : todayStr();
  late List<TplItem> _items = templateItemsOf(app.s, _day);
  final _off = <int>{};
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go(String day) => setState(() {
    _day = day;
    _items = templateItemsOf(app.s, day);
    _off.clear();
  });

  Future<void> _pick() async {
    final d = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(dms(_day)));
    if (d != null && mounted) _go(dstr(d.millisecondsSinceEpoch));
  }

  void _save() {
    final chosen = [
      for (final (i, it) in _items.indexed)
        if (!_off.contains(i)) it,
    ];
    if (cleanTemplateName(_name.text).isEmpty) {
      buzz();
      return app.showToast('Give the template a name');
    }
    if (app.addTemplate(_name.text, chosen)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final none = _off.length == _items.length;
    return _Pinned(
      cta: 'Save template',
      onTap: none ? null : _save,
      children: [
        const SheetHead('Save a day'),
        Row(
          children: [
            _IconBtn(
              icon: Icons.chevron_left_rounded,
              label: 'Previous day',
              onTap: () => _go(dstr(addDays(dms(_day), -1))),
            ),
            Expanded(
              child: Semantics(
                button: true,
                label: 'Day: ${dueLabel(_day, nowMs())}. Pick another',
                excludeSemantics: true,
                child: Pressable(
                  onTap: _pick,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: kMinTap),
                    child: Center(
                      heightFactor: 1,
                      child: Text(
                        dueLabel(_day, nowMs()),
                        textAlign: TextAlign.center,
                        style: Typo.body(color: pal.ink).strong,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _IconBtn(
              icon: Icons.chevron_right_rounded,
              label: 'Next day',
              onTap: () => _go(dstr(addDays(dms(_day), 1))),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SheetField(controller: _name, hint: 'Name, like Gym day', maxLength: kMaxTemplateName),
        const SizedBox(height: 6),
        if (_items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No events, tasks or spends on this day. Try another.',
              style: Typo.body(color: pal.label, height: kProseHeight),
            ),
          ),
        for (final (i, it) in _items.indexed)
          _ItemRow(
            key: ValueKey('day-item-$i'),
            item: it,
            on: !_off.contains(i),
            onTap: () => setState(() => _off.contains(i) ? _off.remove(i) : _off.add(i)),
          ),
      ],
    );
  }
}

class _TypeSheet extends StatefulWidget {
  const _TypeSheet();
  @override
  State<_TypeSheet> createState() => _TypeSheetState();
}

class _TypeSheetState extends State<_TypeSheet> {
  late final AppState app = context.read<AppState>();
  final _name = TextEditingController();
  final _lines = TextEditingController();

  @override
  void initState() {
    super.initState();
    _lines.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _lines.dispose();
    super.dispose();
  }

  void _save(List<TplItem> items) {
    if (cleanTemplateName(_name.text).isEmpty) {
      buzz();
      return app.showToast('Give the template a name');
    }
    if (app.addTemplate(_name.text, items)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final read = [
      for (final l in _lines.text.split('\n'))
        if (l.trim().isNotEmpty) (l.trim(), templateLine(l, app.s)),
    ];
    final items = [for (final (_, i) in read) ?i];
    return _Pinned(
      cta: 'Save template',
      onTap: items.isEmpty ? null : () => _save(items),
      children: [
        const SheetHead('New template'),
        SheetField(controller: _name, hint: 'Name, like Gym day', maxLength: kMaxTemplateName),
        const SizedBox(height: 8),
        SheetField(controller: _lines, hint: 'Gym 6-7pm\nLunch 1pm\nProtein 120', maxLines: 8),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'One item a line, written as in quick add. A time makes an event, an amount a spend, '
            'anything else a task. Start a line with task:, event: or spend: to choose.',
            style: Typo.caption(color: pal.label),
          ),
        ),
        const SizedBox(height: 6),
        for (final (text, item) in read)
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item == null ? text : _itemTitle(item), style: Typo.body(color: pal.ink).strong),
                  Text(
                    item == null ? 'Can’t read this line · it’s left out' : _itemDetail(app, item),
                    style: Typo.caption(color: pal.label),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
