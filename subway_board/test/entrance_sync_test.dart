import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:subwayboard/ui/motion.dart';

/// Calls [Entrance.sync] on every build, like a page does.
class _Page extends StatefulWidget {
  final int epoch;
  final void Function(int? seen, AnimationController intro) built;
  const _Page(this.epoch, this.built);
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with SingleTickerProviderStateMixin {
  late final _intro = AnimationController(vsync: this, duration: Entrance.total, value: 1);
  int? _seen = 0;
  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _seen = Entrance.sync(context, _intro, seen: _seen, epoch: widget.epoch);
    widget.built(_seen, _intro);
    return const SizedBox();
  }
}

void main() {
  late int? seen;
  late AnimationController intro;
  void built(int? s, AnimationController c) {
    seen = s;
    intro = c;
  }

  Widget page(int epoch, {required bool ticking}) => TickerMode(enabled: ticking, child: _Page(epoch, built));

  testWidgets('a page on its way out keeps its rows, then replays when shown again', (t) async {
    await t.pumpWidget(page(0, ticking: true));
    expect(intro.value, 1);

    await t.pumpWidget(page(1, ticking: false)); // the tab switch, seen by the leaving page
    expect(intro.value, 1, reason: 'rows stay put while the page fades out');
    expect(seen, 0);

    await t.pumpWidget(page(1, ticking: true)); // shown again
    expect(seen, 1);
    expect(intro.value, 0, reason: 'the entrance starts over');
    await t.pumpAndSettle();
    expect(intro.value, 1);
  });
}
