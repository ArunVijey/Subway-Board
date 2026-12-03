// Picking a money category: the strip in quick add, the grid sheet, and the order they show in.
part of 'pickers.dart';

/// A round category tile: emoji on its colour, the name underneath. Selected
/// tiles fill with the colour and get a ring; [tag] sits on top ("LAST TIME").
class CatTile extends StatelessWidget {
  final MCat c;
  final bool selected;
  final String? tag;
  final double size;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const CatTile(
    this.c, {
    super.key,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.tag,
    this.size = 50,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final col = hexColor(c.color);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: selected,
      label: c.name,
      // The hold, for TalkBack too (excludeSemantics hides the detector's).
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : 'edit',
      excludeSemantics: true,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Pressable(
          scale: .9,
          onTap: onTap,
          child: SizedBox(
            width: size + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(3),
                      child: AnimatedContainer(
                        duration: reduce ? Duration.zero : Motion.snappyDur,
                        curve: Motion.snappy,
                        width: size,
                        height: size,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected
                              ? col
                              : Color.alphaBlend(col.withValues(alpha: pal.light ? .28 : .24), pal.field),
                          boxShadow: selected
                              ? [
                                  BoxShadow(color: pal.panel, spreadRadius: 2.5),
                                  BoxShadow(color: col, spreadRadius: 4.5),
                                ]
                              : null,
                        ),
                        child: Text(c.glyph, style: TextStyle(fontSize: size * .44)), // type-scale: sized to the tile
                      ),
                    ),
                    if (tag != null)
                      Positioned(
                        top: -6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: pal.accent, borderRadius: BorderRadius.circular(4)),
                          child: Text(tag!, style: Typo.tag(color: pal.onAccent)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Typo.caption(color: selected ? pal.ink : pal.rowLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The dashed "More / New" tile at the end of a strip or grid.
class _MoreTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  const _MoreTile(this.label, this.icon, {required this.onTap});
  static const double size = 50;
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        scale: .9,
        onTap: onTap,
        child: SizedBox(
          width: size + 14,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(3),
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: pal.label.withValues(alpha: .7), width: 1.5),
                  ),
                  child: Icon(icon, size: size * .42, color: pal.label),
                ),
              ),
              const SizedBox(height: 3),
              Text(label, maxLines: 1, style: Typo.caption(color: pal.label).strong),
            ],
          ),
        ),
      ),
    );
  }
}

/// The categories in the order a strip shows them: recent ones, then the rest
/// as arranged in settings. The order stays put while you tap around; the
/// pick only moves to the front when it would otherwise be off-screen.
List<MCat> stripOrder(Money m, {required bool income, required String selected, List<String> recent = const []}) {
  final live = [
    for (final c in m.cats)
      if (c.income == income && (!c.archived || c.id == selected)) c,
  ];
  final byId = {for (final c in live) c.id: c};
  final out = <MCat>[];
  void add(String id) {
    final c = byId[id];
    if (c != null && !out.contains(c)) out.add(c);
  }

  for (final id in recent) {
    add(id);
  }
  for (final c in live) {
    add(c.id);
  }
  final i = out.indexWhere((c) => c.id == selected);
  if (i >= 4) out.insert(0, out.removeAt(i));
  return out;
}

/// A sideways strip of category tiles with "All" at the end.
class CatStrip extends StatelessWidget {
  final List<MCat> cats;
  final String selected;
  final String? tag;
  final ValueChanged<String> onPick;
  final VoidCallback onAll;
  const CatStrip({
    super.key,
    required this.cats,
    required this.selected,
    required this.onPick,
    required this.onAll,
    this.tag,
  });

  @override
  Widget build(BuildContext context) {
    final labelH = MediaQuery.textScalerOf(context).scale(11.5) * 1.4;
    return SizedBox(
      height: (68 + labelH).ceilToDouble(),
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(top: 7),
        children: [
          for (final c in cats) ...[
            CatTile(
              c,
              key: ValueKey(c.id),
              selected: c.id == selected,
              tag: c.id == selected ? tag : null,
              onTap: () => onPick(c.id),
            ),
            const SizedBox(width: 4),
          ],
          _MoreTile('All', Icons.grid_view_rounded, onTap: onAll),
        ],
      ),
    );
  }
}

/// The full category picker: search, recent, then everything in a grid.
/// Hold a tile to edit it (keywords too); "+ New" makes one. Returns the id.
Future<String?> pickMoneyCat(
  BuildContext context, {
  required bool income,
  required String current,
  List<String> recent = const [],
}) {
  final app = context.read<AppState>();
  return showSheet<String>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _CatPicker(income: income, current: current, recent: recent),
    ),
  );
}

class _CatPicker extends StatefulWidget {
  final bool income;
  final String current;
  final List<String> recent;
  const _CatPicker({required this.income, required this.current, required this.recent});
  @override
  State<_CatPicker> createState() => _CatPickerState();
}

class _CatPickerState extends State<_CatPicker> {
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    _q.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Widget _grid(List<Widget> tiles) => LayoutBuilder(
    builder: (context, box) {
      const cols = 4;
      final w = box.maxWidth / cols;
      return Wrap(
        runSpacing: 12,
        children: [
          for (final t in tiles)
            SizedBox(
              width: w,
              child: Center(child: t),
            ),
        ],
      );
    },
  );

  Widget _label(String text) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 10),
      child: Text(text, style: Typo.tag(color: pal.label)),
    );
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, int>((a) => a.dataRev);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final canEdit = app.relay == null;
    final q = _q.text.trim().toLowerCase();
    final all = [
      for (final c in m.cats)
        if (c.income == widget.income && (!c.archived || c.id == widget.current)) c,
    ];
    bool hit(MCat c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.kw.toLowerCase().contains(q);
    final shown = all.where(hit).toList();
    final recent = q.isNotEmpty ? <MCat>[] : [for (final id in widget.recent.take(4)) ...all.where((c) => c.id == id)];

    Widget tile(MCat c) => CatTile(
      c,
      selected: c.id == widget.current,
      onTap: () {
        tick();
        Navigator.pop(context, c.id);
      },
      onLongPress: canEdit
          ? () {
              buzz();
              openCatSheet(context, c);
            }
          : null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(widget.income ? 'Income category' : 'Category'),
        TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          style: Typo.body(color: pal.ink),
          cursorColor: pal.accent,
          decoration: InputDecoration(
            hintText: 'Search categories',
            hintStyle: Typo.body(color: pal.placeholder),
            prefixIcon: Icon(Icons.search, size: 20, color: pal.label),
            isDense: true,
            filled: true,
            fillColor: pal.field,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        if (recent.isNotEmpty) ...[
          _label('RECENT'),
          _grid([for (final c in recent) tile(c)]),
        ],
        _label(q.isNotEmpty ? 'MATCHES' : (canEdit ? 'ALL · HOLD ONE TO EDIT' : 'ALL')),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Nothing called “${_q.text.trim()}”.', style: Typo.body(color: pal.label)),
          ),
        _grid([
          for (final c in shown) tile(c),
          if (canEdit)
            _MoreTile(
              'New',
              Icons.add,
              onTap: () async {
                final id = await openCatSheet(context, null, income: widget.income, name: _q.text.trim());
                if (id != null && context.mounted) Navigator.pop(context, id);
              },
            ),
        ]),
        const SizedBox(height: 8),
      ],
    );
  }
}
