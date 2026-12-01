// Turns recordings from record.dart into the table in BASELINE.md.
// usage: dart run tool/perf/summarise.dart <run.json>...
// A frame is over budget when its build or raster time passes one 120 Hz
// frame (8.33 ms). Hitch time is how far past budget those frames ran, per
// second of recording: Apple calls under 5 ms/s good and over 10 critical.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

const _budgetMs = 1000 / 120;

double _pct(List<double> v, int p) {
  final s = [...v]..sort();
  return s[math.min(s.length - 1, (p / 100 * (s.length - 1)).round())];
}

String _row(List<double> v) => [
  50,
  90,
  99,
].map((p) => _pct(v, p).toStringAsFixed(1)).followedBy([v.reduce(math.max).toStringAsFixed(1)]).join(' / ');

void main(List<String> args) {
  stdout.writeln('| run | frames | build p50/p90/p99/max ms | raster p50/p90/p99/max ms | over budget | hitch ms/s |');
  stdout.writeln('|---|---|---|---|---|---|');
  for (final path in args) {
    final d = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final secs = (d['seconds'] as num).toDouble();
    final frames = (d['frames'] as List).cast<Map<String, dynamic>>();
    final build = [for (final f in frames) (f['build'] as num) / 1000];
    final raster = [for (final f in frames) (f['raster'] as num) / 1000];
    final worst = [for (var i = 0; i < frames.length; i++) math.max(build[i], raster[i])];
    final over = worst.where((w) => w > _budgetMs).length;
    final hitch = worst.fold<double>(0, (a, w) => a + math.max(0, w - _budgetMs)) / secs;
    final name = path.split(RegExp(r'[\\/]')).last.replaceAll('.json', '');
    stdout.writeln(
      '| $name | ${frames.length} | ${_row(build)} | ${_row(raster)} | '
      '$over (${(100 * over / frames.length).toStringAsFixed(1)}%) | ${hitch.toStringAsFixed(1)} |',
    );
  }
}
