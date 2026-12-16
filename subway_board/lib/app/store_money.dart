// Money transactions, accounts, budgets, goals, sections, and Budget/CSV import.
part of 'store.dart';

mixin _StoreMoney on _AppStateBase {
  // ---------- money ----------

  void shiftMonth(int n) => setMoneyMonth(addMonths(moneyMonth, n));

  void setMoneyMonth(int ms) {
    final m = cycleMonth(ms, startDay: moneyPrefs.budgetStartDay);
    if (m == moneyMonth) return;
    moneyMonth = m;
    boardEpoch++;
    notifyListeners();
  }

  @override
  String cash(int minor, {bool sign = false, bool compact = false}) =>
      fmtMoney(minor, s.money.currency, sign: sign, compact: compact);

  @override
  MonthStats stats([int? month]) {
    final now = nowMs();
    _syncMoneyCache(now);
    final m = month ?? moneyMonth;
    return _statsCache.putIfAbsent(m, () => monthStats(s.money, s.tasks, m, now, startDay: moneyPrefs.budgetStartDay));
  }

  @override
  NetWorthSummary netWorthSummaryFor([int? month]) {
    final now = nowMs();
    _syncMoneyCache(now);
    final m = month ?? moneyMonth;
    final cur = _nwCache;
    if (cur != null && cur.$1 == m) return cur.$2;
    final res = netWorthSummary(s.money, month0: m, now: now, startDay: moneyPrefs.budgetStartDay);
    _nwCache = (m, res);
    return res;
  }

  @override
  String _txnMsg(Txn t) => switch (t.type) {
    'income' => 'Income logged · ${cash(t.amount)}',
    'refund' => 'Refund logged · ${cash(t.amount)}',
    'transfer' => 'Transfer logged · ${cash(t.amount)}',
    'adjust' => 'Balance updated',
    'save' => 'Added to goal · ${cash(t.amount)}',
    'unsave' => 'Taken from goal · ${cash(t.amount)}',
    'lent' => 'Lent · ${cash(t.amount)}',
    'borrowed' => 'Borrowed · ${cash(t.amount)}',
    'repay' => 'Repayment logged · ${cash(t.amount)}',
    _ => 'Spend logged · ${cash(t.amount)}',
  };

  @override
  void saveTxn(Txn t) {
    if (relay != null) {
      relayed = relay!({'type': 'txn', 'txn': t.toJson()});
      return;
    }
    final sn = snap();
    final i = s.money.txns.indexWhere((x) => x.id == t.id);
    final before = t.isSpend && !t.excluded ? stats(cycleMonth(t.at, startDay: moneyPrefs.budgetStartDay)) : null;
    if (i < 0) {
      s.money.txns.add(t);
    } else {
      s.money.txns[i] = t;
    }
    commit(sn, i < 0 ? _txnMsg(t) : 'Saved');
    if (before != null) _budgetAlert(t, before);
  }

  /// A heads-up when a spend takes a category (or the month) past 80% or 100%.
  void _budgetAlert(Txn t, MonthStats before) {
    final after = stats(cycleMonth(t.at, startDay: moneyPrefs.budgetStartDay));
    String? msg;
    final lim = after.limit[t.cat] ?? 0;
    if (lim > 0) {
      final b = before.byCat[t.cat] ?? 0, a = after.byCat[t.cat] ?? 0;
      final name = s.money.catOf(t.cat).name;
      if (b <= lim && a > lim) {
        msg = '$name is over budget by ${cash(a - lim)}';
      } else if (b < lim * .8 && a >= lim * .8) {
        msg = '$name: ${cash(lim - a)} left this month';
      }
    }
    if (msg == null && after.budget > 0) {
      if (before.spent <= after.budget && after.spent > after.budget) {
        msg = 'Over this month’s budget by ${cash(after.spent - after.budget)}';
      } else if (before.spent < after.budget * .8 && after.spent >= after.budget * .8) {
        msg = '80% of this month’s budget used';
      }
    }
    if (msg == null) return;
    final m = msg;
    // Also as a notification, so it's still there after the app closes.
    if (s.settings.notify && s.settings.budgetAlerts) alerts.showNow(90000 + t.cat.hashCode % 1000, 'Budget alert', m);
    // On screen once the "logged" toast's UNDO has had its full time.
    showToastNext('⚠ $m');
  }

  void deleteTxn(String id) {
    final t = s.money.txns.where((x) => x.id == id).firstOrNull;
    if (t == null) return;
    final sn = snap();
    s.money.txns.remove(t);
    // The bill stays ticked off; it just no longer points at a payment.
    for (final k in s.tasks) {
      if (k.txn == id) k.txn = null;
    }
    commit(sn, 'Deleted');
  }

  void setCurrency(String c) {
    s.money.currency = c;
    save();
    notifyListeners();
  }

  void setMonthBudget(int minor) {
    final sn = snap();
    s.money.budget = minor;
    commit(sn, minor > 0 ? 'Budget · ${cash(minor)} a month' : 'Monthly budget off');
  }

  void saveMCat(MCat c) {
    final sn = snap();
    final m = s.money;
    final i = m.cats.indexWhere((x) => x.id == c.id);
    final old = i < 0 ? null : m.cats[i];
    final cur = cycleMonth(nowMs(), startDay: moneyPrefs.budgetStartDay);
    // Rollover carries from the month it was turned on, not from months before.
    if (!c.rollover) {
      c.rollFrom = '';
    } else if (old == null || !old.rollover) {
      c.rollFrom = monthKey(cur);
    }
    // A new limit applies from this budget month on. The first time a limit
    // changes, earlier months keep the one they had, so history doesn't move.
    if (old != null && !c.income && old.budget != c.budget) {
      final curKey = monthKey(cur);
      final earlier = m.limits.keys.any((k) => k.compareTo(curKey) < 0 && m.limits[k]!.containsKey(c.id));
      if (!earlier) {
        final first = historyStart(m);
        final prev = addMonths(cur, -1);
        final firstM = first == null ? prev : cycleMonth(first, startDay: moneyPrefs.budgetStartDay);
        final from = firstM < prev ? firstM : prev;
        (m.limits[monthKey(from)] ??= {})[c.id] = m.limitIn(old, prev);
      }
      (m.limits[curKey] ??= {})[c.id] = c.budget;
    }
    if (i < 0) {
      // New spending categories go before "Other"; income ones at the end.
      final o = m.cats.indexWhere((x) => x.id == 'other');
      if (c.income || o < 0) {
        m.cats.add(c);
      } else {
        m.cats.insert(o, c);
      }
    } else {
      m.cats[i] = c;
    }
    commit(sn, i < 0 ? 'Category added' : 'Category saved');
  }

  void deleteMCat(String id) {
    final m = s.money;
    final c = m.cats.where((x) => x.id == id).firstOrNull;
    if (c == null || m.cats.where((x) => x.income == c.income).length <= 1) return;
    final sn = snap();
    m.cats.remove(c);
    final to = c.income ? m.fallbackIncome : m.fallbackCat;
    for (final t in m.txns) {
      if (t.cat == id) t.cat = to;
    }
    for (final t in s.tasks) {
      if (t.mcat == id) t.mcat = '';
    }
    for (final p in m.plans) {
      p.cats.remove(id);
    }
    commit(sn, 'Category deleted');
  }

  // ---------- accounts ----------

  @override
  Map<String, int> balancesNow() {
    final now = nowMs();
    _syncMoneyCache(now);
    return _balCache ??= balances(s.money, until: asOfDayEnd(now));
  }

  /// Bills due within the warning window that their account can't cover, by
  /// task id (see [lowBalanceBills]); kept until the data, the day or the setting changes.
  @override
  Map<String, LowBalance> lowBalances() {
    final now = nowMs();
    final day = dstr(now), days = moneyPrefs.lowBalDays, acct = effectiveSpendAcct;
    final c = _lowBalCache;
    if (c != null && c.rev == _moneyRev && c.day == day && c.days == days && c.acct == acct) return c.found;
    final found = lowBalanceBills(s.money, s.tasks, now: now, days: days, fallbackAcct: acct);
    _lowBalCache = (rev: _moneyRev, day: day, days: days, acct: acct, found: found);
    return found;
  }

  /// Every spend that looks recurring and isn't a bill yet (see
  /// [detectRecurring]); kept until the data or the day changes, so the Money
  /// tab never works it out per frame.
  List<Recurring> recurringSpends() {
    final day = todayStr();
    final c = _recurCache;
    if (c != null && c.$1 == _moneyRev && c.$2 == day) return c.$3;
    final found = detectRecurring(s.money, s.tasks, now: nowMs());
    _recurCache = (_moneyRev, day, found);
    return found;
  }

  /// What LOOKS RECURRING shows: none while it's turned off, and none dismissed.
  List<Recurring> recurringSuggestions() {
    if (!moneyPrefs.recurOn) return const [];
    final no = moneyPrefs.recurNo;
    return [
      for (final r in recurringSpends())
        if (!recurDismissed(r, no)) r,
    ];
  }

  /// "Not a bill": [r] stops being suggested until its pattern changes.
  /// With an UNDO toast.
  void dismissRecurring(Recurring r) {
    moneyPrefs.dismissRecur(r, nowMs());
    showToast('Won’t suggest it again', ToastAction('UNDO', () => moneyPrefs.undismissRecur(r.key)));
  }

  /// The warning to show on bill [t]'s row, when the setting is on.
  LowBalance? lowBalanceFor(Task t) => moneyPrefs.lowBalWarn && !t.done ? lowBalances()[t.id] : null;

  void saveAccount(Account a) {
    final sn = snap();
    final m = s.money;
    final i = m.accounts.indexWhere((x) => x.id == a.id);
    if (i < 0) {
      m.accounts.add(a);
      if (m.newAcct.isEmpty) m.defaultAcct = a.id;
    } else {
      m.accounts[i] = a;
    }
    if (a.archived && m.defaultAcct == a.id) m.defaultAcct = m.liveAccounts.firstOrNull?.id ?? '';
    commit(sn, i < 0 ? 'Account added' : 'Account saved');
  }

  /// Removes the account. Its entries stay (in spending and reports) but no longer point at it.
  void deleteAccount(String id) {
    final sn = snap();
    final m = s.money;
    m.accounts.removeWhere((a) => a.id == id);
    for (final t in m.txns) {
      if (t.acct == id) t.acct = '';
      if (t.to == id) t.to = '';
    }
    for (final p in m.plans) {
      p.accts.remove(id);
    }
    for (final t in s.tasks) {
      if (t.acct == id) t.acct = '';
    }
    if (m.defaultAcct == id) m.defaultAcct = m.liveAccounts.firstOrNull?.id ?? '';
    commit(sn, 'Account deleted');
  }

  void moveAccount(int from, int to) {
    final list = s.money.accounts;
    if (from == to || from < 0 || from >= list.length) return;
    final a = list.removeAt(from);
    list.insert(to.clamp(0, list.length), a);
    save();
    notifyListeners();
  }

  void setDefaultAcct(String id) {
    s.money.defaultAcct = id;
    save();
    notifyListeners();
  }

  /// Sets an account's balance to what the bank says, with a balance update entry for the difference.
  void updateBalance(String acctId, int balance) {
    final now = balancesNow()[acctId] ?? 0;
    final diff = balance - now;
    if (diff == 0) {
      showToast('Balance already matches');
      return;
    }
    final adjCat = s.money.cats.where((c) => c.excluded && !c.income).firstOrNull?.id ?? s.money.fallbackCat;
    saveTxn(
      Txn(id: uid(), title: 'Balance update', cat: adjCat, at: nowMs(), amount: diff, type: 'adjust', acct: acctId),
    );
  }

  // ---------- goals and loans ----------

  void saveGoal(Goal g, {Txn? first}) {
    final sn = snap();
    final m = s.money;
    final i = m.goals.indexWhere((x) => x.id == g.id);
    if (i < 0) {
      m.goals.add(g);
    } else {
      m.goals[i] = g;
    }
    if (first != null) m.txns.add(first);
    commit(
      sn,
      i >= 0 ? 'Saved' : (g.isLoan ? (g.kind == 'lent' ? 'Loan given added' : 'Loan taken added') : 'Goal added'),
    );
  }

  /// Deletes a goal or loan along with its own entries (money into/out of it).
  void deleteGoal(String id) {
    final sn = snap();
    final m = s.money;
    m.goals.removeWhere((g) => g.id == id);
    m.txns.removeWhere((t) => t.goal == id && t.isMove);
    for (final t in m.txns) {
      if (t.goal == id) t.goal = '';
    }
    commit(sn, 'Deleted');
  }

  // ---------- trip and event budgets ----------

  void savePlan(Plan p) {
    final sn = snap();
    final m = s.money;
    final i = m.plans.indexWhere((x) => x.id == p.id);
    if (i < 0) {
      m.plans.add(p);
    } else {
      m.plans[i] = p;
    }
    commit(sn, i < 0 ? 'Budget added' : 'Budget saved');
  }

  void deletePlan(String id) {
    final sn = snap();
    s.money.plans.removeWhere((p) => p.id == id);
    for (final t in s.money.txns) {
      if (t.plan == id) t.plan = '';
    }
    commit(sn, 'Budget deleted');
  }

  // ---------- review ----------

  void markReviewed(String id) {
    final t = s.money.txns.where((x) => x.id == id).firstOrNull;
    if (t == null || !t.review) return;
    t.review = false;
    save();
    notifyListeners();
  }

  void markAllReviewed() {
    final list = s.money.txns.where((t) => t.review).toList();
    if (list.isEmpty) return;
    final sn = snap();
    for (final t in list) {
      t.review = false;
    }
    commit(sn, '${list.length} marked reviewed');
  }

  // ---------- Money tab sections ----------

  void setSection(String id, bool on) {
    for (final x in s.money.sections) {
      if (x.id == id) x.on = on;
    }
    save();
    boardEpoch++;
    notifyListeners();
  }

  void moveSection(int from, int to) {
    final list = s.money.sections;
    if (from == to || from < 0 || from >= list.length) return;
    final x = list.removeAt(from);
    list.insert(to.clamp(0, list.length), x);
    save();
    notifyListeners();
  }

  void resetSections() {
    s.money.sections = defaultSections();
    save();
    boardEpoch++;
    notifyListeners();
  }

  // ---------- import ----------

  /// Adds transactions read from a CSV file (with any categories it needed).
  void importCsv(List<Txn> txns, List<MCat> newCats) {
    final sn = snap();
    final m = s.money;
    final o = m.cats.indexWhere((c) => c.id == 'other');
    m.cats.insertAll(o < 0 ? m.cats.length : o, newCats.where((c) => !c.income));
    m.cats.addAll(newCats.where((c) => c.income));
    m.txns.addAll(txns);
    tab = 'money';
    commit(sn, 'Imported ${txns.length} transaction${txns.length == 1 ? '' : 's'}');
  }

  /// Brings in a Budget app backup. Rows from an earlier import are replaced
  /// (so importing a newer backup refreshes everything); your own entries stay.
  void importBudget(BudgetImport r) {
    final sn = snap();
    final m = s.money;
    final o = m.cats.indexWhere((c) => c.id == 'other');
    m.cats.insertAll(o < 0 ? m.cats.length : o, r.newCats.where((c) => !c.income));
    m.cats.addAll(r.newCats.where((c) => c.income));
    r.catFlags.forEach((id, f) {
      final c = m.cats.where((x) => x.id == id).firstOrNull;
      if (c == null) return;
      c.rollover = f.$1;
      c.excluded = f.$2;
    });
    r.keywords.forEach((id, words) {
      final c = m.cats.where((x) => x.id == id).firstOrNull;
      if (c == null) return;
      final have = c.kw.split(',').map((w) => w.trim().toLowerCase()).toSet();
      final add = words.where((w) => !have.contains(w));
      if (add.isNotEmpty) c.kw = [if (c.kw.trim().isNotEmpty) c.kw.trim(), ...add].join(', ');
    });

    void upsert<T>(List<T> list, List<T> incoming, String Function(T) id) {
      for (final x in incoming) {
        final i = list.indexWhere((y) => id(y) == id(x));
        if (i < 0) {
          list.add(x);
        } else {
          list[i] = x;
        }
      }
    }

    upsert(m.accounts, r.accounts, (a) => a.id);
    upsert(m.goals, r.goals, (g) => g.id);
    upsert(m.plans, r.plans, (p) => p.id);

    final replaced = m.txns.where((t) => t.src == kBudgetSrc).length;
    m.txns
      ..removeWhere((t) => t.src == kBudgetSrc)
      ..addAll(r.txns);
    m.limits.addAll(r.history);
    // Limits for months after the backup: fill in categories that don't have one yet.
    for (final c in m.cats) {
      final l = r.limits[c.id];
      if (l != null && c.budget == 0) c.budget = l;
    }
    s.tasks.addAll(r.bills);

    // Starter categories nothing uses would sit next to the Budget app's own
    // (Transport beside Transit, Fun beside Entertainment): hide them. They
    // come back under Categories → Hide.
    if (r.newCats.isNotEmpty) {
      final starters = defaultMCats().map((c) => c.id).toSet()..remove('other');
      final used = {for (final t in m.txns) t.cat, for (final t in s.tasks) t.mcat, for (final p in m.plans) ...p.cats};
      for (final c in m.cats) {
        if (starters.contains(c.id) && !used.contains(c.id) && c.budget == 0) c.archived = true;
      }
    }

    // New entries go to the account used most for spending lately.
    if (m.newAcct.isEmpty && m.accounts.isNotEmpty) {
      final since = addDays(nowMs(), -90), n = <String, int>{};
      for (final t in m.txns) {
        if (t.at >= since && t.isSpend && t.acct.isNotEmpty) n[t.acct] = (n[t.acct] ?? 0) + 1;
      }
      final top = n.entries.fold<MapEntry<String, int>?>(null, (b, e) => b == null || e.value > b.value ? e : b);
      m.defaultAcct = top?.key ?? m.liveAccounts.firstOrNull?.id ?? '';
    }
    tab = 'money';
    moneyMonth = cycleMonth(nowMs(), startDay: moneyPrefs.budgetStartDay);
    commit(sn, replaced > 0 ? 'Refreshed · ${r.txns.length} transactions' : 'Imported ${r.txns.length} transactions');
  }

  /// Bills not yet paid: overdue, or due by the end of the viewed cycle.
  List<Task> unpaidBills([int? month]) {
    final (_, to) = cycleRange(month ?? moneyMonth, startDay: moneyPrefs.budgetStartDay);
    final end = dstr(to - 1);
    return s.tasks.where((t) => !t.done && t.isBill && t.due.isNotEmpty && t.due.compareTo(end) <= 0).toList()
      ..sort(compareTasks);
  }

  // ---------- money preferences in use (see MoneyPrefs) ----------

  /// Initial account for a new spend when no title history applies.
  @override
  String get effectiveSpendAcct {
    final pick = moneyPrefs.defaultSpendAcct;
    return pick.isNotEmpty ? pick : s.money.newAcct;
  }

  /// Applies launch-time money privacy preferences (called on app start / restore).
  @override
  void applyMoneyLaunchPrefs() {
    if (moneyPrefs.hideAmountsByDefault) {
      s.settings.hideNet = true;
      todayAmountsHidden = true;
    } else {
      todayAmountsHidden = false;
    }
  }

  /// Reveals Today's masked money hero amounts for the current session.
  void revealTodayAmounts() {
    if (!todayAmountsHidden) return;
    todayAmountsHidden = false;
    notifyListeners();
  }

  /// Masked money placeholder matching `netCash`.
  String get maskedCash => '${s.money.currency} ••••••';
}
