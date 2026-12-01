// Typed reads from decoded JSON. Saved data comes from older versions, the
// web app and hand-edited backups, so any value may be missing or the wrong
// type: each read returns null (or an empty list) instead of throwing.
//
// A missing or empty value is normal. A value that is there but wrong (text
// where a number belongs, an option that doesn't exist, a record that has to
// be dropped) is noted in the [ReadReport] of the read in progress, if there
// is one, by field: "money.txns · amount: not a number (×3)".
import 'dart:async';

/// A number, or a string holding one.
num? toNum(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);

/// What was wrong in data that was read, by field. The values were replaced
/// by their defaults (or the records dropped) all the same.
class ReadReport {
  final _counts = <String, int>{};
  String _where = '';

  /// Runs [read] with what it notes filed under [where] ("money.txns").
  T within<T>(String where, T Function() read) {
    final outer = _where;
    _where = outer.isEmpty ? where : '$outer.$where';
    try {
      return read();
    } finally {
      _where = outer;
    }
  }

  /// Notes [problem] with [field], filed under the part being read.
  void note(String field, String problem) {
    final at = [if (_where.isNotEmpty) _where, if (field.isNotEmpty) field].join(' · ');
    final key = '${at.isEmpty ? '' : '$at: '}$problem';
    _counts[key] = (_counts[key] ?? 0) + 1;
  }

  bool get isEmpty => _counts.isEmpty;

  /// One line per kind of problem, with how often it came up.
  List<String> get issues => [
    for (final MapEntry(:key, :value) in _counts.entries) value == 1 ? key : '$key (×$value)',
  ];

  /// The first [max] problems on one line, for the error log.
  String summary({int max = 8}) {
    final all = issues;
    final more = all.length > max ? '; and ${all.length - max} more' : '';
    return 'Repaired while reading: ${all.take(max).join('; ')}$more';
  }
}

const _reportKey = #subwayboardReadReport;

ReadReport? get _report => switch (Zone.current[_reportKey]) {
  final ReadReport r => r,
  _ => null,
};

/// Runs [read], noting in [report] what was wrong in the data it reads.
T readReported<T>(ReadReport report, T Function() read) => runZoned(read, zoneValues: {_reportKey: report});

/// Notes a problem with [field] in the read in progress (if it is reported).
void noteBad(String field, String problem) => _report?.note(field, problem);

/// Runs [read] with what it notes filed under [where] (when reported).
T within<T>(String where, T Function() read) {
  final r = _report;
  return r == null ? read() : r.within(where, read);
}

/// [read] for each of [raw], leaving out (and noting) the ones it can't use.
List<T> readAll<T>(List<Object?> raw, T? Function(Object? x) read, {required String dropped}) {
  final out = <T>[];
  var lost = 0;
  for (final x in raw) {
    final v = read(x);
    if (v == null) {
      lost++;
    } else {
      out.add(v);
    }
  }
  if (lost > 0) noteBad('', 'dropped $lost $dropped');
  return out;
}

extension JsonRead on Map<Object?, Object?> {
  /// The text at [key], or null (noted when it's there but not text).
  String? str(String key) => switch (this[key]) {
    final String v => v,
    null => null,
    _ => _bad(key, 'not text'),
  };

  /// The string at [key] when it isn't empty, else [fallback].
  String text(String key, String fallback) => switch (this[key]) {
    final String v when v.isNotEmpty => v,
    null || String() => fallback,
    _ => _bad(key, 'not text') ?? fallback,
  };

  /// The true/false at [key], or null (noted when it's something else).
  bool? flag(String key) => switch (this[key]) {
    final bool v => v,
    null => null,
    _ => _bad(key, 'not true/false'),
  };

  /// The number at [key] (a string holding one counts), or null (noted when it isn't one).
  num? number(String key) {
    final v = this[key];
    return toNum(v) ?? (v == null ? null : _bad(key, 'not a number'));
  }

  /// The number at [key], rounded to a whole one.
  int? integer(String key) => number(key)?.round();

  /// The list at [key], or an empty one (noted when it's something else).
  List<Object?> list(String key) => switch (this[key]) {
    final List<Object?> v => v,
    null => const [],
    _ => _bad(key, 'not a list') ?? const [],
  };

  /// The maps in the list at [key]; anything else in it is skipped (and noted).
  Iterable<Map<Object?, Object?>> maps(String key) {
    final all = list(key);
    final out = all.whereType<Map<Object?, Object?>>();
    if (out.length != all.length) noteBad(key, 'skipped ${all.length - out.length} entries that are not records');
    return out;
  }

  /// The non-empty strings in the list at [key].
  List<String> strs(String key) => [
    for (final x in list(key))
      if (x is String && x.isNotEmpty) x,
  ];

  /// The record at [key], or null (noted when it's something else).
  Map<Object?, Object?>? obj(String key) => switch (this[key]) {
    final Map<Object?, Object?> v => v,
    null => null,
    _ => _bad(key, 'not a record'),
  };

  /// The string at [key] when it's one of [allowed], else [fallback]. A value
  /// that is neither empty nor [fallback] itself is noted.
  String oneOf(String key, Iterable<String> allowed, String fallback) {
    final v = this[key];
    if (v is String && allowed.contains(v)) return v;
    if (v != null && v != '' && v != fallback) noteBad(key, v is String ? 'unknown value "$v"' : 'not text');
    return fallback;
  }

  /// Notes [problem] with [key]; returns null so a read can fall back.
  T? _bad<T>(String key, String problem) {
    noteBad(key, problem);
    return null;
  }
}
