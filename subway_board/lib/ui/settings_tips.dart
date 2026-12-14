// Settings → Tips: every gesture and quick-add trick on one page, the home
// screen widget, and "Show the hints again" for the first-use hints.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/quick.dart';
import '../services/widget_bridge.dart';
import 'settings_rows.dart';
import 'theme.dart';

/// One gesture and what it does; `also` is its visible twin.
typedef GestureTip = ({String gesture, String does, String also});

const kGestureTips = <GestureTip>[
  (gesture: 'Swipe a task right', does: 'Finish it.', also: 'Or tap its circle.'),
  (
    gesture: 'Swipe a task left',
    does: 'Move it to tomorrow.',
    also: 'Overdue tasks also show Tomorrow and a later day.',
  ),
  (gesture: 'Swipe Today or the Board sideways', does: 'Next or previous day.', also: 'Or tap the date at the top.'),
  (gesture: 'Swipe Money sideways', does: 'Next or previous month.', also: 'Or tap the month at the top.'),
  (gesture: 'Hold an event\'s end time', does: 'Pick a quick length.', also: 'Or tap "Quick lengths" under it.'),
  (gesture: 'Drag along the net worth chart', does: 'Read each day.', also: 'Or tap a day; tap it again to let go.'),
  (gesture: 'Hold a category in the picker', does: 'Edit it.', also: 'Or Settings → Money → Categories & limits.'),
];

/// One line typed into quick add and what it becomes. A test parses each
/// one, so the page never promises what the parser doesn't do.
typedef QuickTip = ({QMode mode, String text, String gives});

const kQuickTips = <QuickTip>[
  (mode: QMode.event, text: 'gym tomorrow 6-7pm', gives: 'Tomorrow, 6 to 7 PM'),
  (mode: QMode.event, text: 'dentist fri 5pm for 30 min', gives: 'Friday at 5 PM, 30 minutes'),
  (mode: QMode.event, text: 'standup weekdays 9:30', gives: 'Every weekday at 9:30'),
  (mode: QMode.task, text: 'rent 15000 1st monthly', gives: 'A bill of 15,000 on the 1st, every month'),
  (mode: QMode.task, text: 'submit report fri !1', gives: 'Due Friday, top priority'),
  (mode: QMode.task, text: 'call mom tomorrow *', gives: 'Due tomorrow, starred'),
  (mode: QMode.task, text: 'water plants every 3 days', gives: 'Repeats every 3 days'),
  (mode: QMode.spend, text: 'lunch 250', gives: 'Spent 250'),
  (mode: QMode.spend, text: '+5000 salary', gives: 'Income of 5,000'),
];

void openTips(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const TipsPage()));
}

class TipsPage extends StatelessWidget {
  const TipsPage({super.key});

  static const _modeName = {QMode.event: 'Event', QMode.task: 'Task', QMode.spend: 'Money'};

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppState>();
    return SettingsScaffold(
      title: 'Tips',
      children: [
        SettingsGroup(
          first: true,
          title: 'Gestures',
          children: [for (final g in kGestureTips) _Tip(title: g.gesture, body: '${g.does} ${g.also}')],
        ),
        SettingsGroup(
          title: 'Quick add',
          footer: 'Type it all in one line; each part shows as a chip, and ✕ on a chip keeps those words in the title.',
          children: [
            for (final q in kQuickTips) _Tip(title: q.text, body: '${_modeName[q.mode]} · ${q.gives}', typed: true),
          ],
        ),
        SettingsGroup(
          title: 'Home screen',
          children: [
            SettingsLinkRow(
              label: 'Add widget to home screen',
              subtitle: 'Today\'s departures and tasks at a glance',
              onTap: () async {
                if (!await WidgetBridge.pin()) app.showToast('Long-press your home screen → Widgets → Subway Board');
              },
            ),
          ],
        ),
        SettingsGroup(
          children: [
            SettingsActionRow(
              label: 'Show the hints again',
              subtitle: 'The one-line tips under lists, until you use each swipe',
              onTap: () {
                app.resetHints();
                app.showToast('Hints are back');
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// A tip: what to do (or type, in a code-like face) and what it does.
class _Tip extends StatelessWidget {
  final String title, body;
  final bool typed;
  const _Tip({required this.title, required this.body, this.typed = false});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              typed ? '“$title”' : title,
              style: typed ? Typo.body(color: pal.accentInk).strong : Typo.body(color: pal.rowLabel),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: Typo.meta(height: kProseHeight, color: pal.label),
            ),
          ],
        ),
      ),
    );
  }
}
