// Reading money back from saved data, backups and imports.
part of 'money.dart';

final _hex = RegExp(r'^#[0-9a-f]{6}$', caseSensitive: false);
final _monthKey = RegExp(r'^\d{4}-\d{2}$');

String _color(Map<dynamic, dynamic> m, String key, String fallback) => switch (m[key]) {
  final String v when _hex.hasMatch(v) => v,
  _ => fallback,
};

Money moneyFromJson(Object? raw) {
  if (raw is! Map) return Money();
  final cats = <MCat>[
    for (final c in raw.maps('cats'))
      if (c case {'id': final String id, 'name': final String name})
        MCat(
          id: id,
          name: clip(name, 24),
          emoji: c.text('emoji', '•'),
          color: _color(c, 'color', '#71717a'),
          kw: c.str('kw') ?? '',
          budget: (c.integer('budget') ?? 0).clamp(0, 1 << 50),
          rollover: c['rollover'] == true,
          rollFrom: switch (c['rollFrom']) {
            final String v when _monthKey.hasMatch(v) => v,
            _ => '',
          },
          excluded: c['excluded'] == true,
          income: c['income'] == true,
          archived: c['archived'] == true,
        ),
  ];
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

  for (final a in raw.maps('accounts')) {
    if (a['id'] case final String id) {
      m.accounts.add(
        Account(
          id: id,
          name: clip(a.text('name', 'Account'), 28),
          type: a.oneOf('type', kAcctTypes.keys, 'other'),
          color: _color(a, 'color', '#1d6cf2'),
          opening: a.integer('opening') ?? 0,
          archived: a['archived'] == true,
          created: a.integer('created'),
        ),
      );
    }
  }
  for (final g in raw.maps('goals')) {
    if (g['id'] case final String id) {
      m.goals.add(
        Goal(
          id: id,
          name: clip(g.text('name', 'Goal'), 32),
          emoji: g.text('emoji', '🎯'),
          color: _color(g, 'color', '#22c55e'),
          kind: g.oneOf('kind', const ['save', 'lent', 'borrowed'], 'save'),
          target: (g.integer('target') ?? 0).abs(),
          offset: g.integer('offset') ?? 0,
          end: g.integer('end') ?? 0,
          start: g.integer('start'),
          longTerm: g['longTerm'] == true,
          archived: g['archived'] == true,
        ),
      );
    }
  }
  for (final p in raw.maps('plans')) {
    if ((p['id'], p.integer('start')) case (final String id, final int start)) {
      m.plans.add(
        Plan(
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
          pinned: p['pinned'] == true,
          archived: p['archived'] == true,
        ),
      );
    }
  }
  raw.obj('limits')?.forEach((k, v) {
    if (k is! String || v is! Map) return;
    m.limits[k] = {
      for (final MapEntry(:key, :value) in v.entries)
        if ((key, toNum(value)) case (final String cat, final num n)) cat: n.round().abs(),
    };
  });
  if (raw['sections'] is List) {
    final seen = <String>{};
    final list = <MoneySection>[
      for (final s in raw.maps('sections'))
        if (s['id'] case final String id when kMoneySections.containsKey(id) && seen.add(id))
          MoneySection(id, s['on'] != false),
    ];
    // Sections added in a later version join at their default spot.
    for (final id in kMoneySections.keys) {
      if (seen.contains(id)) continue;
      final after = kMoneySections.keys.takeWhile((k) => k != id).lastWhere(seen.contains, orElse: () => '');
      final at = after.isEmpty ? 0 : list.indexWhere((s) => s.id == after) + 1;
      list.insert(at, MoneySection(id, true));
      seen.add(id);
    }
    m.sections = list;
  }

  for (final t in raw.list('txns')) {
    final x = txnFromJson(t, m);
    if (x != null) m.txns.add(x);
  }
  return m;
}

/// One saved transaction, checked against [m]'s categories and accounts.
Txn? txnFromJson(Object? t, Money m) {
  if (t is! Map) return null;
  final at = t.number('at'), amt = t.number('amount');
  if (at == null || amt == null) return null;
  final ids = m.cats.map((c) => c.id).toSet();
  final acctIds = m.accounts.map((a) => a.id).toSet();
  final type = t['income'] == true ? 'income' : t.oneOf('type', kTxnTypes, 'spend');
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
    review: t['review'] == true,
    excluded: t['excluded'] == true,
    goal: t.str('goal') ?? '',
    plan: t.str('plan') ?? '',
    task: t.str('task'),
    src: t.str('src') ?? '',
  );
}
