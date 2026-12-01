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
import 'haptics.dart';
import 'lines.dart';
import 'money.dart';
import 'money_charts.dart';
import 'money_sections.dart';
import 'motion.dart';
import 'tasks.dart';
import 'theme.dart';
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
      pageBuilder: (_, _, _) => ChangeNotifierProvider.value(
        value: app,
        child: PalScope(pal: pal, child: child),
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
  child: Text(t, style: inter(13, FontWeight.w600, color: pal.label)),
);

Widget _fr(Pal pal, String label, Widget control, {String? hint}) => Container(
  padding: const EdgeInsets.symmetric(vertical: 12),
  decoration: BoxDecoration(
    border: Border(bottom: BorderSide(color: pal.panelRule)),
  ),
  child: Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: inter(16, FontWeight.w500, color: pal.rowLabel)),
            if (hint != null) Text(hint, style: inter(12, FontWeight.w500, height: 1.4, color: pal.label)),
          ],
        ),
      ),
      const SizedBox(width: 12),
      control,
    ],
  ),
);

class _Chip extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  const _Chip(this.text, this.onTap, {this.onClear});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Pressable(
          onTap: onTap,
          child: Container(
            constraints: BoxConstraints(
              minWidth: kMinTap,
              minHeight: kMinTap,
              maxWidth: MediaQuery.sizeOf(context).width * .5,
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(10)),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: inter(15, FontWeight.w500, color: pal.ink),
            ),
          ),
        ),
        if (onClear != null)
          Semantics(
            button: true,
            label: 'Clear',
            excludeSemantics: true,
            child: Pressable(
              onTap: onClear,
              child: SizedBox(
                width: kMinTap,
                height: kMinTap,
                child: Center(
                  child: Text('✕', style: TextStyle(fontSize: 14, color: pal.label)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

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
        Text(app.s.money.currency.trim(), style: cond(40, FontWeight.w800, color: pal.label)),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: ctl,
            autofocus: autofocus,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            style: cond(
              46,
              FontWeight.w800,
              color: pal.ink,
            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            cursorColor: kYellow,
            decoration: InputDecoration(
              hintText: '0',
              hintStyle: cond(46, FontWeight.w800, color: pal.placeholder),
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
    final app = context.watch<AppState>();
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
              child: Text(
                t.isSpend || t.income ? cat.emoji : (t.type == 'transfer' ? '⇄' : '•'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: inter(15, FontWeight.w600, color: pal.ink),
                  ),
                  Text(
                    '${monthDay(t.at)} ${DateTime.fromMillisecondsSinceEpoch(t.at).year != DateTime.now().year ? DateTime.fromMillisecondsSinceEpoch(t.at).year : ''}'
                        .trim(),
                    style: inter(12, FontWeight.w500, color: pal.label),
                  ),
                ],
              ),
            ),
            Text(
              t.type == 'adjust' ? app.cash(t.amount, sign: true) : '${plus ? '+' : ''}${app.cash(t.amount)}',
              style: cond(
                19,
                FontWeight.w800,
                color: plus ? pal.green : pal.ink,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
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
    final pal = Pal.of(context);
    final m = app.s.money;
    final dt = DateTime.fromMillisecondsSinceEpoch(_at);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(widget.title),
        _AmountField(_amt, autofocus: true),
        if (m.accounts.isNotEmpty)
          _fr(
            pal,
            widget.acctLabel,
            _Chip(_acctLabel(m, _acct), () async {
              final x = await _pickAcct(context, widget.acctLabel, _acct);
              if (x != null) setState(() => _acct = x);
            }),
          ),
        _fr(
          pal,
          'When',
          _Chip(dueLabel(dstr(_at), nowMs()), () async {
            final d = await pickDate(context, dt);
            if (d != null) {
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
