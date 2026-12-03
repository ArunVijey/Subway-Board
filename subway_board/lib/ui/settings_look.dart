// Settings → Look & feel: light or dark, the accent, colour in dark mode and
// vibration (one hub row, so the hub fits on one screen).
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import 'accent.dart';
import 'haptics.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

const kThemeNames = [('system', 'Match phone'), ('dark', 'Dark'), ('light', 'Light')];

/// The hub row's value: "Match phone · Sky".
String lookSummary(AppState app) =>
    '${kThemeNames.firstWhere((t) => t.$1 == app.s.settings.theme).$2} · ${accentPresetName(app.accentPick)}';

void openLookSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const LookSettingsPage()));
}

class LookSettingsPage extends StatelessWidget {
  const LookSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.darkWash, a.s.settings.theme, a.s.settings.haptics));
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
      ],
    );
  }
}
