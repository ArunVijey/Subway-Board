// Tasks settings sub-page: sort order, alerts, and completed tasks cleanup.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import 'settings_rows.dart';
import 'settings_tasks_extra.dart';
import 'widgets.dart';

void openTasksSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const TasksSettingsPage(), heroId: 'tasks'));
}

class TasksSettingsPage extends StatefulWidget {
  const TasksSettingsPage({super.key});
  @override
  State<TasksSettingsPage> createState() => _TasksSettingsPageState();
}

class _TasksSettingsPageState extends State<TasksSettingsPage> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().refreshNotify();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    const sorts = [('due', 'Due date'), ('prio', 'Priority')];
    final doneTasks = app.s.tasks.where((t) => t.done).length;
    final notifyOn = app.notifyOn;

    return SettingsScaffold(
      title: 'Tasks',
      heroId: 'tasks',
      children: [
        SettingsGroup(
          title: 'List',
          first: true,
          children: [
            SettingsValueRow(
              label: 'Default sort',
              value: sorts.firstWhere((s) => s.$1 == app.taskSort).$2,
              onTap: () async {
                final x = await pickOption<String>(context, 'Default sort', sorts, app.taskSort);
                if (x != null) app.taskSort = x;
              },
            ),
            if (doneTasks > 0)
              SettingsActionRow(
                label: 'Clear $doneTasks completed task${doneTasks > 1 ? 's' : ''}',
                destructive: true,
                chevron: true,
                onTap: () async {
                  final ok = await ask<bool>(
                    context,
                    'Clear completed tasks?',
                    'Removes $doneTasks completed task${doneTasks > 1 ? 's' : ''} from your history.',
                    const [AskBtn('Clear completed', true, BtnKind.red)],
                  );
                  if (ok == true) app.clearCompleted();
                },
              ),
          ],
        ),
        const TasksExtraSettings(),
        SettingsGroup(
          title: 'Alerts',
          children: [
            if (!notifyOn) const NotificationsOffBanner(),
            if (notifyOn)
              const SettingsInlineRow(
                child: Text('Task reminders follow your notification preferences.'),
              ),
          ],
        ),
      ],
    );
  }
}
