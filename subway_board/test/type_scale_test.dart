import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/ui/tasks.dart';
import 'package:subwayboard/ui/theme.dart';

// Every piece of text uses a named style from the type scale (Typo in
// lib/ui/theme.dart; docs/typography-2.9). Before 2.9 the app had 101
// different text styles, many a pixel apart. A one-off cond()/inter() call or
// a raw fontSize brings that back, so only these files may size text
// themselves, each because its size follows something else.
const _allowed = {
  'lib/ui/theme.dart', // the scale itself
  'lib/ui/widgets.dart', // LineBadge: the letter is sized to the badge
  'lib/ui/accent.dart', // the accent preview: a miniature of the live row
};

/// Every line in lib/ outside [_allowed] that matches [re] (comments ignored),
/// unless the line says why with a `// type-scale: <reason>` note.
List<String> _offenders(RegExp re) {
  final hits = <String>[];
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    final path = f.path.replaceAll(r'\', '/');
    if (!path.endsWith('.dart') || _allowed.contains(path)) continue;
    final lines = f.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].contains('// type-scale:')) continue;
      if (re.hasMatch(lines[i].split('//').first)) hits.add('$path:${i + 1}: ${lines[i].trim()}');
    }
  }
  return hits;
}

void main() {
  test('text sizes come from the type scale', () {
    expect(
      _offenders(RegExp(r'(^|[^\w.])(cond|inter)\(')),
      isEmpty,
      reason: 'Use a Typo style (theme.dart) instead of cond()/inter() with a size',
    );
  });

  test('no raw font sizes outside the scale', () {
    // LineBadge(…, fontSize: n) sizes the letter to its badge, so it's fine.
    final raw = RegExp(r'\bfontSize:');
    final hits = _offenders(raw).where((h) => !h.contains('LineBadge(')).toList();
    expect(
      hits,
      isEmpty,
      reason:
          'Use a Typo style (theme.dart). If the size really follows something '
          'else (an emoji sized to its tile), add `// type-scale: <why>` to the line',
    );
  });

  test('Material text roles all map onto the scale', () {
    // Typo.material() must fill every role, or Material falls back to its own
    // style for the missing one.
    final t = Typo.material();
    final roles = {
      'displayLarge': t.displayLarge, 'displayMedium': t.displayMedium, 'displaySmall': t.displaySmall, //
      'headlineLarge': t.headlineLarge, 'headlineMedium': t.headlineMedium, 'headlineSmall': t.headlineSmall,
      'titleLarge': t.titleLarge, 'titleMedium': t.titleMedium, 'titleSmall': t.titleSmall,
      'bodyLarge': t.bodyLarge, 'bodyMedium': t.bodyMedium, 'bodySmall': t.bodySmall,
      'labelLarge': t.labelLarge, 'labelMedium': t.labelMedium, 'labelSmall': t.labelSmall,
    };
    for (final MapEntry(:key, :value) in roles.entries) {
      expect(value?.fontSize, isNotNull, reason: '$key is missing from Typo.material()');
      expect(value?.fontFamily, anyOf('BarlowCondensed', 'Inter'), reason: key);
      expect(value?.color, isNull, reason: '$key: no colour, so the theme keeps its own');
    }
  });

  test('upper-case labels are spoken as words', () {
    expect(spoken('TO DO · 3'), 'To do, 3');
    expect(spoken('INCOME VS SPENDING'), 'Income vs spending');
    expect(spoken(''), '');
  });

  testWidgets('section heads are TalkBack headings, said in words', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: PalScope(
          pal: Pal.dark,
          child: Material(child: GroupHead('TO DO', count: 3)),
        ),
      ),
    );
    expect(find.bySemanticsLabel('To do, 3'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('To do, 3')), matchesSemantics(isHeader: true, label: 'To do, 3'));
    handle.dispose();
  });
}
