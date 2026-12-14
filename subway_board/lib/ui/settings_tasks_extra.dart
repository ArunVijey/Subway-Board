// Extra Tasks settings: default reminder time, auto-clear completed tasks, and Today visibility.
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/tasks.dart';
import 'settings_rows.dart';
import 'widgets.dart';

class TasksExtraSettings extends StatelessWidget {
  const TasksExtraSettings({super.key});

  static const _clearOpts = [(0, 'Never'), (1, 'After 1 day'), (7, 'After 7 days'), (30, 'After 30 days')];

  static String _clearLabel(int days) => _clearOpts.firstWhere((o) => o.$1 == days, orElse: () => _clearOpts.first).$2;

  Future<void> _pickDefaultReminder(BuildContext context, AppState app) async {
    final cur = app.taskPrefs.taskRemindTime;
    if (cur == null) {
      final picked = await pickTime(context, const TimeOfDay(hour: 9, minute: 0));
      if (picked != null) app.taskPrefs.setTaskRemindTime(picked.hour * 60 + picked.minute);
      return;
    }
    final choice = await pickOption<String>(context, 'Default reminder', [
      ('pick', 'Change time (${minLabel(cur, use24h: app.use24h)})'),
      ('off', 'Off'),
    ], 'pick');
    if (!context.mounted || choice == null) return;
    if (choice == 'off') {
      app.taskPrefs.setTaskRemindTime(null);
    } else {
      final picked = await pickTime(context, TimeOfDay(hour: cur ~/ 60, minute: cur % 60));
      if (picked != null) app.taskPrefs.setTaskRemindTime(picked.hour * 60 + picked.minute);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, Object>((a) => (a.dataRev, a.notifyOn, a.use24h));
    final app = context.read<AppState>();
    final rt = app.taskPrefs.taskRemindTime;
    final clearDays = app.taskPrefs.taskAutoClearDays;

    return SettingsGroup(
      title: 'Behaviour',
      children: [
        if (!app.notifyOn && rt != null) const NotificationsOffBanner(),
        SettingsValueRow(
          label: 'Default reminder',
          subtitle: 'Time for dated tasks without a time',
          value: rt == null ? 'Off' : minLabel(rt, use24h: app.use24h),
          onTap: () => _pickDefaultReminder(context, app),
        ),
        SettingsValueRow(
          label: 'Auto-clear completed',
          subtitle: 'Remove old done tasks on start & resume',
          value: _clearLabel(clearDays),
          onTap: () async {
            final x = await pickOption<int>(context, 'Auto-clear completed', _clearOpts, clearDays);
            if (x != null) app.taskPrefs.setTaskAutoClearDays(x);
          },
        ),
        SettingsSwitchRow(
          label: 'Show completed on Today',
          subtitle: 'Include tasks done that day in Today’s list',
          value: app.taskPrefs.showDoneOnToday,
          onChanged: app.taskPrefs.setShowDoneOnToday,
        ),
      ],
    );
  }
}
