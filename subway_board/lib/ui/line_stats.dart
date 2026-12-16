// Line stats: hours per line over a week or a month, like ridership figures.
// Opened from the Lines page. Read-only: worked out from the events each time
// (core/line_stats.dart has the counting rules).
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/line_stats.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/util.dart';
import 'money_charts.dart';
import 'money_sections.dart';
import 'motion.dart';
import 'settings_rows.dart';
import 'tasks.dart';
import 'theme.dart';
import 'widgets.dart';

void openLineStatsPage(BuildContext context) =>
    Navigator.of(context).push(settingsRoute<void>(context, const LineStatsPage()));

/// The way in from the Lines page: this week's hours so far, and a chevron.
class LineStatsLink extends StatelessWidget {
  const LineStatsLink({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final r = periodRange(StatsPeriod.week, nowMs(), app.calendarPrefs.weekStart);
    final ms = lineTotals(app.s, r).totalMs;
    final sub = ms > 0 ? 'This week so far · ${hoursLabel(ms)}' : 'Hours per line, week by week';
    return Semantics(
      button: true,
      label: 'Line stats. ${ms > 0 ? 'This week so far, ${hoursSpoken(ms)}' : 'Hours per line'}',
      excludeSemantics: true,
      child: Pressable(
        scale: .985,
        onTap: () => openLineStatsPage(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: kMinTap),
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
          decoration: BoxDecoration(color: pal.panel, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: pal.accentInk),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('LINE STATS', style: Typo.label(color: pal.text)),
                    const SizedBox(height: 2),
                    Text(sub, style: Typo.meta(color: pal.sub)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: pal.sub),
            ],
          ),
        ),
      ),
    );
  }
}

class LineStatsPage extends StatefulWidget {
  const LineStatsPage({super.key});
  @override
  State<LineStatsPage> createState() => _LineStatsPageState();
}

class _LineStatsPageState extends State<LineStatsPage> {
  // Not saved: the page opens on this week each time.
  StatsPeriod _p = StatsPeriod.week;

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => a.viewSig);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final pad = MediaQuery.paddingOf(context);
    final rep = lineStatsReport(app.s, _p, nowMs(), app.calendarPrefs.weekStart);
    final r = rep.now.range;
    final when = '${rangeLabel(r.from, r.to - 1)}${r.partial ? ' · so far' : ''}'.toUpperCase();
    return Scaffold(
      backgroundColor: pal.bg,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: EdgeInsets.fromLTRB(18, 10 + pad.top, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHead(title: 'Line stats', sub: when, trailing: const CloseCircleBtn()),
                Segmented<StatsPeriod>(
                  options: [for (final p in StatsPeriod.values) (p, p.label.toUpperCase())],
                  value: _p,
                  onChanged: (p) => setState(() => _p = p),
                  expand: true,
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: EdgePanel(
                    child: ListView(
                      padding: EdgeInsets.only(bottom: 40 + pad.bottom),
                      children: rep.isEmpty ? [_empty(pal, rep)] : _figures(pal, rep),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty(Pal pal, LineStatsReport rep) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(
      '${rep.now.range.partial ? 'Nothing on the board ${_p.label.toLowerCase()} yet.' : 'Nothing was on the board ${_p.label.toLowerCase()}.'}'
      ' Timed events show up here as hours per line.',
      style: Typo.body(height: kProseHeight, color: pal.sub),
    ),
  );

  List<Widget> _figures(Pal pal, LineStatsReport rep) {
    final total = rep.now.totalMs;
    final trips = rep.rows.fold(0, (a, s) => a + s.now.trips);
    final peak = rep.rows.fold(0, (a, s) => s.now.ms > a ? s.now.ms : a);
    return [
      GroupHead(
        'TIME ON THE BOARD',
        first: true,
        trailing: HeadSum('${hoursLabel(total)} · $trips TRIP${trips == 1 ? '' : 'S'}'.toUpperCase()),
      ),
      if (total > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: ExcludeSemantics(
            child: ShareBar(parts: [for (final s in rep.rows) (hexColor(s.line.color), s.now.ms)]),
          ),
        ),
      for (final s in rep.rows) _StatRow(stat: s, peak: peak, report: rep),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Text(
          _footnote(rep),
          style: Typo.caption(height: kProseHeight, color: pal.placeholder),
        ),
      ),
    ];
  }

  String _footnote(LineStatsReport rep) => [
    'Timed events only, each repeat counted, cut to the period. Overlapping events each count in full.',
    if (rep.now.range.partial) 'Counts up to now, compared with ${_p.before} up to the same point.',
    'All-day events are counted apart. Weeks start on your week start day; months are calendar months.',
  ].join(' ');
}

/// One line's figures: hours, a bar in the line's colour (longest = most
/// time), share, trips and the change. Tap it for the line's events.
class _StatRow extends StatelessWidget {
  final LineStat stat;
  final int peak;
  final LineStatsReport report;
  const _StatRow({required this.stat, required this.peak, required this.report});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final s = stat, f = stat.now, p = report.period;
    final trips = '${f.trips} trip${f.trips == 1 ? '' : 's'}';
    final allDay = f.allDay > 0 ? ' · ${f.allDay} all-day' : '';
    final spoken = [
      s.line.name,
      hoursSpoken(f.ms),
      '${s.share} percent',
      trips,
      if (f.allDay > 0) '${f.allDay} all-day',
      changeSpoken(s.change, p),
    ].join(', ');
    return Semantics(
      button: true,
      label: spoken,
      hint: 'Shows its events',
      excludeSemantics: true,
      child: Pressable(
        scale: .985,
        onTap: () => _openEvents(context, s.line, report),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: pal.rule)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  LineBadge(s.line, size: 32, fontSize: 14),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.line.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Typo.heading(color: pal.text),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(hoursLabel(f.ms), style: Typo.heading(color: pal.text).heavy.num),
                ],
              ),
              const SizedBox(height: 8),
              _Bar(frac: peak <= 0 ? 0 : f.ms / peak, color: hexColor(s.line.color), token: (p, f.ms)),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text('${s.share}% · $trips$allDay', style: Typo.meta(color: pal.sub).num),
                  Text(changeLabel(s.change), style: Typo.meta(color: pal.sub).strong.num),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A line's share of the busiest line's time, drawn in its colour.
class _Bar extends StatelessWidget {
  final double frac;
  final Color color;
  final Object token;
  const _Bar({required this.frac, required this.color, required this.token});
  @override
  Widget build(BuildContext context) => DrawIn(
    token: token,
    builder: (t) => ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 10,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: Pal.of(context).progTrack)),
            FractionallySizedBox(
              widthFactor: (frac * t).clamp(0.0, 1.0),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    ),
  );
}

/// [line]'s events in the report's period, oldest first; tap one to open it
/// on its day.
void _openEvents(BuildContext context, Line line, LineStatsReport rep) {
  final app = context.read<AppState>();
  final evs = eventsIn(app.s, rep.now.range, line: line.id);
  const cap = 150;
  showSheet<void>(
    context,
    (_) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead('${line.name} · ${rep.period.label}'),
        if (evs.isEmpty)
          MoneyHint('No events ${rep.period.label.toLowerCase()}.')
        else ...[
          for (final e in evs.take(cap)) _EventRow(ev: e, line: line, app: app),
          if (evs.length > cap) MoneyHint('+ ${evs.length - cap} more'),
        ],
      ],
    ),
  );
}

class _EventRow extends StatelessWidget {
  final Event ev;
  final Line line;
  final AppState app;
  const _EventRow({required this.ev, required this.line, required this.app});
  @override
  Widget build(BuildContext context) {
    final day = dayHeading(ev.start);
    final when = ev.allDay
        ? '$day · All day'
        : '$day · ${fmtT(ev.start, use24h: app.use24h)} · ${eventLengthLabel(((ev.end - ev.start) / kMin).round())}';
    return PanelRow(
      lead: LineBadge(line, size: 36, fontSize: 15),
      title: ev.title,
      sub: [when, if (ev.seriesId != null) '↻'].join('  ·  '),
      semantics: '${ev.title}, $when',
      onTap: () {
        Navigator.of(context).popUntil((r) => r.isFirst);
        app.setSel(dstr(ev.start));
        app.openForm(ev);
      },
    );
  }
}
