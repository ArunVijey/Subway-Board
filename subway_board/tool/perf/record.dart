// Records Flutter frame timings (Flutter.Frame extension events) and the
// "save: encode" / "widget: snapshot" timeline spans from a profile build.
// usage: dart run tool/perf/record.dart <ws-uri> <seconds> <out.json>
// See BASELINE.md for how to get the ws-uri from a profile build.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

Future<void> main(List<String> args) async {
  final svc = await vmServiceConnectUri(args[0]);
  final secs = int.parse(args[1]);
  await svc.setVMTimelineFlags(['Dart', 'Embedder', 'GC']);
  await svc.clearVMTimeline();
  final frames = <Map<String, dynamic>>[];
  await svc.streamListen(EventStreams.kExtension);
  final sub = svc.onExtensionEvent.listen((e) {
    if (e.extensionKind == 'Flutter.Frame') frames.add(Map<String, dynamic>.from(e.extensionData!.data));
  });
  stdout.writeln('recording ${secs}s');
  await Future<void>.delayed(Duration(seconds: secs));
  await sub.cancel();
  final tl = await svc.getVMTimeline();
  final spans = <String, List<double>>{};
  final begins = <String, int>{};
  for (final ev in tl.traceEvents ?? const <TimelineEvent>[]) {
    final j = ev.json!;
    final name = j['name'] as String?;
    if (name == null || !(name.startsWith('save:') || name.startsWith('widget:') || name.startsWith('load:'))) continue;
    final ph = j['ph'];
    final ts = j['ts'] as int;
    if (ph == 'X') {
      spans.putIfAbsent(name, () => []).add((j['dur'] as int) / 1000);
    } else if (ph == 'B') {
      begins['$name/${j['tid']}'] = ts;
    } else if (ph == 'E') {
      final b = begins.remove('$name/${j['tid']}');
      if (b != null) spans.putIfAbsent(name, () => []).add((ts - b) / 1000);
    }
  }
  File(
    args[2],
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert({'seconds': secs, 'frames': frames, 'spans': spans}));
  stdout.writeln('frames ${frames.length}, spans ${spans.map((k, v) => MapEntry(k, v.length))}');
  await svc.dispose();
}
