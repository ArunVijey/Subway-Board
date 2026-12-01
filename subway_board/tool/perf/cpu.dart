// Samples the UI isolate's CPU in a profile build and lists where the time
// went: the app's own functions by inclusive time (they and what they call).
// usage: dart run tool/perf/cpu.dart <ws-uri> <seconds> [top]
import 'dart:io';

import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

Future<void> main(List<String> args) async {
  final svc = await vmServiceConnectUri(args[0]);
  final secs = int.parse(args[1]);
  final top = args.length > 2 ? int.parse(args[2]) : 25;
  // Off by default in profile builds; DevTools turns it on the same way.
  await svc.setFlag('profiler', 'true');
  final vm = await svc.getVM();
  final main = vm.isolates!.firstWhere((i) => i.name == 'main');
  await svc.clearCpuSamples(main.id!);
  final t0 = (await svc.getVMTimelineMicros()).timestamp!;
  stdout.writeln('sampling ${secs}s');
  await Future<void>.delayed(Duration(seconds: secs));
  final t1 = (await svc.getVMTimelineMicros()).timestamp!;
  final cpu = await svc.getCpuSamples(main.id!, t0, t1 - t0);
  final fns = cpu.functions!;
  String name(int i) {
    final f = fns[i];
    final fn = f.function;
    final url = f.resolvedUrl ?? '';
    final n = fn is FuncRef ? _qualified(fn) : (fn is NativeFunction ? fn.name! : '$fn');
    return _isApp(url) ? '$n  (${url.split('/').last})' : n;
  }

  final inclusive = <int, int>{}, self = <int, int>{};
  for (final s in cpu.samples!) {
    final stack = s.stack!;
    if (stack.isEmpty) continue;
    self[stack.first] = (self[stack.first] ?? 0) + 1;
    for (final i in stack.toSet()) {
      inclusive[i] = (inclusive[i] ?? 0) + 1;
    }
  }
  final period = cpu.samplePeriod! / 1000; // ms per sample
  final total = cpu.samples!.length;
  stdout.writeln('$total samples (${(total * period).toStringAsFixed(0)} ms of CPU on the UI isolate)');
  void list(String title, Map<int, int> m, bool Function(int) keep) {
    stdout.writeln('\n$title');
    final rows = m.entries.where((e) => keep(e.key)).toList()..sort((a, b) => b.value.compareTo(a.value));
    for (final e in rows.take(top)) {
      stdout.writeln('${(e.value * period).toStringAsFixed(1).padLeft(8)} ms  ${name(e.key)}');
    }
  }

  list('app functions, inclusive', inclusive, (i) => _isApp(fns[i].resolvedUrl ?? ''));
  list('everything, self', self, (_) => true);
  await svc.dispose();
}

/// The app's own code: its lib folder (profile builds give file: URLs).
bool _isApp(String url) => url.contains('/subway_board/lib/') || url.startsWith('package:subwayboard/');

String _qualified(FuncRef f) {
  final o = f.owner;
  final owner = o is ClassRef ? '${o.name}.' : (o is FuncRef ? '${_qualified(o)}.' : '');
  return '$owner${f.name}';
}
