// Money: accounts, categories with monthly limits, transactions, savings
// goals and loans, trip/event budgets, and the month's numbers. Amounts are
// integer minor units (paise/cents) so sums never drift.
//
// The shape follows the Budget app (com.budget.app) closely enough that its
// backups import without losing anything: transfers, refunds, balance
// updates, money lent/borrowed, goals, custom budgets and past months' limits.
import 'dart:math' as math;

import 'json.dart';
import 'tasks.dart';
import 'util.dart';

part 'money_json.dart';
part 'money_memory.dart';
part 'money_month.dart';

// ---------------------------------------------------------------------------
// Categories

/// A money category (spending or income), with its monthly limit and keywords.
class MCat {
  String id, name, emoji, color, kw;

  /// What to draw for this category: its emoji, or a tag when it has none
  /// (saved as '•', which read as an empty grey dot).
  String get glyph => emoji == '•' || emoji.trim().isEmpty ? '🏷️' : emoji;

  /// Monthly limit in minor units; 0 = no limit. Months with their own saved
  /// limits ([Money.limits]) use those instead.
  int budget;

  /// Unspent (or overspent) money carries into the next month.
  bool rollover;

  /// Budget month ('YYYY-MM') rollover was turned on in; carrying starts there.
  /// '' = not known (older data): carrying starts with the money history.
  String rollFrom;

  /// Spending here doesn't count against the monthly budget.
  bool excluded;

  /// An income category (Salary, Refunds…) rather than a spending one.
  bool income;
  bool archived;

  MCat({
    required this.id,
    required this.name,
    required this.emoji,
    required this.color,
    this.kw = '',
    this.budget = 0,
    this.rollover = false,
    this.rollFrom = '',
    this.excluded = false,
    this.income = false,
    this.archived = false,
  });

  MCat copy() => MCat(
    id: id,
    name: name,
    emoji: emoji,
    color: color,
    kw: kw,
    budget: budget,
    rollover: rollover,
    rollFrom: rollFrom,
    excluded: excluded,
    income: income,
    archived: archived,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'color': color,
    'kw': kw,
    'budget': budget,
    if (rollover) 'rollover': true,
    if (rollover && rollFrom.isNotEmpty) 'rollFrom': rollFrom,
    if (excluded) 'excluded': true,
    if (income) 'income': true,
    if (archived) 'archived': true,
  };
}

// ---------------------------------------------------------------------------
// Accounts

const kAcctTypes = <String, String>{
  'checking': 'Bank account',
  'savings': 'Savings',
  'credit': 'Credit card',
  'cash': 'Cash',
  'wallet': 'Wallet',
  'investment': 'Investment',
  'loan': 'Loan',
  'property': 'Property',
  'other': 'Other',
};

/// A bank account, card, wallet or cash; its balance is [opening] plus its transactions.
class Account {
  String id, name, type, color;

  /// Balance before the first transaction (minor units, may be negative).
  int opening;
  bool archived;
  int created;

  Account({
    required this.id,
    required this.name,
    this.type = 'checking',
    required this.color,
    this.opening = 0,
    this.archived = false,
    int? created,
  }) : created = created ?? nowMs();

  Account copy() =>
      Account(id: id, name: name, type: type, color: color, opening: opening, archived: archived, created: created);

  /// Credit cards and loans are debts: their balance is usually below zero.
  bool get debt => type == 'credit' || type == 'loan';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'color': color,
    if (opening != 0) 'opening': opening,
    if (archived) 'archived': true,
    'created': created,
  };
}

// ---------------------------------------------------------------------------
// Transactions

/// spend · income · refund (money back into a category) · transfer (acct → to)
/// · adjust (balance update, signed) · save / unsave (into / out of a goal)
/// · lent / borrowed (start or add to a loan) · repay (part of a loan back).
const kTxnTypes = ['spend', 'income', 'refund', 'transfer', 'adjust', 'save', 'unsave', 'lent', 'borrowed', 'repay'];

/// One transaction: a spend, income, refund, transfer, balance update, or a move
/// into or out of a goal or loan ([type]). Amounts are in minor units (paise).
class Txn {
  String id, title, cat, note;

  /// When it happened (ms).
  int at;

  /// Positive, except for [type] 'adjust' where the sign is the change.
  int amount;

  String type;

  /// Account the money moved in or out of ('' = none). For a transfer this is
  /// where it came from, and [to] is where it went.
  String acct, to;
  List<String> tags;

  /// Waiting in To Review (imported, or a bill logged automatically).
  bool review;

  /// Left out of budgets and reports.
  bool excluded;

  /// Goal or loan this belongs to; trip/event budget it's counted under.
  String goal, plan;

  /// The bill task that logged it, if any.
  String? task;

  /// Where it came from: '' (typed here) or 'budget-app' (imported).
  String src;

  Txn({
    required this.id,
    required this.title,
    required this.cat,
    this.note = '',
    required this.at,
    required this.amount,
    bool income = false,
    String? type,
    this.acct = '',
    this.to = '',
    List<String>? tags,
    this.review = false,
    this.excluded = false,
    this.goal = '',
    this.plan = '',
    this.task,
    this.src = '',
  }) : type = type ?? (income ? 'income' : 'spend'),
       tags = tags ?? [];

  bool get income => type == 'income';
  set income(bool v) => type = v ? 'income' : 'spend';

  /// Spending or a refund: counts in categories, budgets and reports.
  bool get isSpend => type == 'spend' || type == 'refund';

  /// Moves money between your own pots: never spending or income.
  bool get isMove => const {'transfer', 'adjust', 'save', 'unsave', 'lent', 'borrowed', 'repay'}.contains(type);

  Txn copy() => Txn(
    id: id,
    title: title,
    cat: cat,
    note: note,
    at: at,
    amount: amount,
    type: type,
    acct: acct,
    to: to,
    tags: List.of(tags),
    review: review,
    excluded: excluded,
    goal: goal,
    plan: plan,
    task: task,
    src: src,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'cat': cat,
    if (note.isNotEmpty) 'note': note,
    'at': at,
    'amount': amount,
    if (type == 'income') 'income': true,
    if (type != 'spend' && type != 'income') 'type': type,
    if (acct.isNotEmpty) 'acct': acct,
    if (to.isNotEmpty) 'to': to,
    if (tags.isNotEmpty) 'tags': tags,
    if (review) 'review': true,
    if (excluded) 'excluded': true,
    if (goal.isNotEmpty) 'goal': goal,
    if (plan.isNotEmpty) 'plan': plan,
    'task': ?task,
    if (src.isNotEmpty) 'src': src,
  };
}

// ---------------------------------------------------------------------------
// Goals and loans

/// 'save' (a savings goal) · 'lent' (money someone owes you) · 'borrowed' (money you owe).
class Goal {
  String id, name, emoji, color, kind;

  /// Savings target, or the loan's original amount (0 = none).
  int target;

  /// Amount already there before tracking started (savings), or owed at the start (loans).
  int offset;

  /// Target date (ms, 0 = none) and when it started.
  int end, start;

  /// Loans: an EMI-style loan that runs for months or years.
  bool longTerm;
  bool archived;

  Goal({
    required this.id,
    required this.name,
    this.emoji = '🎯',
    required this.color,
    this.kind = 'save',
    this.target = 0,
    this.offset = 0,
    this.end = 0,
    int? start,
    this.longTerm = false,
    this.archived = false,
  }) : start = start ?? nowMs();

  bool get isLoan => kind == 'lent' || kind == 'borrowed';

  Goal copy() => Goal(
    id: id,
    name: name,
    emoji: emoji,
    color: color,
    kind: kind,
    target: target,
    offset: offset,
    end: end,
    start: start,
    longTerm: longTerm,
    archived: archived,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'color': color,
    'kind': kind,
    if (target != 0) 'target': target,
    if (offset != 0) 'offset': offset,
    if (end != 0) 'end': end,
    'start': start,
    if (longTerm) 'longTerm': true,
    if (archived) 'archived': true,
  };
}

// ---------------------------------------------------------------------------
// Trip and event budgets ("custom budgets" in the Budget app)

/// [period]: 'custom' (from [start] to [end]) or a repeating window
/// ('daily' | 'weekly' | 'monthly' | 'yearly') that starts again from [start].
/// [mode]: 'all' counts every spend that matches its dates, categories and
/// accounts; 'added' only the ones you put in it.
class Plan {
  String id, name, emoji, color, period, mode;
  int amount, start, end;
  List<String> cats, accts;
  bool pinned, archived;

  Plan({
    required this.id,
    required this.name,
    this.emoji = '🧳',
    required this.color,
    this.period = 'custom',
    this.mode = 'added',
    this.amount = 0,
    required this.start,
    this.end = 0,
    List<String>? cats,
    List<String>? accts,
    this.pinned = true,
    this.archived = false,
  }) : cats = cats ?? [],
       accts = accts ?? [];

  Plan copy() => Plan(
    id: id,
    name: name,
    emoji: emoji,
    color: color,
    period: period,
    mode: mode,
    amount: amount,
    start: start,
    end: end,
    cats: List.of(cats),
    accts: List.of(accts),
    pinned: pinned,
    archived: archived,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'emoji': emoji,
    'color': color,
    'period': period,
    'mode': mode,
    'amount': amount,
    'start': start,
    if (end != 0) 'end': end,
    if (cats.isNotEmpty) 'cats': cats,
    if (accts.isNotEmpty) 'accts': accts,
    if (pinned) 'pinned': true,
    if (archived) 'archived': true,
  };
}

// ---------------------------------------------------------------------------
// Money tab layout

/// Sections of the Money tab, in their default order.
const kMoneySections = <String, String>{
  'review': 'To review',
  'accounts': 'Accounts',
  'networth': 'Net worth trend',
  'bills': 'Upcoming bills',
  'budgets': 'Category budgets',
  'pace': 'Spending pace',
  'plans': 'Trip & event budgets',
  'goals': 'Savings goals',
  'loans': 'Loans',
  'cashflow': 'Income vs spending',
  'breakdown': 'Spending by category',
  'moons': 'Daily moons',
  'activity': 'Transactions',
};

const kMoneySectionHints = <String, String>{
  'review': 'Imported and auto-logged entries to check',
  'bills': 'Bills due in the next 30 days',
  'budgets': 'Each category against its monthly limit',
  'pace': 'Spending so far against an even pace',
  'accounts': 'Balances, swipe through your accounts',
  'plans': 'Pinned budgets for trips and events',
  'goals': 'Progress toward what you’re saving for',
  'loans': 'Money lent and borrowed',
  'cashflow': 'Money in and out, month by month',
  'breakdown': 'Where this month’s money went',
  'moons': 'Each day’s spending as a moon',
  'networth': 'Assets minus debts over time',
  'activity': 'This month’s log, day by day',
};

/// A section of the Money tab, and whether it's shown.
class MoneySection {
  final String id;
  bool on;
  MoneySection(this.id, this.on);
  Map<String, Object?> toJson() => {'id': id, 'on': on};
}

/// Every Money tab section, shown, in the default order.
List<MoneySection> defaultSections() => [for (final id in kMoneySections.keys) MoneySection(id, true)];

// ---------------------------------------------------------------------------

/// All the money data: currency, budget, categories, accounts, goals, trip
/// budgets, limits, the Money tab's layout and the transactions.
class Money {
  /// Currency symbol shown before amounts.
  String currency;

  /// Overall monthly budget in minor units; 0 = none (then the categories' limits add up).
  int budget;
  List<MCat> cats;
  List<Txn> txns;
  List<Account> accounts;
  List<Goal> goals;
  List<Plan> plans;

  /// Limits set in particular months: 'YYYY-MM' → category id → minor units.
  /// Each carries forward until a later month sets that category again (see [limitIn]).
  Map<String, Map<String, int>> limits;

  /// Account new entries go to ('' = none).
  String defaultAcct;

  /// Order and visibility of the Money tab's sections.
  List<MoneySection> sections;

  Money({
    String? currency,
    this.budget = 0,
    List<MCat>? cats,
    List<Txn>? txns,
    List<Account>? accounts,
    List<Goal>? goals,
    List<Plan>? plans,
    Map<String, Map<String, int>>? limits,
    this.defaultAcct = '',
    List<MoneySection>? sections,
  }) : currency = currency ?? defaultCurrency(),
       cats = cats ?? defaultMCats(),
       txns = txns ?? [],
       accounts = accounts ?? [],
       goals = goals ?? [],
       plans = plans ?? [],
       limits = limits ?? {},
       sections = sections ?? defaultSections();

  /// A deep copy: nothing in it changes when this does (UNDO keeps one).
  Money copy() => Money(
    currency: currency,
    budget: budget,
    cats: [for (final c in cats) c.copy()],
    txns: [for (final t in txns) t.copy()],
    accounts: [for (final a in accounts) a.copy()],
    goals: [for (final g in goals) g.copy()],
    plans: [for (final p in plans) p.copy()],
    limits: {for (final e in limits.entries) e.key: Map.of(e.value)},
    defaultAcct: defaultAcct,
    sections: [for (final x in sections) MoneySection(x.id, x.on)],
  );

  Map<String, Object?> toJson() => {
    'currency': currency,
    'budget': budget,
    'cats': cats.map((c) => c.toJson()).toList(),
    'txns': txns.map((t) => t.toJson()).toList(),
    if (accounts.isNotEmpty) 'accounts': accounts.map((a) => a.toJson()).toList(),
    if (goals.isNotEmpty) 'goals': goals.map((g) => g.toJson()).toList(),
    if (plans.isNotEmpty) 'plans': plans.map((p) => p.toJson()).toList(),
    if (limits.isNotEmpty) 'limits': limits,
    if (defaultAcct.isNotEmpty) 'defaultAcct': defaultAcct,
    'sections': sections.map((s) => s.toJson()).toList(),
  };

  /// Where spending with no category (or a deleted one) goes.
  String get fallbackCat =>
      cats.where((c) => c.id == 'other').firstOrNull?.id ?? spendCats.firstOrNull?.id ?? cats.first.id;

  /// Where income with no category goes.
  String get fallbackIncome => incomeCats.firstOrNull?.id ?? fallbackCat;

  /// Category [id], or the fallback category when it's gone.
  MCat catOf(String id) => cats.where((c) => c.id == id).firstOrNull ?? cats.firstWhere((c) => c.id == fallbackCat);

  Iterable<MCat> get spendCats => cats.where((c) => !c.income && !c.archived);
  Iterable<MCat> get incomeCats => cats.where((c) => c.income && !c.archived);

  /// Account [id], or null (none set, or deleted).
  Account? acctOf(String id) => id.isEmpty ? null : accounts.where((a) => a.id == id).firstOrNull;

  /// Goal or loan [id], or null.
  Goal? goalOf(String id) => id.isEmpty ? null : goals.where((g) => g.id == id).firstOrNull;

  /// Trip / event budget [id], or null.
  Plan? planOf(String id) => id.isEmpty ? null : plans.where((p) => p.id == id).firstOrNull;

  Iterable<Account> get liveAccounts => accounts.where((a) => !a.archived);

  /// The account new entries go to, if it still exists.
  String get newAcct => acctOf(defaultAcct)?.archived == false ? defaultAcct : '';

  /// The limit a category has in [month0] (local midnight on the 1st), before rollover.
  /// Like the Budget app, a limit set in some month carries on into later months
  /// until it's changed; categories never given one in a saved month use [MCat.budget].
  int limitIn(MCat c, int month0) {
    final key = monthKey(month0);
    String? best;
    for (final k in limits.keys) {
      if (k.compareTo(key) <= 0 && limits[k]!.containsKey(c.id) && (best == null || k.compareTo(best) > 0)) best = k;
    }
    return best != null ? limits[best]![c.id]! : c.budget;
  }

  /// Whether Money tab section [id] is shown (new sections are).
  bool sectionOn(String id) => sections.where((s) => s.id == id).firstOrNull?.on ?? true;

  /// The standing monthly budget: the overall one, or the categories' limits added up
  /// (no rollover or saved months; [monthStats] works those out).
  int get monthBudget => budget > 0 ? budget : spendCats.where((c) => !c.excluded).fold(0, (a, c) => a + c.budget);
}

const kCurrencies = ['₹', r'$', '€', '£', '¥', 'AED ', 'S\$', 'A\$'];

/// Currency from the phone's region ('en_IN' → ₹).
String Function() defaultCurrency = () => '₹';

/// The currency a new install starts with, from the phone's region (₹ when unknown).
String currencyForLocale(String locale) {
  final region = locale.split(RegExp('[_-]')).skip(1).firstOrNull?.toUpperCase() ?? '';
  return switch (region) {
    'IN' => '₹',
    'US' => r'$',
    'GB' => '£',
    'JP' || 'CN' => '¥',
    'AE' => 'AED ',
    'SG' => 'S\$',
    'AU' => 'A\$',
    'DE' || 'FR' || 'IT' || 'ES' || 'NL' || 'IE' || 'AT' || 'BE' || 'FI' || 'PT' || 'GR' => '€',
    _ => '₹',
  };
}

/// The spending categories a new install starts with.
List<MCat> defaultMCats() => [
  MCat(
    id: 'food',
    name: 'Food',
    emoji: '🍜',
    color: '#ff8a00',
    kw: 'food, lunch, dinner, breakfast, coffee, tea, snack, swiggy, zomato, groceries, grocery, restaurant, cafe, chai, biryani, pizza',
  ),
  MCat(
    id: 'travel',
    name: 'Transport',
    emoji: '🚇',
    color: '#1d6cf2',
    kw: 'uber, ola, rapido, metro, bus, train, cab, auto, taxi, fuel, petrol, diesel, parking, toll, flight',
  ),
  MCat(
    id: 'shop',
    name: 'Shopping',
    emoji: '🛍️',
    color: '#e85ad8',
    kw: 'amazon, flipkart, myntra, clothes, shoes, shopping, gift',
  ),
  MCat(
    id: 'bills',
    name: 'Bills',
    emoji: '🧾',
    color: '#14b8a6',
    kw: 'rent, electricity, wifi, internet, broadband, phone, recharge, bill, emi, insurance, water, gas, subscription, fees, fee',
  ),
  MCat(
    id: 'fun',
    name: 'Fun',
    emoji: '🎬',
    color: '#8b5cf6',
    kw: 'movie, netflix, spotify, game, games, concert, party, drinks, outing',
  ),
  MCat(
    id: 'health',
    name: 'Health',
    emoji: '💊',
    color: '#22c55e',
    kw: 'doctor, medicine, pharmacy, gym, hospital, dentist, clinic',
  ),
  MCat(id: 'other', name: 'Other', emoji: '🏷️', color: '#71717a'),
  ...defaultIncomeCats(),
];

/// The income categories a new install starts with.
List<MCat> defaultIncomeCats() => [
  MCat(
    id: 'inc-salary',
    name: 'Salary',
    emoji: '💼',
    color: '#16a34a',
    kw: 'salary, stipend, payroll, paycheck',
    income: true,
  ),
  MCat(
    id: 'inc-refunds',
    name: 'Refunds',
    emoji: '↩️',
    color: '#14b8a6',
    kw: 'refund, cashback, reversal',
    income: true,
  ),
  MCat(
    id: 'inc-other',
    name: 'Other income',
    emoji: '💰',
    color: '#ffd400',
    kw: 'received, gift, interest, freelance',
    income: true,
  ),
];

const kPaletteMoney = [
  '#ff8a00',
  '#1d6cf2',
  '#e85ad8',
  '#14b8a6',
  '#8b5cf6',
  '#22c55e',
  '#ff5a1f',
  '#ffd400',
  '#f87171',
  '#38bdf8',
  '#a3e635',
  '#71717a',
];

// ---------------------------------------------------------------------------
// Formatting

/// "₹1,23,456" (Indian grouping for ₹), "$123,456.50". Paise only when not whole.
String fmtMoney(int minor, String cur, {bool sign = false, bool compact = false}) {
  final neg = minor < 0;
  final a = minor.abs();
  final whole = a ~/ 100, frac = a % 100;
  String s;
  if (compact && whole >= 100000) {
    s = cur == '₹' && whole < 10000000
        ? '${_trim(whole / 100000)}L'
        : cur == '₹'
        ? '${_trim(whole / 10000000)}Cr'
        : whole >= 1000000
        ? '${_trim(whole / 1000000)}M'
        : '${_trim(whole / 1000)}k';
  } else if (compact && whole >= 10000) {
    s = '${_trim(whole / 1000)}k';
  } else {
    s = _group(whole.toString(), indian: cur == '₹');
    if (frac != 0 && !compact) s = '$s.${frac.toString().padLeft(2, '0')}';
  }
  final p = neg ? '−' : (sign ? '+' : '');
  return '$p$cur$s';
}

String _trim(double v) => v >= 100 ? v.round().toString() : v.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');

String _group(String d, {required bool indian}) {
  if (d.length <= 3) return d;
  final last3 = d.substring(d.length - 3);
  var rest = d.substring(0, d.length - 3);
  final size = indian ? 2 : 3;
  final parts = <String>[];
  while (rest.length > size) {
    parts.insert(0, rest.substring(rest.length - size));
    rest = rest.substring(0, rest.length - size);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// Parses "1,200", "1200.5", "1.5k" into minor units; null if it isn't a number.
int? parseAmount(String s) {
  var t = s.trim().toLowerCase().replaceAll(',', '').replaceAll(RegExp(r'^(rs\.?|inr|₹|\$|€|£)\s*'), '');
  var mul = 1.0;
  if (t.endsWith('k')) {
    mul = 1000;
    t = t.substring(0, t.length - 1);
  } else if (t.endsWith('l') || t.endsWith('lakh')) {
    mul = 100000;
    t = t.replaceAll(RegExp(r'(lakh|l)$'), '');
  }
  final v = double.tryParse(t.trim());
  if (v == null || v < 0 || !v.isFinite) return null;
  return (v * mul * 100).round();
}

/// Minor units as the plain number you'd type ("1200", "45.50").
String plainAmount(int minor) => minor % 100 == 0 ? '${minor ~/ 100}' : (minor / 100).toStringAsFixed(2);
