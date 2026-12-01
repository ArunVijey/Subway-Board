// The Money tab's section order, and CSV export and import.
part of 'money_pages.dart';

void openSectionsPage(BuildContext context) => _page(context, const SectionsPage());

class SectionsPage extends StatelessWidget {
  const SectionsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final pal = Pal.of(context);
    final pad = MediaQuery.paddingOf(context);
    final list = app.s.money.sections;
    final on = list.where((s) => s.on).length;
    return Scaffold(
      backgroundColor: pal.bg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 10 + pad.top, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHead(
                  title: 'Money tab',
                  sub: '$on OF ${list.length} SECTIONS SHOWN',
                  trailing: const CloseCircleBtn(),
                ),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: pal.panel,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                    ),
                    child: ReorderableListView.builder(
                      padding: EdgeInsets.fromLTRB(14, 8, 14, 28 + pad.bottom),
                      buildDefaultDragHandles: false,
                      itemCount: list.length,
                      onReorderStart: (_) => buzz(),
                      onReorderItem: app.moveSection,
                      header: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                        child: Text(
                          'Turn sections on or off, and drag the handle to change the order. The month and what’s left stay at the top.',
                          style: inter(13, FontWeight.w500, height: 1.45, color: pal.label),
                        ),
                      ),
                      proxyDecorator: (child, _, anim) => AnimatedBuilder(
                        animation: anim,
                        builder: (_, child) {
                          final t = Curves.easeOutCubic.transform(anim.value);
                          return Transform.scale(
                            scale: 1 + .03 * t,
                            child: Material(
                              color: Color.lerp(pal.panel, pal.field, t),
                              borderRadius: BorderRadius.circular(12),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: pal.shadow.withValues(alpha: .9 * t),
                                      blurRadius: 24,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: child,
                              ),
                            ),
                          );
                        },
                        child: child,
                      ),
                      itemBuilder: (context, i) {
                        final s = list[i];
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey(s.id),
                          index: i,
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              border: Border(bottom: BorderSide(color: pal.panelRule)),
                            ),
                            child: Row(
                              children: [
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Semantics(
                                    label: 'Drag to reorder ${kMoneySections[s.id]}',
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                                      child: Icon(Icons.drag_indicator, size: 24, color: pal.placeholder),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 200),
                                    opacity: s.on ? 1 : .45,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          kMoneySections[s.id]!.toUpperCase(),
                                          style: cond(21, FontWeight.w800, color: pal.ink),
                                        ),
                                        Text(
                                          kMoneySectionHints[s.id]!,
                                          style: inter(13, FontWeight.w500, color: pal.label),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                PillSwitch(value: s.on, onChanged: (v) => app.setSection(s.id, v)),
                              ],
                            ),
                          ),
                        );
                      },
                      footer: Padding(
                        padding: const EdgeInsets.only(top: 18),
                        child: SheetBtn(
                          'Reset to default',
                          onTap: () async {
                            final ok = await ask<bool>(
                              context,
                              'Reset the Money tab?',
                              'Shows every section in the original order.',
                              const [AskBtn('Reset', true)],
                            );
                            if (ok == true) app.resetSections();
                          },
                        ),
                      ),
                    ),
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

// ---------------------------------------------------------------------------
// CSV export

String _csv(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;

/// Every transaction as CSV (spreadsheets, or another money app).
String moneyCsv(Money m) {
  final b = StringBuffer(
    'Date,Time,Type,Title,Category,Account,To account,Amount,Currency,Tags,Note,Goal/loan,Trip/event\n',
  );
  final list = List.of(m.txns)..sort((a, b) => a.at.compareTo(b.at));
  for (final t in list) {
    final d = DateTime.fromMillisecondsSinceEpoch(t.at);
    final signed = switch (t.type) {
      'spend' || 'save' || 'lent' => -t.amount,
      'repay' => m.goalOf(t.goal)?.kind == 'borrowed' ? -t.amount : t.amount,
      _ => t.amount,
    };
    b.writeln(
      [
        dstr(t.at),
        '${pad(d.hour)}:${pad(d.minute)}',
        t.type,
        _csv(t.title),
        _csv(t.isSpend || t.income ? m.catOf(t.cat).name : ''),
        _csv(m.acctOf(t.acct)?.name ?? ''),
        _csv(m.acctOf(t.to)?.name ?? ''),
        (signed / 100).toStringAsFixed(2),
        _csv(m.currency.trim()),
        _csv(t.tags.join(' ')),
        _csv(t.note),
        _csv(m.goalOf(t.goal)?.name ?? ''),
        _csv(m.planOf(t.plan)?.name ?? ''),
      ].join(','),
    );
  }
  return b.toString();
}

// ---------------------------------------------------------------------------
// CSV import

/// Picks a CSV file and opens the column-matching sheet.
Future<void> openCsvImport(BuildContext context) async {
  final app = context.read<AppState>();
  final files = await FilePicker.pickFiles();
  if (files.isEmpty || !context.mounted) return;
  final f = files.first;
  final text = utf8.decode(await f.readAsBytes(), allowMalformed: true);
  final rows = parseCsv(text);
  if (rows.length < 2) {
    app.showToast("That file doesn't have any rows to import");
    return;
  }
  if (!context.mounted) return;
  await _sheet(context, _CsvSheet(name: f.name, rows: rows));
}

class _CsvSheet extends StatefulWidget {
  final String name;
  final List<List<String>> rows;
  const _CsvSheet({required this.name, required this.rows});
  @override
  State<_CsvSheet> createState() => _CsvSheetState();
}

class _CsvSheetState extends State<_CsvSheet> {
  late final AppState app = context.read<AppState>();
  late final List<String> header = widget.rows.first;
  late final List<List<String>> body = widget.rows.skip(1).toList();
  late final CsvMap map = guessMap(header);
  String _fmt = 'auto';
  bool _positive = false, _reviewed = false, _createCats = true;
  late String _acct = app.s.money.newAcct;

  @override
  void initState() {
    super.initState();
    // Most of the file's amounts positive and no debit/credit split: spending is probably positive.
    if (map.amount >= 0 && map.debit < 0 && map.credit < 0 && map.type < 0) {
      final vals = [
        for (final r in body.take(200))
          if (map.amount < r.length) parseSigned(r[map.amount]),
      ].whereType<int>();
      _positive = vals.isNotEmpty && vals.where((v) => v > 0).length > vals.length * .8;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final m = app.s.money;
    final r = map.usable
        ? buildCsvImport(
            body,
            map,
            m,
            dateFormat: _fmt,
            expensesPositive: _positive,
            acct: _acct,
            reviewed: _reviewed,
            createCats: _createCats,
          )
        : null;
    String col(int i) => i < 0 ? 'None' : (header[i].isEmpty ? 'Column ${i + 1}' : header[i]);
    final sample = r == null ? <Txn>[] : r.txns.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Import CSV'),
        Text('${widget.name} · ${body.length} rows', style: inter(14, FontWeight.w600, color: pal.label)),
        _label(pal, 'MATCH COLUMNS'),
        for (final e in CsvMap.fields.entries)
          if (e.key != 'time' || map.time >= 0 || header.length > 4)
            _fr(
              pal,
              e.value,
              _Chip(col(map[e.key]), () async {
                final x = await pickOption<int>(context, e.value, [
                  (-1, 'None'),
                  for (var i = 0; i < header.length; i++) (i, col(i)),
                ], map[e.key]);
                if (x != null) setState(() => map[e.key] = x);
              }),
            ),
        _fr(
          pal,
          'Date format',
          _Chip(_fmt == 'auto' ? 'Detect' : _fmt, () async {
            final x = await pickOption<String>(context, 'Date format', [
              for (final f in kDateFormats) (f, f == 'auto' ? 'Detect automatically' : f),
            ], _fmt);
            if (x != null) setState(() => _fmt = x);
          }),
        ),
        _label(pal, 'OPTIONS'),
        if (m.accounts.isNotEmpty)
          _fr(
            pal,
            'Import into',
            _Chip(_acctLabel(m, _acct), () async {
              final x = await _pickAcct(context, 'Import into', _acct);
              if (x != null) setState(() => _acct = x);
            }),
            hint: 'Rows that name one of your accounts go there instead',
          ),
        _fr(
          pal,
          'Spending is positive',
          PillSwitch(value: _positive, onChanged: (v) => setState(() => _positive = v)),
          hint: 'Turn on if purchases show as 45.00 instead of −45.00',
        ),
        _fr(
          pal,
          'Create missing categories',
          PillSwitch(value: _createCats, onChanged: (v) => setState(() => _createCats = v)),
          hint: 'Otherwise they’re sorted by keyword',
        ),
        _fr(
          pal,
          'Mark as reviewed',
          PillSwitch(value: _reviewed, onChanged: (v) => setState(() => _reviewed = v)),
          hint: 'Off: they wait in To Review',
        ),
        const SizedBox(height: 14),
        if (r == null)
          Text(
            'Pick at least a date column and an amount (or money in / out) column.',
            style: inter(14, FontWeight.w600, height: 1.45, color: pal.red),
          )
        else ...[
          Text(
            [
              '${r.txns.length} ready to import',
              if (r.dupes > 0) '${r.dupes} already here (skipped)',
              if (r.skipped > 0) "${r.skipped} couldn't be read",
              if (r.newCats.isNotEmpty) '${r.newCats.length} new categor${r.newCats.length == 1 ? 'y' : 'ies'}',
            ].join(' · '),
            style: inter(14, FontWeight.w700, height: 1.45, color: pal.ink),
          ),
          for (final t in sample)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${monthDay(t.at)} ${DateTime.fromMillisecondsSinceEpoch(t.at).year} · ${t.title.isEmpty ? '(no title)' : t.title} · ${t.type == 'income' || t.type == 'refund' ? '+' : ''}${app.cash(t.amount)} · ${m.catOf(t.cat).name == 'Other' ? ([...m.cats, ...r.newCats].where((c) => c.id == t.cat).firstOrNull?.name ?? 'Other') : m.catOf(t.cat).name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(13, FontWeight.w500, color: pal.label),
              ),
            ),
        ],
        SheetBtn(
          r == null || r.txns.isEmpty ? 'Nothing to import' : 'Import ${r.txns.length}',
          kind: BtnKind.yellow,
          onTap: r == null || r.txns.isEmpty
              ? null
              : () {
                  Navigator.pop(context);
                  app.importCsv(r.txns, r.newCats);
                },
        ),
      ],
    );
  }
}
