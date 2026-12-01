import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Every piece of text uses a named style from the type scale (Typo in
// lib/ui/theme.dart; docs/typography-2.9). Before 2.9 the app had 101
// different text styles, many a pixel apart. A one-off cond()/inter() call
// brings that back, so only these sites may size text themselves, each
// because its size follows something else.
const _allowed = {
  'lib/ui/theme.dart', // the scale itself
  'lib/ui/widgets.dart', // LineBadge: the letter is sized to the badge
  'lib/ui/accent.dart', // the accent preview: a miniature of the live row
};

void main() {
  test('text sizes come from the type scale', () {
    final call = RegExp(r'(^|[^\w.])(cond|inter)\(');
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || _allowed.contains(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (call.hasMatch(lines[i].split('//').first)) hits.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(hits, isEmpty, reason: 'Use a Typo style (theme.dart) instead of cond()/inter() with a size');
  });
}
