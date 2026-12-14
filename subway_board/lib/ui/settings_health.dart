// Settings → Stability & usage: crashes, freezes and uncaught errors from the
// last 30 days, the error log, and (when switched on) how often each
// suggestion chip is tapped and how often quick add's reading is changed.
// All of it stays on the phone.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/health.dart';
import '../core/util.dart';
import '../services/health_store.dart';
import 'error_log_sheet.dart';
import 'settings_rows.dart';
import 'theme.dart';

void openHealth(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const HealthPage()));
}

/// The hub row's trailing text: "No crashes", "1 crash", "2 crashes · 1 freeze".
String healthShort(Health h, int now) {
  final s = h.summary(now);
  return s == 'No crashes in 30 days' ? 'No crashes' : s.replaceAll(' in 30 days', '');
}

/// The hub's row for this page.
class HealthRow extends StatelessWidget {
  const HealthRow({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: health,
    builder: (context, _) => SettingsLinkRow(
      // Short, so it stays one line beside "1 crash · 2 freezes".
      label: 'Stability',
      trailing: healthShort(health.data, nowMs()),
      onTap: () => openHealth(context),
    ),
  );
}

class HealthPage extends StatelessWidget {
  const HealthPage({super.key});

  static String _when(int at, bool use24h) => '${weekdayShort(at)}, ${monthDay(at)} · ${fmtT(at, use24h: use24h)}';

  static const _kindName = {Trouble.crash: 'Crash', Trouble.freeze: 'Not responding', Trouble.error: 'Error'};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: health,
    builder: (context, _) {
      final h = health.data, now = nowMs();
      final use24h = context.select<AppState, bool>((a) => a.use24h);
      final recent = h.troubles.reversed.take(5).toList();
      return SettingsScaffold(
        title: 'Stability & usage',
        children: [
          SettingsGroup(
            first: true,
            title: 'Last 30 days',
            footer:
                'Kept on this phone for ${Health.keepDays} days and never sent anywhere. Android tells the app '
                'about a crash or freeze the next time it opens.',
            children: [
              _Stat(label: 'Crashes', value: '${h.count(Trouble.crash, now)}'),
              _Stat(label: 'Not responding', value: '${h.count(Trouble.freeze, now)}'),
              _Stat(
                label: 'Errors',
                subtitle: 'The app kept going; the error log has details until it closes',
                value: '${h.count(Trouble.error, now)}',
              ),
              const ErrorLogRow(),
            ],
          ),
          if (recent.isNotEmpty)
            SettingsGroup(
              title: 'Most recent',
              children: [
                for (final t in recent)
                  _Stat(
                    label: _kindName[t.kind]!,
                    // Android's note for a plain crash is just "crash".
                    subtitle: t.what.isEmpty || t.what.toLowerCase() == t.kind.id ? null : t.what,
                    value: _when(t.at, use24h),
                  ),
                SettingsActionRow(label: 'Clear', onTap: health.clearTroubles),
              ],
            ),
          SettingsGroup(
            title: 'Usage',
            footer: h.counting
                ? 'Counting since ${monthDay(h.countingSince)}, on this phone only. A suggestion that is often '
                      'shown and rarely tapped is one that guesses wrong.'
                : 'Counts how often each suggestion is shown and tapped, and how often quick add reads a line '
                      'wrong. On this phone only.',
            children: [
              SettingsSwitchRow(label: 'Count usage', value: h.counting, onChanged: health.setCounting),
              if (h.counting) ...[
                for (final e in kChipNames.entries) _chip(e.key, e.value, h),
                _Stat(
                  label: 'Quick add',
                  subtitle: h.quick.saves == 0
                      ? null
                      : '${h.quick.dropped} with a part dropped · ${h.quick.byHand} changed by hand',
                  value: h.quick.saves == 0 ? 'Nothing yet' : '${h.quick.saves} saved',
                ),
                SettingsActionRow(label: 'Start again from zero', onTap: health.clearCounts),
              ],
            ],
          ),
        ],
      );
    },
  );

  Widget _chip(String id, String name, Health h) {
    final c = h.chips[id];
    if (c == null || c.shown == 0) return _Stat(label: name, value: 'Not shown yet');
    final pct = (100 * c.tapped / c.shown).round();
    return _Stat(label: name, subtitle: 'Shown ${c.shown}', value: '${c.tapped} tapped · $pct%');
  }
}

/// A figure to read: label (and a line under it) on the left, the value right.
class _Stat extends StatelessWidget {
  final String label, value;
  final String? subtitle;
  const _Stat({required this.label, required this.value, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Typo.body(color: pal.rowLabel)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Typo.meta(height: kProseHeight, color: pal.label),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(value, style: Typo.body(color: pal.label).num),
            ],
          ),
        ),
      ),
    );
  }
}
