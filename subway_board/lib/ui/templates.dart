// Templates, opened from quick add's empty line: the list (tap one to use it,
// ⋮ to rename or delete), and the sheet that drops one on a day. Making a new
// one is in templates_new.dart.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/tasks.dart';
import '../core/templates.dart';
import '../core/util.dart';
import 'haptics.dart';
import 'lines.dart' show SheetField;
import 'motion.dart';
import 'pickers.dart';
import 'theme.dart';
import 'widgets.dart';

part 'templates_new.dart';

/// What was chosen on the list.
enum _Act { use, rename, delete, day, type }

/// Opens Templates and whatever is chosen there. [context] must outlive the
/// sheets (the navigator's, not quick add's own).
Future<void> openTemplates(BuildContext context) async {
  final app = context.read<AppState>();
  Future<T?> show<T>(Widget child, {bool scrolls = true}) => showSheet<T>(
    context,
    (_) => ChangeNotifierProvider.value(value: app, child: child),
    scrolls: scrolls,
  );
  while (context.mounted) {
    final pick = await show<(_Act, Template?)>(const _TemplateList());
    if (pick == null || !context.mounted) return;
    final (act, t) = pick;
    switch (act) {
      case _Act.use:
        await show<void>(_ApplySheet(t!), scrolls: false);
        return;
      case _Act.day:
        await show<void>(const _SaveDaySheet(), scrolls: false);
        return;
      case _Act.type:
        await show<void>(const _TypeSheet(), scrolls: false);
        return;
      case _Act.rename:
        final name = await show<String>(_RenameSheet(t!.name));
        if (name != null) app.renameTemplate(t.id, name);
      case _Act.delete:
        // The sheets close, so the UNDO is in reach.
        app.deleteTemplate(t!.id);
        return;
    }
  }
}

/// "Templates" at the end of quick add's line while it's empty.
class TemplatesChip extends StatelessWidget {
  final VoidCallback onTap;
  const TemplatesChip({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      container: true,
      button: true,
      label: 'Templates: add a saved set of items',
      excludeSemantics: true,
      child: Pressable(
        scale: .92,
        onTap: () {
          tick();
          onTap();
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap, maxWidth: 150),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bookmarks_outlined, size: 15, color: pal.ink),
                    const SizedBox(width: 5),
                    Text('Templates', style: Typo.meta(color: pal.ink).strong),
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

class _TemplateList extends StatelessWidget {
  const _TemplateList();

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final list = context.watch<AppState>().templates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Templates'),
        if (list.isEmpty)
          Text(
            'A template is a set of events, tasks and spends you can drop on any day, like a gym day. '
            'Save one from a day you’ve already planned, or type one.',
            style: Typo.body(color: pal.label, height: kProseHeight),
          ),
        for (final t in list) _TemplateRow(t, key: ValueKey('template-${t.id}')),
        const SizedBox(height: 8),
        SheetBtn('Save a day as a template', onTap: () => Navigator.pop(context, (_Act.day, null))),
        SheetBtn('Type a new template', onTap: () => Navigator.pop(context, (_Act.type, null))),
      ],
    );
  }
}

class _TemplateRow extends StatelessWidget {
  final Template t;
  const _TemplateRow(this.t, {super.key});

  Future<void> _more(BuildContext context) async {
    final act = await pickOption<_Act?>(context, t.name, const [
      (_Act.rename, 'Rename'),
      (_Act.delete, 'Delete'),
    ], null);
    if (act != null && context.mounted) Navigator.pop(context, (act, t));
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final n = t.items.length;
    final count = '$n ${n == 1 ? 'item' : 'items'}';
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.panelRule)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              label: 'Use ${t.name}, $count',
              excludeSemantics: true,
              child: InkWell(
                onTap: tapped(() => Navigator.pop(context, (_Act.use, t))),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.name, style: Typo.body(color: pal.ink).strong),
                      Text(count, style: Typo.caption(color: pal.label)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _IconBtn(icon: Icons.more_vert_rounded, label: 'Rename or delete ${t.name}', onTap: () => _more(context)),
        ],
      ),
    );
  }
}

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    excludeSemantics: true,
    child: Pressable(
      scale: .85,
      onTap: () {
        tick();
        onTap();
      },
      child: SizedBox(
        width: kMinTap,
        height: kMinTap,
        child: Icon(icon, size: 22, color: Pal.of(context).ink),
      ),
    ),
  );
}

class _RenameSheet extends StatefulWidget {
  final String name;
  const _RenameSheet(this.name);
  @override
  State<_RenameSheet> createState() => _RenameSheetState();
}

class _RenameSheetState extends State<_RenameSheet> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SheetHead('Rename template'),
      SheetField(controller: _name, hint: 'Name', maxLength: kMaxTemplateName),
      SheetBtn(
        'Save',
        kind: BtnKind.yellow,
        onTap: () {
          if (cleanTemplateName(_name.text).isEmpty) return buzz();
          Navigator.pop(context, _name.text);
        },
      ),
    ],
  );
}

// ---------- the items, with a tick box each ----------

/// Amounts hide with net worth and with Today's masked money.
String _amount(AppState app, int minor) =>
    app.s.settings.hideNet || app.todayAmountsHidden ? app.maskedCash : app.cash(minor);

/// What one item is, in a line: "Event · 6 PM to 7 PM · Health".
String _itemDetail(AppState app, TplItem i) {
  final line = app.lineOf(templateLineId(i, app.s)).name;
  String clock(int min) => minLabel(min % 1440, use24h: app.use24h);
  final bill = i.amount > 0 ? '${_amount(app, i.amount)} when done' : null;
  switch (i.kind) {
    case TplKind.event:
      final t = i.time;
      final when = t == null
          ? (i.days == 1 ? 'All day' : 'All day, ${i.days} days')
          : '${clock(t)} to ${clock(t + i.dur)}${t + i.dur > 1440 ? ' next day' : ''}';
      return ['Event', when, line, if (i.todo) 'with to-do', ?bill].join(' · ');
    case TplKind.task:
      return ['Task', if (i.time case final t?) clock(t), line, ?bill].join(' · ');
    case TplKind.spend:
      final m = app.s.money;
      final cat = templateCatId(i, m, (title) => app.titleMemory().guess(title).cat);
      final acct = m.acctOf(i.acct);
      return [
        'Spend',
        _amount(app, i.amount),
        m.catOf(cat).name,
        if (acct != null && !acct.archived) acct.name,
      ].join(' · ');
  }
}

String _itemTitle(TplItem i) => i.title.isEmpty ? 'Spend' : i.title;

class _ItemRow extends StatelessWidget {
  final TplItem item;
  final bool on;
  final VoidCallback onTap;
  const _ItemRow({super.key, required this.item, required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final detail = _itemDetail(context.read<AppState>(), item);
    return Semantics(
      container: true,
      checked: on,
      label: '${_itemTitle(item)}, $detail',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: tapped(onTap),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: kMinTap),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Icon(
                  on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  size: 24,
                  color: on ? pal.accentInk : pal.label,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_itemTitle(item), style: Typo.body(color: on ? pal.ink : pal.label).strong),
                      Text(detail, style: Typo.caption(color: pal.label)),
                    ],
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

/// A sheet whose [children] scroll while its button stays pinned, as quick add's does.
class _Pinned extends StatelessWidget {
  final List<Widget> children;
  final String cta;
  final VoidCallback? onTap;
  const _Pinned({required this.children, required this.cta, required this.onTap});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Flexible(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
      SheetBtn(cta, kind: BtnKind.yellow, onTap: onTap),
    ],
  );
}

// ---------- using one ----------

class _ApplySheet extends StatefulWidget {
  final Template t;
  const _ApplySheet(this.t);
  @override
  State<_ApplySheet> createState() => _ApplySheetState();
}

class _ApplySheetState extends State<_ApplySheet> {
  String _day = todayStr();

  /// Ticked or unticked by hand; the rest follow the day.
  final _set = <int, bool>{};

  bool get _future => _day.compareTo(todayStr()) > 0;

  /// Everything starts ticked, except spends on a day that hasn't come yet:
  /// that money hasn't been spent.
  bool _on(int i) => _set[i] ?? !(_future && widget.t.items[i].kind == TplKind.spend);

  Future<void> _pick() async {
    final d = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(dms(_day)));
    if (d != null && mounted) setState(() => _day = dstr(d.millisecondsSinceEpoch));
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    final items = widget.t.items;
    final chosen = [
      for (final (i, it) in items.indexed)
        if (_on(i)) it,
    ];
    final n = chosen.length;
    return _Pinned(
      cta: n == 0 ? 'Nothing ticked' : 'Add $n ${n == 1 ? 'item' : 'items'}',
      onTap: n == 0
          ? null
          : () {
              Navigator.pop(context);
              app.applyTemplateItems(widget.t.name, chosen, _day);
            },
      children: [
        SheetHead(widget.t.name),
        DatePresets(value: _day, onPick: (d) => setState(() => _day = d), onMore: _pick),
        if (_future && items.any((i) => i.kind == TplKind.spend))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('That day hasn’t come yet, so spends start unticked.', style: Typo.caption(color: pal.label)),
          ),
        const SizedBox(height: 6),
        for (final (i, it) in items.indexed)
          _ItemRow(
            key: ValueKey('template-item-$i'),
            item: it,
            on: _on(i),
            onTap: () => setState(() => _set[i] = !_on(i)),
          ),
      ],
    );
  }
}
