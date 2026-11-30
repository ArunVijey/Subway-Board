// Money preferences stored in Settings.extra: default spend account, budget cycle start day, and hide amounts by default.
part of 'store.dart';

const kDefaultSpendAcctKey = 'defaultSpendAcct';
const kBudgetStartDayKey = 'budgetStartDay';
const kHideAmountsKey = 'hideAmounts';

mixin _StorePrefsMoney on _AppStateBase {
  /// Whether Today's money hero amounts are currently masked in this session.
  bool todayAmountsHidden = false;

  /// Explicit account id for new spends, or `''` for "Learned from history".
  /// Falls back to `''` if the chosen account was deleted or archived.
  String get defaultSpendAcct {
    final v = s.settings.extra[kDefaultSpendAcctKey];
    if (v is! String || v.isEmpty) return '';
    return s.money.acctOf(v)?.archived == false ? v : '';
  }

  /// Initial account for a new spend when no title history applies.
  @override
  String get effectiveSpendAcct {
    final pick = defaultSpendAcct;
    return pick.isNotEmpty ? pick : s.money.newAcct;
  }

  void setDefaultSpendAcct(String id) {
    if (id.isEmpty) {
      s.settings.extra.remove(kDefaultSpendAcctKey);
    } else {
      s.settings.extra[kDefaultSpendAcctKey] = id;
    }
    save();
    notifyListeners();
  }

  /// Day of the month (1..28, default 1) on which each budget cycle starts.
  @override
  int get budgetStartDay {
    final v = s.settings.extra[kBudgetStartDayKey];
    if (v is num) return v.round().clamp(1, 28);
    if (v is String) return (int.tryParse(v) ?? 1).clamp(1, 28);
    return 1;
  }

  void setBudgetStartDay(int day) {
    final clamped = day.clamp(1, 28);
    if (clamped == 1) {
      s.settings.extra.remove(kBudgetStartDayKey);
    } else {
      s.settings.extra[kBudgetStartDayKey] = clamped;
    }
    moneyMonth = cycleMonth(nowMs(), startDay: clamped);
    boardEpoch++;
    save();
    notifyListeners();
  }

  /// Whether amounts start hidden on launch (Money net worth + Today money hero).
  bool get hideAmountsByDefault => s.settings.extra[kHideAmountsKey] == true;

  void setHideAmountsByDefault(bool v) {
    if (v) {
      s.settings.extra[kHideAmountsKey] = true;
      s.settings.hideNet = true;
      todayAmountsHidden = true;
    } else {
      s.settings.extra.remove(kHideAmountsKey);
      todayAmountsHidden = false;
    }
    save();
    notifyListeners();
  }

  /// Applies launch-time money privacy preferences (called on app start / restore).
  @override
  void applyMoneyLaunchPrefs() {
    if (hideAmountsByDefault) {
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
