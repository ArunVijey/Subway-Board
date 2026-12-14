// Code-quality numbers for the Subway Board source: size, long functions,
// catch sites, `dynamic` and casts, notifyListeners() calls, how widgets
// watch AppState, Kotlin size and tests, and (when given) test coverage.
//
// Run it through metrics.ps1, which also runs the tests with coverage. Direct:
//   cd tool/quality; dart run metrics.dart --root ../.. [--lcov ../../coverage/lcov.info]
//     [--tests ../../coverage/tests.json] [--out results.json] [--compare old.json] [--list]
//   dart run metrics.dart --root ../.. --gate   (check.sh: fails on a function over 80 lines
//     or a lib file over 1,000)
//
// Every number comes from the parsed source (package:analyzer), so comments
// and strings never count.
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

/// Functions at least this long are "long" (the old measure).
const longLines = 100;

/// The target for step 5: no function longer than this.
const targetLines = 80;

/// The longest a lib file may be (check.sh's gate).
const maxFileLines = 1000;

/// Long on purpose: the demo data and the icon path parser are tables, not logic.
const gateExceptions = {'seedDemoMoney', 'parseSvgPath'};

/// The state class whose watchers are counted.
const stateClass = 'AppState';

class Fn {
  Fn(this.file, this.line, this.name, this.lines);
  final String file;
  final int line;
  final String name;
  final int lines;
  Map<String, Object> toJson() => {'file': file, 'line': line, 'name': name, 'lines': lines};
}

class Catch {
  Catch(this.file, this.line, {required this.empty, required this.commented, required this.onType});
  final String file;
  final int line;
  final bool empty;
  final bool commented;
  final String? onType;
  Map<String, Object?> toJson() => {'file': file, 'line': line, 'empty': empty, 'commented': commented, 'on': onType};
}

class Site {
  Site(this.file, this.line, this.owner);
  final String file;
  final int line;
  final String owner;
  Map<String, Object> toJson() => {'file': file, 'line': line, 'owner': owner};
}

class Collector extends RecursiveAstVisitor<void> {
  Collector(this.file, this.lineInfo);
  final String file;
  final LineInfo lineInfo;

  final fns = <Fn>[];
  final catches = <Catch>[];
  final casts = <int>[];
  final notifies = <int>[];
  final watches = <Site>[];
  final selects = <Site>[];

  int _line(int offset) => lineInfo.getLocation(offset).lineNumber;

  void _fn(AstNode node, Token start, String name) {
    final lines = _line(node.end) - _line(start.offset) + 1;
    fns.add(Fn(file, _line(start.offset), name, lines));
  }

  String _owner(AstNode node) {
    final cls = node.thisOrAncestorOfType<ClassDeclaration>();
    if (cls != null) return cls.namePart.typeName.lexeme;
    final ext = node.thisOrAncestorOfType<ExtensionDeclaration>();
    if (ext != null) return 'extension ${ext.name?.lexeme ?? ''}'.trim();
    final fn = node.thisOrAncestorOfType<FunctionDeclaration>();
    return fn?.name.lexeme ?? '(top level)';
  }

  String _qualified(AstNode node, String name) {
    final cls = node.parent?.thisOrAncestorOfType<ClassDeclaration>();
    if (cls != null) return '${cls.namePart.typeName.lexeme}.$name';
    final ext = node.parent?.thisOrAncestorOfType<ExtensionDeclaration>();
    if (ext != null) return '${ext.name?.lexeme ?? 'extension'}.$name';
    final mixin = node.parent?.thisOrAncestorOfType<MixinDeclaration>();
    if (mixin != null) return '${mixin.name.lexeme}.$name';
    return name;
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _fn(node, node.firstTokenAfterCommentAndMetadata, _qualified(node, node.name.lexeme));
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _fn(node, node.firstTokenAfterCommentAndMetadata, _qualified(node, node.name.lexeme));
    super.visitMethodDeclaration(node);
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    final type = node.typeName?.name ?? 'new';
    final name = node.name == null ? type : '$type.${node.name!.lexeme}';
    _fn(node, node.firstTokenAfterCommentAndMetadata, name);
    super.visitConstructorDeclaration(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    final block = node.body;
    final empty = block.statements.isEmpty;
    final commented = block.rightBracket.precedingComments != null || block.leftBracket.next?.precedingComments != null;
    catches.add(
      Catch(file, _line(node.offset), empty: empty, commented: commented, onType: node.exceptionType?.toSource()),
    );
    super.visitCatchClause(node);
  }

  @override
  void visitAsExpression(AsExpression node) {
    casts.add(_line(node.offset));
    super.visitAsExpression(node);
  }

  bool _isState(TypeArgumentList? args) =>
      args != null && args.arguments.isNotEmpty && args.arguments.first.toSource() == stateClass;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final name = node.methodName.name;
    if (name == 'notifyListeners') notifies.add(_line(node.offset));
    if (name == 'watch' && _isState(node.typeArguments)) {
      watches.add(Site(file, _line(node.offset), _owner(node)));
    }
    if (name == 'select' && _isState(node.typeArguments)) {
      selects.add(Site(file, _line(node.offset), _owner(node)));
    }
    if (name == 'of' && node.target?.toSource() == 'Provider' && _isState(node.typeArguments)) {
      final listenFalse = node.argumentList.arguments.any(
        (a) => a is NamedArgument && a.name.lexeme == 'listen' && a.argumentExpression.toSource() == 'false',
      );
      if (!listenFalse) watches.add(Site(file, _line(node.offset), _owner(node)));
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.type;
    if (_isState(type.typeArguments)) {
      final t = type.name.lexeme;
      if (t == 'Consumer') watches.add(Site(file, _line(node.offset), _owner(node)));
      if (t == 'Selector') selects.add(Site(file, _line(node.offset), _owner(node)));
    }
    super.visitInstanceCreationExpression(node);
  }
}

/// Counts `dynamic` used as a type: every `dynamic` keyword token (comments
/// and strings are never tokens of their own).
int countDynamic(CompilationUnit unit) {
  var n = 0;
  for (Token? t = unit.beginToken; t != null && !t.isEof; t = t.next) {
    if (t.lexeme == 'dynamic') n++;
  }
  return n;
}

List<File> dartFiles(Directory dir) =>
    dir.existsSync()
          ? dir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
          : <File>[]
      ..sort((a, b) => a.path.compareTo(b.path));

String rel(String root, String path) {
  var p = path.substring(root.length).replaceAll(r'\', '/');
  while (p.startsWith('/')) {
    p = p.substring(1);
  }
  return p;
}

int lineCount(File f) {
  final s = f.readAsStringSync();
  if (s.isEmpty) return 0;
  return '\n'.allMatches(s).length + (s.endsWith('\n') ? 0 : 1);
}

Map<String, Object?> kotlin(String root) {
  final dir = Directory('$root/android/app/src');
  final files = dir.existsSync()
      ? dir.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.kt')).toList()
      : <File>[];
  bool isTest(File f) {
    final p = f.path.replaceAll(r'\', '/');
    return p.contains('/src/test/') || p.contains('/src/androidTest/');
  }

  final main = files.where((f) => !isTest(f)).toList();
  final tests = files.where(isTest).toList();
  final testFns = tests.fold<int>(0, (n, f) => n + RegExp(r'@Test\b').allMatches(f.readAsStringSync()).length);
  final catchRe = RegExp(r'\bcatch\s*\(');
  return {
    'files': main.length,
    'lines': main.fold<int>(0, (n, f) => n + lineCount(f)),
    'catchSites': main.fold<int>(0, (n, f) => n + catchRe.allMatches(f.readAsStringSync()).length),
    'testFiles': tests.length,
    'tests': testFns,
  };
}

/// Line coverage from an lcov file: total and per file.
Map<String, Object?>? coverage(String? path, String root) {
  if (path == null || !File(path).existsSync()) return null;
  final perFile = <String, List<int>>{};
  String? current;
  var lf = 0, lh = 0;
  for (final line in File(path).readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      current = line.substring(3).replaceAll(r'\', '/');
      final i = current.indexOf('lib/');
      if (i >= 0) current = current.substring(i);
    } else if (line.startsWith('LF:')) {
      lf = int.parse(line.substring(3));
    } else if (line.startsWith('LH:')) {
      lh = int.parse(line.substring(3));
    } else if (line == 'end_of_record' && current != null) {
      perFile[current] = [lf, lh];
    }
  }
  // Files under lib/ that no test loaded at all count as 0 % covered.
  final found = perFile.values.fold<int>(0, (n, v) => n + v[0]);
  final hit = perFile.values.fold<int>(0, (n, v) => n + v[1]);
  final libFiles = dartFiles(Directory('$root/lib')).map((f) => rel(root, f.path)).toSet();
  final untouched = libFiles.difference(perFile.keys.toSet()).toList()..sort();
  final rows = perFile.entries.map((e) => {'file': e.key, 'lines': e.value[0], 'hit': e.value[1]}).toList()
    ..sort((a, b) => (a['file']! as String).compareTo(b['file']! as String));
  return {
    'linesFound': found,
    'linesHit': hit,
    'percent': found == 0 ? 0 : double.parse((100 * hit / found).toStringAsFixed(1)),
    'filesNotLoaded': untouched,
    'files': rows,
  };
}

/// Test results from `flutter test --file-reporter json:<path>`.
Map<String, int>? tests(String? path) {
  if (path == null || !File(path).existsSync()) return null;
  var passed = 0, failed = 0, skipped = 0;
  final hidden = <int>{};
  final skippedIds = <int>{};
  for (final line in File(path).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      continue; // not one of the reporter's lines
    }
    if (e is! Map<String, Object?>) continue;
    if (e['type'] == 'testStart') {
      final t = e['test'];
      if (t is Map<String, Object?>) {
        final id = t['id'];
        final meta = t['metadata'];
        if (id is int && meta is Map<String, Object?> && meta['skip'] == true) skippedIds.add(id);
      }
    }
    if (e['type'] != 'testDone') continue;
    final id = e['testID'];
    if (e['hidden'] == true) {
      if (id is int) hidden.add(id);
      continue;
    }
    if (e['skipped'] == true || skippedIds.contains(id)) {
      skipped++;
    } else if (e['result'] == 'success') {
      passed++;
    } else {
      failed++;
    }
  }
  return {'passed': passed, 'failed': failed, 'skipped': skipped};
}

void main(List<String> args) {
  String? opt(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final root = Directory(opt('--root') ?? '.').absolute.path.replaceAll(r'\', '/').replaceAll(RegExp(r'/\.$'), '');
  final list = args.contains('--list');

  final fns = <Fn>[];
  final catches = <Catch>[];
  final watches = <Site>[];
  final selects = <Site>[];
  var dartLines = 0, casts = 0, notifies = 0, dyn = 0;
  final castsByFile = <String, int>{};
  final dynByFile = <String, int>{};
  final libFiles = dartFiles(Directory('$root/lib'));
  for (final f in libFiles) {
    final path = rel(root, f.path);
    final parsed = parseFile(path: f.absolute.path, featureSet: FeatureSet.latestLanguageVersion());
    final c = Collector(path, parsed.lineInfo);
    parsed.unit.accept(c);
    dartLines += lineCount(f);
    fns.addAll(c.fns);
    catches.addAll(c.catches);
    watches.addAll(c.watches);
    selects.addAll(c.selects);
    casts += c.casts.length;
    notifies += c.notifies.length;
    final d = countDynamic(parsed.unit);
    dyn += d;
    if (c.casts.isNotEmpty) castsByFile[path] = c.casts.length;
    if (d > 0) dynByFile[path] = d;
  }
  final testLines = dartFiles(Directory('$root/test')).fold<int>(0, (n, f) => n + lineCount(f));
  final testFiles = dartFiles(Directory('$root/test')).where((f) => f.path.endsWith('_test.dart')).length;

  fns.sort((a, b) => b.lines.compareTo(a.lines));
  final long = fns.where((f) => f.lines >= longLines).toList();
  final overTarget = fns.where((f) => f.lines > targetLines).toList();
  final catchesByFile = <String, int>{};
  for (final c in catches) {
    catchesByFile[c.file] = (catchesByFile[c.file] ?? 0) + 1;
  }
  Map<String, int> sorted(Map<String, int> m) =>
      Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  final watcherOwners = watches.map((w) => '${w.file}#${w.owner}').toSet();
  final selectOwners = selects.map((w) => '${w.file}#${w.owner}').toSet();

  final result = <String, Object?>{
    'measuredAt': DateTime.now().toIso8601String(),
    'git': _git(root),
    'dart': {
      'libFiles': libFiles.length,
      'libLines': dartLines,
      'testFiles': testFiles,
      'testLines': testLines,
      'functions': fns.length,
      'functions100plus': long.length,
      'functionsOver80': overTarget.length,
      'longestFunction': fns.isEmpty ? null : fns.first.toJson(),
      'catchSites': catches.length,
      'catchEmpty': catches.where((c) => c.empty).length,
      'catchEmptyUncommented': catches.where((c) => c.empty && !c.commented).length,
      'catchWithoutOn': catches.where((c) => c.onType == null).length,
      'dynamic': dyn,
      'casts': casts,
      'notifyListeners': notifies,
      'watchCalls': watches.length,
      'watchingWidgets': watcherOwners.length,
      'selectCalls': selects.length,
      'selectingWidgets': selectOwners.length,
    },
    'kotlin': kotlin(root),
    'tests': tests(opt('--tests')),
    'coverage': coverage(opt('--lcov'), root),
    'detail': {
      'functionsOver80': [for (final f in overTarget) f.toJson()],
      'catchSites': [for (final c in catches) c.toJson()],
      'catchesByFile': sorted(catchesByFile),
      'castsByFile': sorted(castsByFile),
      'dynamicByFile': sorted(dynByFile),
      'watchers': [for (final w in watches) w.toJson()],
      'selects': [for (final s in selects) s.toJson()],
    },
  };

  // check.sh: no function over [targetLines] (but the two known data tables)
  // and no lib file over [maxFileLines].
  if (args.contains('--gate')) {
    final bad = [
      for (final f in overTarget)
        if (!gateExceptions.contains(f.name)) '${f.file}:${f.line} ${f.name} is ${f.lines} lines (max $targetLines)',
      for (final f in libFiles)
        if (lineCount(f) > maxFileLines) '${rel(root, f.path)} is ${lineCount(f)} lines (max $maxFileLines)',
    ];
    for (final b in bad) {
      stderr.writeln(b);
    }
    stdout.writeln(bad.isEmpty ? 'size gate: ok' : 'size gate: ${bad.length} over');
    exitCode = bad.isEmpty ? 0 : 1;
    return;
  }

  final out = opt('--out');
  if (out != null) {
    File(out).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(result)}\n');
  }
  final compare = opt('--compare');
  final old = compare != null && File(compare).existsSync()
      ? jsonDecode(File(compare).readAsStringSync()) as Map<String, Object?>
      : null;
  _print(result, old, list: list);
}

String _git(String root) {
  try {
    final r = Process.runSync('git', ['describe', '--tags', '--always', '--dirty'], workingDirectory: root);
    return (r.stdout as String).trim();
  } on ProcessException {
    return '?';
  }
}

Object? _at(Map<String, Object?>? m, String path) {
  Object? v = m;
  for (final k in path.split('.')) {
    if (v is! Map<String, Object?>) return null;
    v = v[k];
  }
  return v;
}

void _print(Map<String, Object?> r, Map<String, Object?>? old, {required bool list}) {
  final rows = <(String, String)>[
    ('Dart lines (lib)', 'dart.libLines'),
    ('Dart files (lib)', 'dart.libFiles'),
    ('Dart test lines', 'dart.testLines'),
    ('Functions of $longLines+ lines', 'dart.functions100plus'),
    ('Functions over $targetLines lines', 'dart.functionsOver80'),
    ('Catch sites', 'dart.catchSites'),
    ('  empty', 'dart.catchEmpty'),
    ('  empty, no comment', 'dart.catchEmptyUncommented'),
    ('  without an on-type', 'dart.catchWithoutOn'),
    ('`dynamic`', 'dart.dynamic'),
    ('Casts (`as`)', 'dart.casts'),
    ('notifyListeners() calls', 'dart.notifyListeners'),
    ('Whole-$stateClass watch calls', 'dart.watchCalls'),
    ('Widgets watching all of $stateClass', 'dart.watchingWidgets'),
    ('select calls', 'dart.selectCalls'),
    ('Kotlin lines (main)', 'kotlin.lines'),
    ('Kotlin catch sites', 'kotlin.catchSites'),
    ('Kotlin tests', 'kotlin.tests'),
    ('Dart tests passed', 'tests.passed'),
    ('Dart tests failed', 'tests.failed'),
    ('Dart tests skipped', 'tests.skipped'),
    ('Line coverage %', 'coverage.percent'),
    ('Lib files not loaded by any test', 'coverage.filesNotLoaded'),
  ];
  stdout.writeln('Subway Board code quality @ ${r['git']}${old == null ? '' : '  (vs ${old['git']})'}');
  for (final (label, key) in rows) {
    final v = _at(r, key);
    if (v == null) continue;
    final shown = v is List ? v.length : v;
    var line = '  ${label.padRight(38)} ${'$shown'.padLeft(8)}';
    final o = _at(old, key);
    if (o != null) {
      final os = o is List ? o.length : o;
      if (shown is num && os is num) {
        final d = shown - os;
        line += '   was ${'$os'.padLeft(7)}  ${d == 0 ? '' : (d > 0 ? '+' : '')}${d == 0 ? '=' : _fmt(d)}';
      }
    }
    stdout.writeln(line);
  }
  final longest = _at(r, 'dart.longestFunction');
  if (longest is Map<String, Object?>) {
    stdout.writeln('  longest: ${longest['name']} (${longest['lines']} lines) ${longest['file']}:${longest['line']}');
  }
  if (!list) return;
  stdout.writeln('\nFunctions over $targetLines lines:');
  for (final f in (_at(r, 'detail.functionsOver80')! as List).cast<Map<String, Object?>>()) {
    stdout.writeln('  ${'${f['lines']}'.padLeft(4)}  ${f['name']}  ${f['file']}:${f['line']}');
  }
  stdout.writeln('\nCatch sites by file:');
  for (final e in (_at(r, 'detail.catchesByFile')! as Map<String, Object?>).entries) {
    stdout.writeln('  ${'${e.value}'.padLeft(4)}  ${e.key}');
  }
  stdout.writeln('\nEmpty catch blocks:');
  for (final c in (_at(r, 'detail.catchSites')! as List).cast<Map<String, Object?>>()) {
    if (c['empty'] == true) {
      stdout.writeln('  ${c['file']}:${c['line']}${c['commented'] == true ? '  (has a comment)' : ''}');
    }
  }
  stdout.writeln('\nWidgets watching all of $stateClass:');
  for (final w in (_at(r, 'detail.watchers')! as List).cast<Map<String, Object?>>()) {
    stdout.writeln('  ${w['owner']}  ${w['file']}:${w['line']}');
  }
  final cov = _at(r, 'coverage.files');
  if (cov is List) {
    stdout.writeln('\nLeast-covered lib files (lines missed):');
    final rows = cov.cast<Map<String, Object?>>().toList()
      ..sort(
        (a, b) => ((b['lines']! as int) - (b['hit']! as int)).compareTo((a['lines']! as int) - (a['hit']! as int)),
      );
    for (final f in rows.take(25)) {
      final lines = f['lines']! as int, hit = f['hit']! as int;
      final pct = lines == 0 ? 100 : 100 * hit / lines;
      stdout.writeln('  ${'${lines - hit}'.padLeft(5)} missed  ${pct.toStringAsFixed(0).padLeft(3)}%  ${f['file']}');
    }
    final notLoaded = _at(r, 'coverage.filesNotLoaded');
    if (notLoaded is List && notLoaded.isNotEmpty) {
      stdout.writeln('\nLib files no test loads:');
      for (final f in notLoaded) {
        stdout.writeln('  $f');
      }
    }
  }
}

String _fmt(num d) => d is double ? d.toStringAsFixed(1) : '$d';
