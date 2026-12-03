// What the app keeps about itself, on the phone only and never sent:
// crashes, freezes and uncaught errors (for Settings → About), and, when
// switched on, how often each suggestion chip is shown and tapped and how
// often quick add's reading of a line is changed before saving. Pure data
// here; `services/health_store.dart` reads and writes the file.

/// How a problem showed itself.
enum Trouble {
  /// The app stopped (Android's crash dialog, or it just closed).
  crash('crash'),

  /// Android said the app wasn't responding.
  freeze('freeze'),

  /// Code failed and nothing caught it; the app kept going.
  error('error');

  final String id;
  const Trouble(this.id);

  static Trouble of(String id) => values.firstWhere((t) => t.id == id, orElse: () => error);
}

/// One crash, freeze or uncaught error.
class TroubleEntry {
  final int at;
  final Trouble kind;

  /// A line of what it was ("StateError: …", "Input dispatching timed out").
  final String what;
  const TroubleEntry(this.at, this.kind, this.what);

  Map<String, Object?> toJson() => {'at': at, 'kind': kind.id, 'what': what};

  static TroubleEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = j['at'];
    if (at is! int) return null;
    return TroubleEntry(at, Trouble.of('${j['kind']}'), '${j['what'] ?? ''}');
  }
}

/// A suggestion chip's counts: how often it appeared and was tapped.
class ChipCount {
  int shown, tapped;
  ChipCount([this.shown = 0, this.tapped = 0]);
}

/// Quick add's counts: saves, and how many of those had a chip dropped (the
/// line was read wrong) or something picked by hand (changed after reading).
class QuickCount {
  int saves, dropped, byHand;
  QuickCount([this.saves = 0, this.dropped = 0, this.byHand = 0]);
}

/// The names of the counted chips, for About → Usage, in the order shown.
const kChipNames = {
  'log-as-spend': 'Log as spend',
  'make-bill': 'Make it a bill',
  'still-going': 'Still going? · +30 min',
  'to-tomorrow': 'Overdue → Tomorrow',
  'to-later': 'Overdue → a later day',
};

class Health {
  /// Kept this long; older entries drop off.
  static const keepDays = 90;

  /// At most this many entries, newest kept.
  static const capacity = 200;

  final List<TroubleEntry> troubles;

  /// The newest Android exit already read, so each is counted once.
  int lastExit;

  /// Usage counts are on (off until switched on in About).
  bool counting;

  /// When counting started (or was last cleared), ms.
  int countingSince;
  final Map<String, ChipCount> chips;
  final QuickCount quick;

  Health({
    List<TroubleEntry>? troubles,
    this.lastExit = 0,
    this.counting = false,
    this.countingSince = 0,
    Map<String, ChipCount>? chips,
    QuickCount? quick,
  }) : troubles = troubles ?? [],
       chips = chips ?? {},
       quick = quick ?? QuickCount();

  /// Adds [e], then drops what's too old or too many.
  void add(TroubleEntry e, int now) {
    troubles.add(e);
    troubles.sort((a, b) => a.at.compareTo(b.at));
    final cut = now - keepDays * 86400000;
    troubles.removeWhere((t) => t.at < cut);
    if (troubles.length > capacity) troubles.removeRange(0, troubles.length - capacity);
  }

  /// Android's exits since the last read: crashes and freezes (`exits` from
  /// `AppPlatform.exits`, each `{at, kind, what}`). Returns how many were new.
  int addExits(List<Map<String, Object?>> exits, int now) {
    var added = 0, newest = lastExit;
    for (final x in exits) {
      final at = x['at'];
      if (at is! int || at <= lastExit) continue;
      final kind = Trouble.of('${x['kind']}');
      if (kind == Trouble.error) continue;
      add(TroubleEntry(at, kind, '${x['what'] ?? ''}'), now);
      added++;
      if (at > newest) newest = at;
    }
    lastExit = newest;
    return added;
  }

  /// How many of [kind] in the last [days] days.
  int count(Trouble kind, int now, {int days = 30}) {
    final cut = now - days * 86400000;
    return troubles.where((t) => t.kind == kind && t.at >= cut).length;
  }

  /// "No crashes in 30 days", "1 crash · 2 freezes in 30 days".
  String summary(int now) {
    final c = count(Trouble.crash, now), f = count(Trouble.freeze, now);
    if (c == 0 && f == 0) return 'No crashes in 30 days';
    String n(int x, String one) => '$x $one${x == 1 ? '' : (one == 'crash' ? 'es' : 's')}';
    return '${[if (c > 0) n(c, 'crash'), if (f > 0) n(f, 'freeze')].join(' · ')} in 30 days';
  }

  void chipShown(String id) {
    if (counting) (chips[id] ??= ChipCount()).shown++;
  }

  void chipTapped(String id) {
    if (counting) (chips[id] ??= ChipCount()).tapped++;
  }

  void quickSaved({required bool dropped, required bool byHand}) {
    if (!counting) return;
    quick.saves++;
    if (dropped) quick.dropped++;
    if (byHand) quick.byHand++;
  }

  /// Turns counting on or off; on starts from zero.
  void setCounting(bool on, int now) {
    counting = on;
    if (on) clearCounts(now);
  }

  void clearCounts(int now) {
    chips.clear();
    quick
      ..saves = 0
      ..dropped = 0
      ..byHand = 0;
    countingSince = now;
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'troubles': [for (final t in troubles) t.toJson()],
    'lastExit': lastExit,
    'counting': counting,
    'countingSince': countingSince,
    'chips': {
      for (final e in chips.entries) e.key: [e.value.shown, e.value.tapped],
    },
    'quick': [quick.saves, quick.dropped, quick.byHand],
  };

  /// Reads what [toJson] wrote; anything unreadable starts empty.
  static Health fromJson(Object? j) {
    if (j is! Map) return Health();
    int n(Object? x) => x is int ? x : 0;
    List<int> three(Object? x) => x is List ? [for (var i = 0; i < 3; i++) i < x.length ? n(x[i]) : 0] : [0, 0, 0];
    final q = three(j['quick']);
    final chips = <String, ChipCount>{};
    if (j['chips'] case final Map<Object?, Object?> m) {
      for (final e in m.entries) {
        final v = three(e.value);
        chips['${e.key}'] = ChipCount(v[0], v[1]);
      }
    }
    return Health(
      troubles: [
        if (j['troubles'] case final List<Object?> l)
          for (final x in l) ?TroubleEntry.fromJson(x),
      ],
      lastExit: n(j['lastExit']),
      counting: j['counting'] == true,
      countingSince: n(j['countingSince']),
      chips: chips,
      quick: QuickCount(q[0], q[1], q[2]),
    );
  }
}
