// Money sheets and pages: accounts, savings goals, loans, trip/event budgets,
// the searchable transaction list, and the page that orders the Money tab.
// The pages live in the part files below; this file holds what they share.
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/csv_import.dart';
import '../core/ledger.dart';
import '../core/money.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import 'form_rows.dart';
import 'haptics.dart';
import 'lines.dart';
import 'money.dart';
import 'money_charts.dart';
import 'money_sections.dart';
import 'motion.dart';
import 'tasks.dart';
import 'theme.dart';
import 'toast.dart';
import 'widgets.dart';

part 'money_accounts.dart';
part 'money_data.dart';
part 'money_goals.dart';
part 'money_plans.dart';
part 'money_txn_list.dart';

// ---------------------------------------------------------------------------
// Shared pieces

Future<void> _sheet(BuildContext context, Widget child) {
  final app = context.read<AppState>();
  return showSheet<void>(context, (_) => ChangeNotifierProvider.value(value: app, child: child));
}

void _page(BuildContext context, Widget child) {
  final app = context.read<AppState>();
  final pal = Pal.of(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: Motion.smoothDur,
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => BackScrub(
        child: ChangeNotifierProvider.value(
          value: app,
          child: PalScope(pal: pal, child: withToasts(child)),
        ),
      ),
      transitionsBuilder: (_, anim, _, child) => SlideTransition(
        position: Tween(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Motion.smooth, reverseCurve: Curves.easeInCubic)),
        child: child,
      ),
    ),
  );
}

Widget _label(Pal pal, String t) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 6),
  child: Text(t, style: Typo.meta(color: pal.label).strong),
);

/// A labelled row whose control takes only the room it needs.
Widget _fr(String label, Widget control, {String? hint}) => FormRow(label, control, hint: hint, controlFlex: null);

class _Colors extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _Colors(this.value, this.onChanged);
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final x in kPaletteMoney)
          Semantics(
            button: true,
            selected: x == value,
            label: 'Color $x',
            child: Pressable(
              onTap: () => onChanged(x),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: hexColor(x),
                  shape: BoxShape.circle,
                  border: Border.all(color: x == value ? pal.text : Colors.transparent, width: 3),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Name + emoji fields side by side.
Widget _nameEmoji(
  Pal pal,
  TextEditingController name,
  TextEditingController emoji, {
  String nameLabel = 'Name',
  String? hint,
}) => Row(
  crossAxisAlignment: CrossAxisAlignment.end,
  children: [
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(pal, nameLabel),
          SheetField(controller: name, hint: hint, maxLength: 32),
        ],
      ),
    ),
    const SizedBox(width: 12),
    SizedBox(
      width: 76,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _label(pal, 'Emoji'),
          SheetField(controller: emoji, maxLength: 8, center: true),
        ],
      ),
    ),
  ],
);

/// Big amount field with the currency in front.
class _AmountField extends StatelessWidget {
  final TextEditingController ctl;
  final bool autofocus;
  const _AmountField(this.ctl, {this.autofocus = false});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(app.s.money.currency.trim(), style: Typo.display(color: pal.label)),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: ctl,
            autofocus: autofocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            style: Typo.display(color: pal.ink),
            cursorColor: pal.accent,
            decoration: InputDecoration(
              hintText: '0',
              hintStyle: Typo.display(color: pal.placeholder),
              border: InputBorder.none,
              isDense: true,
            ),
          ),
        ),
      ],
    );
  }
}

/// "−1,200" / "1200" → signed minor units.
int? _signed(String s) {
  final t = s.trim();
  final neg = t.startsWith('-') || t.startsWith('−');
  final v = parseAmount(neg ? t.substring(1) : t);
  return v == null ? null : (neg ? -v : v);
}

Future<String?> _pickAcct(BuildContext context, String title, String current, {String none = 'No account'}) {
  final m = context.read<AppState>().s.money;
  return pickOption<String>(context, title, [
    for (final a in m.accounts)
      if (!a.archived || a.id == current) (a.id, '${kAcctEmoji[a.type]}  ${a.name}'),
    ('', none),
  ], current);
}

String _acctLabel(Money m, String id, {String none = 'No account'}) {
  final a = m.acctOf(id);
  return a == null ? none : '${kAcctEmoji[a.type]}  ${a.name}';
}

/// One line per entry inside a sheet.
class _MiniTxn extends StatelessWidget {
  final Txn t;
  const _MiniTxn(this.t);
  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.clockRev, a.use24h));
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final m = app.s.money;
    final cat = m.catOf(t.cat);
    final plus =
        t.type == 'income' ||
        t.type == 'refund' ||
        t.type == 'unsave' ||
        t.type == 'borrowed' ||
        (t.type == 'repay' && m.goalOf(t.goal)?.kind == 'lent');
    final label = t.title.isNotEmpty
        ? t.title
        : switch (t.type) {
            'save' => 'Added',
            'unsave' => 'Taken out',
            'lent' => 'Lent',
            'borrowed' => 'Borrowed',
            'repay' => 'Repayment',
            'transfer' => 'Transfer',
            'adjust' => 'Balance update',
            _ => cat.name,
          };
    return Pressable(
      scale: .98,
      onTap: () => openTxnSheet(context, t),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: pal.panelRule)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(t.isSpend || t.income ? cat.glyph : (t.type == 'transfer' ? '⇄' : '•'), style: Typo.body()),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Typo.body(color: pal.ink).strong,
                  ),
                  Text(
                    '${monthDay(t.at)} ${DateTime.fromMillisecondsSinceEpoch(t.at).year != DateTime.now().year ? DateTime.fromMillisecondsSinceEpoch(t.at).year : ''}'
                        .trim(),
                    style: Typo.caption(color: pal.label),
                  ),
                ],
              ),
            ),
            Text(
              t.type == 'adjust' ? app.cash(t.amount, sign: true) : '${plus ? '+' : ''}${app.cash(t.amount)}',
              style: Typo.heading(color: plus ? pal.green : pal.ink).num.heavy,
            ),
          ],
        ),
      ),
    );
  }
}

/// Amount (+ account, date, note) for goal and loan moves. Null on cancel.
Future<(int, String, int, String)?> _askAmount(
  BuildContext context, {
  required String title,
  required String cta,
  String acct = '',
  String acctLabel = 'Account',
  String hint = 'Note',
}) {
  final app = context.read<AppState>();
  return showSheet<(int, String, int, String)>(
    context,
    (_) => ChangeNotifierProvider.value(
      value: app,
      child: _AmountSheet(title: title, cta: cta, acct: acct, acctLabel: acctLabel, hint: hint),
    ),
  );
}

class _AmountSheet extends StatefulWidget {
  final String title, cta, acct, acctLabel, hint;
  const _AmountSheet({
    required this.title,
    required this.cta,
    required this.acct,
    required this.acctLabel,
    required this.hint,
  });
  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final AppState app = context.read<AppState>();
  final _amt = TextEditingController(), _note = TextEditingController();
  late String _acct = widget.acct;
  int _at = nowMs();

  @override
  void dispose() {
    _amt.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = app.s.money;
    final dt = DateTime.fromMillisecondsSinceEpoch(_at);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(widget.title),
        _AmountField(_amt, autofocus: true),
        if (m.accounts.isNotEmpty)
          _fr(
            widget.acctLabel,
            FormChip(_acctLabel(m, _acct), () async {
              final x = await _pickAcct(context, widget.acctLabel, _acct);
              if (x != null && mounted) setState(() => _acct = x);
            }),
          ),
        _fr(
          'When',
          FormChip(dueLabel(dstr(_at), nowMs()), () async {
            final d = await pickDate(context, dt);
            if (d != null && mounted) {
              setState(() => _at = DateTime(d.year, d.month, d.day, dt.hour, dt.minute).millisecondsSinceEpoch);
            }
          }),
        ),
        const SizedBox(height: 10),
        SheetField(controller: _note, hint: widget.hint),
        SheetBtn(
          widget.cta,
          kind: BtnKind.yellow,
          onTap: () {
            final v = parseAmount(_amt.text);
            if (v == null || v <= 0) {
              app.showToast('Enter an amount');
              return;
            }
            Navigator.pop(context, (v, _acct, _at, _note.text.trim()));
          },
        ),
      ],
    );
  }
}
