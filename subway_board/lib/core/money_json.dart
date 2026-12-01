// Reading money back from saved data, backups and imports.
part of 'money.dart';

final _hex = RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false);
final _monthKey = RegExp(r'^\d{4}-\d{2}$');

String _color(Map<Object?, Object?> m, String key, String fallback) => switch (m[key]) {
  final String v when _hex.hasMatch(v) => v,
  _ => fallback,
};

/// Saved money read back into [Money], one part at a time. Records without
/// an id (or a name, a start, a date) are dropped and noted; see [readReported].
Money moneyFromJson(Object? raw) {
  if (raw is! Map) return Money();
  final cats = within('cats', () => _readCats(raw.list('cats')));
  // Saved before income categories existed: add the defaults after the spending ones.
  if (cats.isNotEmpty && !cats.any((c) => c.income)) {
    cats.addAll(defaultIncomeCats().where((d) => !cats.any((c) => c.id == d.id)));
  }

  final m = Money(
    currency: switch (raw['currency']) {
      final String v when v.isNotEmpty => v,
      _ => null,
    },
    budget: (raw.integer('budget') ?? 0).clamp(0, 1 << 50),
    cats: cats.isEmpty ? null : cats,
    defaultAcct: raw.str('defaultAcct') ?? '',
  );
  m.accounts.addAll(within('accounts', () => readAll(raw.list('accounts'), _account, dropped: 'accounts with no id')));
  m.goals.addAll(within('goals', () => readAll(raw.list('goals'), _goal, dropped: 'goals with no id')));
  m.plans.addAll(within('plans', () => readAll(raw.list('plans'), _plan, dropped: 'budgets with no id or start')));
  within('limits', () => _readLimits(raw.obj('limits'), m.limits));
  if (raw['sections'] is List) m.sections = within('sections', () => _readSections(raw.maps('sections')));

  final catIds = m.cats.map((c) => c.id).toSet(), acctIds = m.accounts.map((a) => a.id).toSet();
  m.txns.addAll(
    within(
      'txns',
      () => readAll(
        raw.list('txns'),
        (t) => txnFromJson(t, m, catIds: catIds, acctIds: acctIds),
        dropped: 'transactions with no date or amount',
      ),
    ),
  );
  return m;
}

/// Categories with an id and a name; the rest are dropped (and noted).
List<MCat> _readCats(List<Object?> raw) => readAll(raw, (c) {
  if (c is! Map) return null;
  if (c case {'id': final String id, 'name': final String name}) {
    return MCat(
      id: id,
      name: clip(name, 24),
      emoji: c.text('emoji', '•'),
      color: _color(c, 'color', '#71717a'),
      kw: c.str('kw') ?? '',
      budget: (c.integer('budget') ?? 0).clamp(0, 1 << 50),
      rollover: c.flag('rollover') == true,
      rollFrom: switch (c['rollFrom']) {
        final String v when _monthKey.hasMatch(v) => v,
        _ => '',
      },
      excluded: c.flag('excluded') == true,
      income: c.flag('income') == true,
      archived: c.flag('archived') == true,
    );
  }
  return null;
}, dropped: 'categories with no id or name');

Account? _account(Object? a) {
  if (a is! Map) return null;
  if (a['id'] case final String id) {
    return Account(
      id: id,
      name: clip(a.text('name', 'Account'), 28),
      type: a.oneOf('type', kAcctTypes.keys, 'other'),
      color: _color(a, 'color', '#1d6cf2'),
      opening: a.integer('opening') ?? 0,
      archived: a.flag('archived') == true,
      created: a.integer('created'),
    );
  }
  return null;
}

Goal? _goal(Object? g) {
  if (g is! Map) return null;
  if (g['id'] case final String id) {
    return Goal(
      id: id,
      name: clip(g.text('name', 'Goal'), 32),
      emoji: g.text('emoji', '🎯'),
      color: _color(g, 'color', '#22c55e'),
      kind: g.oneOf('kind', const ['save', 'lent', 'borrowed'], 'save'),
      target: (g.integer('target') ?? 0).abs(),
      offset: g.integer('offset') ?? 0,
      end: g.integer('end') ?? 0,
      start: g.integer('start'),
      longTerm: g.flag('longTerm') == true,
      archived: g.flag('archived') == true,
    );
  }
  return null;
}

Plan? _plan(Object? p) {
  if (p is! Map) return null;
  if ((p['id'], p.integer('start')) case (final String id, final int start)) {
    return Plan(
      id: id,
      name: clip(p.text('name', 'Budget'), 32),
      emoji: p.text('emoji', '🧳'),
      color: _color(p, 'color', '#1d6cf2'),
      period: p.oneOf('period', const ['custom', 'daily', 'weekly', 'monthly', 'yearly'], 'custom'),
      mode: p['mode'] == 'all' ? 'all' : 'added',
      amount: (p.integer('amount') ?? 0).abs(),
      start: start,
      end: p.integer('end') ?? 0,
      cats: p.strs('cats'),
      accts: p.strs('accts'),
      pinned: p.flag('pinned') == true,
      archived: p.flag('archived') == true,
    );
  }
  return null;
}

/// Per-month category limits: {month: {category: amount}}.
void _readLimits(Map<Object?, Object?>? raw, Map<String, Map<String, int>> into) {
  raw?.forEach((k, v) {
    if (k is! String || v is! Map) return;
    into[k] = {
      for (final MapEntry(:key, :value) in v.entries)
        if ((key, toNum(value)) case (final String cat, final num n)) cat: n.round().abs(),
    };
  });
}

/// The Money tab's sections in the saved order; ones added in a later
/// version join at their default spot.
List<MoneySection> _readSections(Iterable<Map<Object?, Object?>> raw) {
  final seen = <String>{};
  final list = <MoneySection>[
    for (final s in raw)
      if (s['id'] case final String id when kMoneySections.containsKey(id) && seen.add(id))
        MoneySection(id, s['on'] != false),
  ];
  for (final id in kMoneySections.keys) {
    if (seen.contains(id)) continue;
    final after = kMoneySections.keys.takeWhile((k) => k != id).lastWhere(seen.contains, orElse: () => '');
    final at = after.isEmpty ? 0 : list.indexWhere((s) => s.id == after) + 1;
    list.insert(at, MoneySection(id, true));
    seen.add(id);
  }
  return list;
}

/// One saved transaction, checked against [m]'s categories and accounts.
/// [catIds] and [acctIds] are those ids, when the caller has them already.
Txn? txnFromJson(Object? t, Money m, {Set<String>? catIds, Set<String>? acctIds}) {
  if (t is! Map) return null;
  final at = t.number('at'), amt = t.number('amount');
  if (at == null || amt == null) return null;
  final ids = catIds ?? m.cats.map((c) => c.id).toSet();
  acctIds ??= m.accounts.map((a) => a.id).toSet();
  final type = t.flag('income') == true ? 'income' : t.oneOf('type', kTxnTypes, 'spend');
  return Txn(
    id: t['id']?.toString() ?? uid(),
    title: t.str('title') ?? '',
    cat: t.oneOf('cat', ids, type == 'income' ? m.fallbackIncome : m.fallbackCat),
    note: t.str('note') ?? '',
    at: at.round(),
    amount: type == 'adjust' ? amt.round() : amt.round().abs(),
    type: type,
    acct: t.oneOf('acct', acctIds, ''),
    to: t.oneOf('to', acctIds, ''),
    tags: t.strs('tags'),
    review: t.flag('review') == true,
    excluded: t.flag('excluded') == true,
    goal: t.str('goal') ?? '',
    plan: t.str('plan') ?? '',
    task: t.str('task'),
    src: t.str('src') ?? '',
  );
}
