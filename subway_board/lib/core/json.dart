// Typed reads from decoded JSON. Saved data comes from older versions, the
// web app and hand-edited backups, so any value may be missing or the wrong
// type: each read returns null (or an empty list) instead of throwing.

/// A number, or a string holding one.
num? toNum(Object? v) => v is num ? v : (v is String ? num.tryParse(v) : null);

extension JsonRead on Map<dynamic, dynamic> {
  String? str(String key) => switch (this[key]) {
    final String v => v,
    _ => null,
  };

  /// The string at [key] when it isn't empty, else [fallback].
  String text(String key, String fallback) => switch (this[key]) {
    final String v when v.isNotEmpty => v,
    _ => fallback,
  };

  bool? flag(String key) => switch (this[key]) {
    final bool v => v,
    _ => null,
  };

  num? number(String key) => toNum(this[key]);

  int? integer(String key) => toNum(this[key])?.round();

  List<dynamic> list(String key) => switch (this[key]) {
    final List<dynamic> v => v,
    _ => const [],
  };

  /// The maps in the list at [key]; anything else in it is skipped.
  Iterable<Map<dynamic, dynamic>> maps(String key) => list(key).whereType<Map<dynamic, dynamic>>();

  /// The non-empty strings in the list at [key].
  List<String> strs(String key) => [
    for (final x in list(key))
      if (x is String && x.isNotEmpty) x,
  ];

  Map<dynamic, dynamic>? obj(String key) => switch (this[key]) {
    final Map<dynamic, dynamic> v => v,
    _ => null,
  };

  /// The string at [key] when it's one of [allowed], else [fallback].
  String oneOf(String key, Iterable<String> allowed, String fallback) => switch (this[key]) {
    final String v when allowed.contains(v) => v,
    _ => fallback,
  };
}
