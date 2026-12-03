// One departure on the board: the row, its live tag and its join chip.
part of 'board.dart';

/// TalkBack's name for the row action that keeps a just-ended event going.
const _kStillGoingAction = 'Still going? Add 30 minutes';

/// "Still going? · +30 min" on an event that ended in the last 30 minutes:
/// one tap and it ends 30 minutes later (live again). Twice at most.
class StillGoingChip extends StatelessWidget {
  final Event ev;
  const StillGoingChip({super.key, required this.ev});
  @override
  Widget build(BuildContext context) => SuggestChip(
    key: ValueKey('still-going-${ev.id}'),
    dense: true,
    count: 'still-going',
    countFor: ev.id,
    icon: Icons.more_time_rounded,
    text: 'Still going? · +30 min',
    semantics: 'Still going? Add 30 minutes to ${ev.title}',
    onTap: () {
      tick();
      context.read<AppState>().stillGoing(ev);
    },
  );
}

/// At most this share of the row's spare width goes to the right-hand column
/// (time, amount), so the title always keeps the larger part.
const _kRightShare = .45;

/// One departure. Keyed by event id, so the countdown keeps its state and
/// rolls its digits on the 10 s refresh.
class BoardRow extends StatefulWidget {
  final Event ev;
  final int day0;
  final bool isToday, primaryLive, next;

  /// Already over (today's folded-away departures): shows when it ended.
  final bool done;
  final VoidCallback onTap;
  const BoardRow({
    super.key,
    required this.ev,
    required this.day0,
    required this.isToday,
    this.done = false,
    required this.primaryLive,
    required this.next,
    required this.onTap,
  });
  @override
  State<BoardRow> createState() => _BoardRowState();
}

class _BoardRowState extends State<BoardRow> with TickerProviderStateMixin {
  AnimationController? _glow;

  void _syncGlow() {
    final want = widget.primaryLive && !MediaQuery.disableAnimationsOf(context);
    if (want && _glow == null) {
      _glow = AnimationController(vsync: this, duration: Motion.glow)..repeat(reverse: true);
    } else if (!want && _glow != null) {
      _glow!.dispose();
      _glow = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncGlow();
  }

  @override
  void didUpdateWidget(BoardRow old) {
    super.didUpdateWidget(old);
    if (old.primaryLive != widget.primaryLive) _syncGlow();
  }

  @override
  void dispose() {
    _glow?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    final ev = widget.ev;
    final now = nowMs(), d0 = widget.day0;
    final live = widget.isToday && !ev.allDay && now >= ev.start && now <= ev.end;
    final primary = widget.primaryLive;
    final reduce = MediaQuery.disableAnimationsOf(context);

    final (n, u) = _countdown(now, live: live);
    final pct = live ? ((now - ev.start) / math.max(1, ev.end - ev.start)).clamp(0.0, 1.0) : 0.0;
    final when0 = ev.allDay
        ? 'All day'
        : ev.start < d0
        ? 'Since ${monthDay(ev.start)}'
        : fmtT(ev.start, use24h: app.use24h);
    // Made with a task: its tick rides on this row, and a bill shows its amount.
    final task = app.taskOfEvent(ev);
    final ticked = task != null && app.linkDone(task, dstr(math.max(ev.start, d0)));
    final when = task != null && task.isBill ? '$when0 · ${app.cash(task.amount)}${ticked ? ' paid' : ''}' : when0;

    final rowBg = primary
        ? pal.accent
        : widget.next
        ? pal.rowNext
        : pal.row;
    final fg = primary ? pal.onAccent : pal.text;
    final sub = primary ? pal.liveSub : pal.sub;

    // Just ended: "Still going? · +30 min" under the time.
    final going = widget.isToday && app.canStillGo(ev, now);
    final content = _content(
      app,
      task,
      ticked: ticked,
      live: live,
      going: going,
      fg: fg,
      sub: sub,
      when: when,
      n: n,
      u: u,
    );
    final row = _background(Stack(children: [content, if (live) ..._progress(pct)]), rowBg, reduce: reduce);

    // One announcement for the whole row (the texts inside would repeat it,
    // digit by digit for the countdown); a linked task's tick stays
    // reachable as an action on the row.
    return Semantics(
      button: true,
      label:
          '${ev.title}, $when, $n $u${task == null
              ? ''
              : ticked
              ? ', done'
              : ', to do'}',
      excludeSemantics: true,
      customSemanticsActions: task == null && !going
          ? null
          : {
              if (task != null)
                CustomSemanticsAction(
                  label: ticked ? (task.repeat.isEmpty ? 'Mark not done' : 'Done') : 'Complete',
                ): () =>
                    app.tickLinked(ev),
              if (going) const CustomSemanticsAction(label: _kStillGoingAction): () => app.stillGoing(ev),
            },
      child: Pressable(scale: .975, onTap: widget.onTap, child: row),
    );
  }

  /// Tick (for a linked task), line badge, texts and the countdown; the
  /// countdown never takes more than its share of the width.
  Widget _content(
    AppState app,
    Task? task, {
    required bool ticked,
    required bool live,
    required bool going,
    required Color fg,
    required Color sub,
    required String when,
    required String n,
    required String u,
  }) {
    final pal = Pal.of(context);
    final ev = widget.ev;
    final primary = widget.primaryLive;
    return Padding(
      padding: EdgeInsets.fromLTRB(task != null ? 9 : 20, 18, 20, 18),
      child: LayoutBuilder(
        builder: (context, box) {
          final maxRight = math.max(84.0, (box.maxWidth - (task != null ? 122.0 : 72.0)) * _kRightShare);
          return Row(
            children: [
              if (task != null) ...[
                TaskCheck(
                  done: ticked,
                  color: primary ? pal.onAccent : inkFor(hexColor(app.lineOf(ev.cat).color), pal),
                  size: 24,
                  onTap: () => app.tickLinked(ev),
                  label: ticked
                      ? (task.repeat.isEmpty ? 'Mark ${task.title} not done' : '${task.title}, done')
                      : 'Complete ${task.title}',
                ),
                const SizedBox(width: 2),
              ],
              LineBadge(app.lineOf(ev.cat), outline: primary),
              const SizedBox(width: 16),
              Expanded(
                child: _texts(live: live, ticked: ticked, going: going, fg: fg, sub: sub, when: when),
              ),
              const SizedBox(width: 16),
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: 60, maxWidth: maxRight),
                child: _count(n, u, ticked: ticked, sub: sub),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The row's background: the live glow breathing on the first live row,
  /// else its plain colour. The glow repaints only the row's yellow each
  /// frame; the text, badge and countdown on top are kept as a ready layer
  /// (RepaintBoundary).
  Widget _background(Widget row, Color rowBg, {required bool reduce}) {
    final pal = Pal.of(context);
    final glow = _glow;
    if (glow == null) return _RowBox(color: rowBg, rule: pal.rule, animate: !reduce, child: row);
    return AnimatedBuilder(
      animation: glow,
      builder: (_, child) => _RowBox(
        color: Color.lerp(pal.accent, pal.accentHi, Curves.easeInOutSine.transform(glow.value))!,
        rule: pal.rule,
        child: child!,
      ),
      child: RepaintBoundary(child: row),
    );
  }

  /// The big number and its unit: minutes or hours to go (or left, when
  /// live), the end time once it's over, or the day count of an all-day run.
  (String, String) _countdown(int now, {required bool live}) {
    final ev = widget.ev, d0 = widget.day0;
    if (ev.allDay) {
      final tot = ((ev.end - ev.start) / kDay).round();
      return (tot > 1 ? '${((d0 - ev.start) / kDay).round() + 1}/$tot' : 'ALL', tot > 1 ? 'DAYS' : 'DAY');
    }
    if (widget.done) return (hm(ev.end), 'ENDED');
    if (widget.isToday) {
      final m = math.max(1, (((live ? ev.end : ev.start) - now) / kMin).ceil());
      return (
        m >= 60 ? '${m ~/ 60}:${pad(m % 60)}' : '$m',
        live ? (m >= 60 ? 'HRS LEFT' : 'MIN LEFT') : (m >= 60 ? 'HRS' : 'MIN'),
      );
    }
    if (ev.start < widget.day0) return (hm(ev.end), 'UNTIL');
    return (hm(ev.start), 'SCHED');
  }

  /// LIVE tag, title (struck through once ticked), place, and when.
  Widget _texts({
    required bool live,
    required bool ticked,
    required bool going,
    required Color fg,
    required Color sub,
    required String when,
  }) {
    final pal = Pal.of(context);
    final ev = widget.ev;
    final primary = widget.primaryLive;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final link = meetLink(ev);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSize(
          duration: Motion.snappyDur,
          curve: Motion.snappy,
          alignment: Alignment.topLeft,
          child: live ? _LiveTag(onYellow: primary, pulse: primary && !reduce) : const SizedBox(width: double.infinity),
        ),
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 400),
          style: Typo.rowTitle(height: 1.1, color: ticked && !primary ? pal.sub : fg).copyWith(
            decoration: ticked ? TextDecoration.lineThrough : TextDecoration.none,
            decorationColor: primary ? fg : pal.sub,
            decorationThickness: 2,
          ),
          child: Text(ev.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        if (ev.loc.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              ev.loc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Typo.body(color: sub),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  '${ev.seriesId != null ? '↻ ' : ''}$when',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Typo.time(color: sub),
                ),
              ),
              if (link != null) ...[const SizedBox(width: 6), _JoinChip(link: link)],
            ],
          ),
        ),
        if (going)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: StillGoingChip(ev: ev),
          ),
      ],
    );
  }

  /// The countdown, with the departure-board seam across its digits.
  Widget _count(String n, String u, {required bool ticked, required Color sub}) {
    final pal = Pal.of(context);
    final primary = widget.primaryLive;
    final numColor = primary
        ? pal.onAccent
        : ticked
        ? pal.sub
        : widget.next
        ? pal.nextNum
        : pal.text;
    final numStyle = Typo.hero(height: .9, color: numColor);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Departure-board seam across the drum of rolling digits: cut out
          // of the digits rather than painted on, so it always shows the row
          // behind (the live row's glow included) and never a stripe.
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: _seam,
            child: RollingText(n, style: numStyle, animate: !reduce),
          ),
          const SizedBox(height: 5),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Text(
              u,
              key: ValueKey(u),
              style: Typo.tag(color: sub),
            ),
          ),
        ],
      ),
    );
  }

  /// A thin transparent band a little below the digits' middle.
  static Shader _seam(Rect r) {
    const thick = 1.5;
    final mid = .56, half = thick / 2 / math.max(1, r.height);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Colors.white, Colors.white, Colors.transparent, Colors.transparent, Colors.white, Colors.white],
      stops: [0, mid - half, mid - half, mid + half, mid + half, 1],
    ).createShader(r);
  }

  /// How far through a live departure is: a bar along the row's bottom edge.
  List<Widget> _progress(double pct) {
    final pal = Pal.of(context);
    final primary = widget.primaryLive;
    return [
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: 4,
        child: ColoredBox(color: primary ? pal.liveProgTrack : pal.progTrack),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: 4,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: pct),
          duration: Motion.smoothDur,
          curve: Motion.smooth,
          builder: (_, v, _) => FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: v.clamp(0.0, 1.0),
            child: ColoredBox(color: primary ? pal.liveProgFill : pal.accent),
          ),
        ),
      ),
    ];
  }
}

class _RowBox extends StatelessWidget {
  final Color color, rule;
  final bool animate;
  final Widget child;
  const _RowBox({required this.color, required this.rule, required this.child, this.animate = false});
  @override
  Widget build(BuildContext context) {
    final deco = BoxDecoration(
      color: color,
      border: Border(bottom: BorderSide(color: rule)),
    );
    // Rows that become "next" fade into their new color.
    return animate
        ? AnimatedContainer(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            decoration: deco,
            child: child,
          )
        : DecoratedBox(decoration: deco, child: child);
  }
}

class _JoinChip extends StatelessWidget {
  final String link;
  const _JoinChip({required this.link});
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Join meeting',
    excludeSemantics: true,
    child: Pressable(
      scale: .9,
      onTap: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 9),
            decoration: BoxDecoration(color: kGreen, borderRadius: BorderRadius.circular(4)),
            child: Text('JOIN', style: Typo.tag(color: Colors.white)),
          ),
        ),
      ),
    ),
  );
}

/// The LIVE tag. On the yellow row (and agenda cards) it pulses.
class _LiveTag extends StatefulWidget {
  final bool onYellow, pulse, compact;
  const _LiveTag({required this.onYellow, required this.pulse, this.compact = false});
  @override
  State<_LiveTag> createState() => _LiveTagState();
}

class _LiveTagState extends State<_LiveTag> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat();
  }

  @override
  void didUpdateWidget(_LiveTag old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_c.isAnimating) _c.repeat();
    if (!widget.pulse && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.compact;
    final pal = Pal.of(context);
    final ring = widget.onYellow ? Colors.black : pal.accent;
    final tag = Container(
      padding: EdgeInsets.symmetric(vertical: c ? 2 : 3, horizontal: c ? 6 : 7),
      decoration: BoxDecoration(
        color: widget.onYellow ? Colors.black : pal.accent,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text('LIVE', style: Typo.tag(color: widget.onYellow ? pal.accent : Colors.black)),
    );
    final body = !widget.pulse
        ? tag
        // Its own layer, so the pulse doesn't repaint the row around it.
        : RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, child) {
                final v = Curves.easeOutCubic.transform(_c.value);
                return Transform.scale(
                  scale: 1 + .06 * math.sin(_c.value * math.pi), // 1 → 1.06 → 1
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: [
                        BoxShadow(
                          color: ring.withValues(alpha: .5 * (1 - v)),
                          spreadRadius: 6 * v,
                        ),
                      ],
                    ),
                    child: child,
                  ),
                );
              },
              child: tag,
            ),
          );
    return c ? body : Padding(padding: const EdgeInsets.only(bottom: 6), child: body);
  }
}
