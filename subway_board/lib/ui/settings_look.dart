// Settings → Look & feel: light or dark, the accent and how strongly the app
// takes it, colour in dark mode and vibration (one hub row, so the hub fits
// on one screen).
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import 'accent.dart';
import 'haptics.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

const kThemeNames = [('system', 'Match phone'), ('dark', 'Dark'), ('light', 'Light')];

/// The hub row's value: "Match phone" (the accent shows as a dot beside it).
String lookSummary(AppState app) => kThemeNames.firstWhere((t) => t.$1 == app.s.settings.theme).$2;

void openLookSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const LookSettingsPage()));
}

class LookSettingsPage extends StatelessWidget {
  const LookSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>(
      (a) => (a.dataRev, a.darkWash, a.accentStrength, a.s.settings.theme, a.s.settings.haptics),
    );
    final app = context.read<AppState>();
    final st = app.s.settings;
    return SettingsScaffold(
      title: 'Look & feel',
      children: [
        SettingsGroup(
          first: true,
          children: [
            SettingsValueRow(
              label: 'Appearance',
              value: kThemeNames.firstWhere((t) => t.$1 == st.theme).$2,
              onTap: () async {
                final x = await pickOption<String>(context, 'Appearance', kThemeNames, st.theme);
                if (x != null) app.setTheme(x);
              },
            ),
            SettingsValueRow(
              label: 'Accent colour',
              value: accentPresetName(app.accentPick),
              valueLeading: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: Pal.of(context).accent, shape: BoxShape.circle),
              ),
              onTap: () => openAccentPicker(context),
            ),
            SettingsSwitchRow(
              label: 'Colour in dark mode',
              subtitle: app.darkWash ? 'The accent fades into the top of the screen' : 'Plain black',
              value: app.darkWash,
              onChanged: app.setDarkWash,
            ),
            SettingsSwitchRow(
              label: 'Vibration',
              subtitle: 'On ticks and swipes',
              value: st.haptics,
              onChanged: (v) {
                hapticsOn = v;
                app.setHaptics(v);
              },
            ),
          ],
        ),
        const AccentStrengthGroup(),
      ],
    );
  }
}

/// Accent strength: three sliders (weak to strong) for how much of the
/// accent the backgrounds, the cards and surfaces, and the buttons and
/// highlights take, with a reset. The middle is the usual look; the app
/// follows while a slider moves and saves when it is let go.
class AccentStrengthGroup extends StatelessWidget {
  const AccentStrengthGroup({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    final st = context.select<AppState, AccentStrength>((a) => a.accentStrength);
    void set(AccentStrength v, {required bool persist}) => app.setAccentStrength(v, persist: persist);
    return SettingsGroup(
      title: 'Accent strength',
      footer: 'How much of the accent colour tints each part of the app. The middle is the usual look.',
      children: [
        _StrengthRow(
          key: const ValueKey('strength-bg'),
          label: 'Backgrounds',
          subtitle: 'The screen, the board and the bottom bar',
          value: st.backgrounds,
          onChanged: (v, persist) => set(st.copyWith(backgrounds: v), persist: persist),
        ),
        _StrengthRow(
          key: const ValueKey('strength-surfaces'),
          label: 'Cards & surfaces',
          subtitle: 'Cards, sheets, fields and dividers',
          value: st.surfaces,
          onChanged: (v, persist) => set(st.copyWith(surfaces: v), persist: persist),
        ),
        _StrengthRow(
          key: const ValueKey('strength-highlights'),
          label: 'Buttons & highlights',
          subtitle: 'Buttons, switches, selected tabs and labels',
          value: st.highlights,
          onChanged: (v, persist) => set(st.copyWith(highlights: v), persist: persist),
        ),
        SettingsActionRow(
          label: 'Reset to default',
          onTap: st.isNormal
              ? null
              : () {
                  set(AccentStrength.normal, persist: true);
                  app.showToast('Accent strength reset');
                },
        ),
      ],
    );
  }
}

/// What a strength reads as: "Usual" in the middle, else a percentage of it.
String strengthLabel(double v) => v == 1 ? 'Usual' : '${(v * 100).round()}%';

class _StrengthRow extends StatelessWidget {
  final String label, subtitle;
  final double value;
  final void Function(double v, bool persist) onChanged;
  const _StrengthRow({
    super.key,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final fill = pal.light ? pal.accentInk : pal.accent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: Typo.body(color: pal.rowLabel)),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle, style: Typo.meta(height: 1.35, color: pal.label)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(strengthLabel(value), style: Typo.body(color: pal.label)),
              ],
            ),
          ),
          Semantics(
            label: '$label, accent strength',
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: fill,
                inactiveTrackColor: pal.track,
                thumbColor: fill,
                overlayColor: fill.withValues(alpha: .14),
                activeTickMarkColor: pal.light ? Colors.white54 : Colors.black45,
                inactiveTickMarkColor: pal.label.withValues(alpha: .5),
                trackHeight: 4,
              ),
              child: Slider(
                value: value,
                // min is 0 (AccentStrength.min), Slider's default.
                max: AccentStrength.max,
                divisions: 8,
                semanticFormatterCallback: (v) => v == 1 ? 'Usual' : '${(v * 100).round()} percent',
                onChanged: (v) {
                  if (v != value) tick();
                  onChanged(v, false);
                },
                onChangeEnd: (v) => onChanged(v, true),
              ),
            ),
          ),
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Weak', style: Typo.caption(color: pal.label)),
                  Text('Strong', style: Typo.caption(color: pal.label)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
