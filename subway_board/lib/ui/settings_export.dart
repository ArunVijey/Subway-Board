// Settings → Backup & export → Export: tasks, calendar events and
// transactions (any of the three) in a date range, saved as a JSON file.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/export.dart';
import '../core/util.dart';
import 'files.dart';
import 'settings_about.dart' show kAppVersion;
import 'settings_rows.dart';
import 'tasks.dart' show dueLong;
import 'theme.dart';
import 'widgets.dart';

void openExport(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const ExportPage()));
}

/// The quick ranges, from today.
enum ExportPreset {
  thisMonth('This month'),
  lastMonth('Last month'),
  last3('Last 3 months'),
  thisYear('This year'),
  all('All time'),
  custom('Custom');

  final String label;
  const ExportPreset(this.label);

  ExportRange range(int now) {
    final d = DateTime.fromMillisecondsSinceEpoch(now);
    String day(int y, int m, int dd) => dstr(DateTime(y, m, dd).millisecondsSinceEpoch);
    final today = dstr(now);
    return switch (this) {
      thisMonth => (from: day(d.year, d.month, 1), to: today),
      // Day 0 of this month is the last day of the one before.
      lastMonth => (from: day(d.year, d.month - 1, 1), to: day(d.year, d.month, 0)),
      last3 => (from: day(d.year, d.month - 2, 1), to: today),
      thisYear => (from: day(d.year, 1, 1), to: today),
      all || custom => kAllTime,
    };
  }
}

class ExportPage extends StatefulWidget {
  const ExportPage({super.key});
  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  late final AppState app = context.read<AppState>();
  final kinds = {...ExportKind.values};
  ExportPreset preset = ExportPreset.thisMonth;
  late ExportRange range = preset.range(nowMs());

  static const _names = {
    ExportKind.tasks: 'Tasks',
    ExportKind.events: 'Calendar events',
    ExportKind.transactions: 'Transactions',
  };

  String _day(String? d, String open) => d == null ? open : dueLong(d, nowMs());

  Future<void> _pickEnd({required bool from}) async {
    final now = nowMs();
    final cur = from ? range.from : range.to;
    final picked = await pickDate(context, DateTime.fromMillisecondsSinceEpoch(cur == null ? now : dms(cur)));
    if (picked == null || !mounted) return;
    final d = dstr(picked.millisecondsSinceEpoch);
    setState(() {
      preset = ExportPreset.custom;
      var (from: a, to: b) = range;
      if (from) {
        a = d;
      } else {
        b = d;
      }
      // Picked the wrong way round: swap, so the range is never empty.
      if (a != null && b != null && a.compareTo(b) > 0) (a, b) = (b, a);
      range = (from: a, to: b);
    });
  }

  Future<void> _pickPreset() async {
    final x = await pickOption<ExportPreset>(context, 'Dates', [
      for (final p in ExportPreset.values)
        if (p != ExportPreset.custom) (p, p.label),
    ], preset);
    if (x == null || !mounted) return;
    setState(() {
      preset = x;
      range = x.range(nowMs());
    });
  }

  Future<void> _export(int total) async {
    final now = nowMs();
    final text = exportJson(app.s, kinds: kinds, range: range, version: kAppVersion, now: now);
    await saveTextFile(
      app,
      exportFileName(range, now),
      text,
      mime: 'application/json',
      done: 'Exported $total item${total == 1 ? '' : 's'}',
    );
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, int>((a) => a.dataRev);
    final pal = Pal.of(context);
    final counts = exportCounts(app.s, range);
    final total = kinds.fold<int>(0, (n, k) => n + counts[k]!);
    final ready = kinds.isNotEmpty && total > 0;
    return SettingsScaffold(
      title: 'Export',
      bottomBar: Padding(
        padding: EdgeInsets.fromLTRB(18, 8, 18, 12 + MediaQuery.paddingOf(context).bottom),
        child: SheetBtn(
          kinds.isEmpty ? 'PICK WHAT TO EXPORT' : (total == 0 ? 'NOTHING IN THESE DATES' : 'EXPORT $total ITEMS'),
          kind: BtnKind.yellow,
          onTap: ready ? () => _export(total) : null,
        ),
      ),
      children: [
        SettingsGroup(
          first: true,
          title: 'What',
          children: [
            for (final k in ExportKind.values)
              SettingsSwitchRow(
                label: _names[k]!,
                subtitle: '${counts[k]} in these dates',
                value: kinds.contains(k),
                onChanged: (on) => setState(() => on ? kinds.add(k) : kinds.remove(k)),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Dates',
          footer: 'Tasks count by due day (or the day added, with no date). A repeating event is in when it runs into these dates.',
          children: [
            SettingsValueRow(label: 'Range', value: preset.label, onTap: _pickPreset),
            SettingsValueRow(
              label: 'From',
              value: _day(range.from, 'The beginning'),
              onTap: () => _pickEnd(from: true),
            ),
            SettingsValueRow(label: 'To', value: _day(range.to, 'Today'), onTap: () => _pickEnd(from: false)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text(
            'A JSON file to read or keep: dates, amounts and names written out in full. To move everything to '
            'another phone, use a backup file instead.',
            style: Typo.meta(height: kProseHeight, color: pal.label),
          ),
        ),
      ],
    );
  }
}
