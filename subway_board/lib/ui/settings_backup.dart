// Backup & export settings sub-page: automatic daily backup, manual save,
// restore, and the JSON export of tasks, events and transactions.
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/error_log.dart';
import '../core/model.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import '../services/backup.dart';
import 'files.dart';
import 'settings_export.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

void openBackupSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const BackupSettingsPage()));
}

/// The copies kept on the phone (the system picker can't open their folder):
/// lets the user pick one and returns its text, or null.
Future<String?> pickPhoneCopy(BuildContext context, AppState app) async {
  final list = await BackupFile.listLocal();
  if (!context.mounted) return null;
  if (list.isEmpty) {
    app.showToast('No phone copies yet · one is made each day');
    return null;
  }
  String when(int ms) => '${dueLabel(dstr(ms), nowMs())}, ${fmtT(ms, use24h: app.use24h)}';
  final pick = await pickOption<LocalBackup?>(context, 'Phone copies', [
    for (final b in list) (b, '${when(b.at)}${b.beforeRestore ? ' · before a restore' : ''}'),
  ], null);
  if (pick == null) return null;
  try {
    return await pick.file.readAsString();
  } on FileSystemException catch (e, st) {
    errorLog.record('read phone copy', e, st);
    app.showToast('Could not read that copy');
    return null;
  }
}

/// Checks [text] is a backup, asks, and replaces everything with it.
Future<void> restoreBackupText(BuildContext context, AppState app, String text) async {
  final b = app.readBackup(text);
  if (b == null) {
    app.showToast("That isn't a Subway Board backup");
    return;
  }
  final (state, at) = b;
  final when = at == null ? '' : DateTime.tryParse(at)?.toLocal();
  final from = when is DateTime
      ? ' from ${monthDay(when.millisecondsSinceEpoch)} ${when.year}, ${fmtT(when.millisecondsSinceEpoch, use24h: app.use24h)}'
      : '';
  final ok = await ask<bool>(
    context,
    'Restore backup?',
    app.held
        ? 'This restores the backup$from. The copy of the unreadable data stays kept.'
        : 'This replaces everything on this device with the backup$from. A copy of what’s here now is kept in Phone copies.',
    const [AskBtn('Replace with backup', true, BtnKind.red)],
  );
  if (ok != true || !context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  app.restoreBackup(state);
}

class BackupSettingsPage extends StatefulWidget {
  const BackupSettingsPage({super.key});
  @override
  State<BackupSettingsPage> createState() => _BackupSettingsPageState();
}

class _BackupSettingsPageState extends State<BackupSettingsPage> {
  late final AppState app = context.read<AppState>();

  Future<void> _restore() async {
    final text = await pickTextFile();
    if (text == null || !mounted) return;
    await restoreBackupText(context, app, text);
  }

  Future<void> _restoreLocal() async {
    final text = await pickPhoneCopy(context, app);
    if (text != null && mounted) await restoreBackupText(context, app, text);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    context.select<AppState, Object>(
      (a) => (a.dataRev, a.clockRev, a.backingUp, a.backupError, a.s.settings.lastBackup, a.use24h),
    );
    final st = app.s.settings;
    final statusText = app.backupError.isNotEmpty
        ? '⚠ ${app.backupError}'
        : [
            if (st.lastBackup > 0)
              'Last auto-backup ${dueLabel(dstr(st.lastBackup), nowMs()).toLowerCase()} at ${fmtT(st.lastBackup, use24h: app.use24h)}${st.backupName.isNotEmpty ? ' to ${st.backupName}' : ''}.',
            'Auto-backup overwrites one chosen file daily (for example in Google Drive). The phone also keeps a copy from each of the last 7 days, restorable under Phone copies; uninstalling the app deletes them, so keep a backup file elsewhere too.',
          ].join(' ');

    return SettingsScaffold(
      title: 'Backup & export',
      children: [
        _autoGroup(st),
        SettingsGroup(
          title: 'Manual',
          children: [
            SettingsLinkRow(
              label: 'Save backup file (.json)',
              onTap: () => saveTextFile(
                app,
                'subway-board-backup-${todayStr()}.json',
                app.backupJson(),
                mime: 'application/json',
                done: 'Backup saved',
              ),
            ),
            SettingsActionRow(label: 'Restore from backup file', destructive: true, chevron: true, onTap: _restore),
            if (BackupFile.supported)
              SettingsActionRow(
                label: 'Restore from a phone copy',
                destructive: true,
                chevron: true,
                onTap: _restoreLocal,
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text(
            statusText,
            style: Typo.meta(height: kProseHeight, color: app.backupError.isNotEmpty ? pal.red : pal.label),
          ),
        ),
        SettingsGroup(
          title: 'Export',
          children: [
            SettingsLinkRow(
              label: 'Export to JSON',
              subtitle: 'Tasks, calendar events or transactions, for any dates',
              onTap: () => openExport(context),
            ),
          ],
        ),
      ],
    );
  }

  /// Daily backup to a chosen file: on/off, which file, and update it now.
  Widget _autoGroup(Settings st) => SettingsGroup(
    title: 'Automatic backup',
    first: true,
    children: [
      SettingsSwitchRow(
        label: 'Auto-backup daily',
        value: st.autoBackup && st.backupUri.isNotEmpty,
        onChanged: (v) async {
          if (v && st.backupUri.isEmpty) {
            await app.chooseBackupFile();
          } else {
            app.setAutoBackup(v);
          }
        },
      ),
      SettingsLinkRow(
        label: st.backupUri.isEmpty ? 'Choose auto-backup file' : 'Auto-backup file',
        trailing: st.backupUri.isEmpty ? null : st.backupName,
        onTap: app.chooseBackupFile,
      ),
      if (st.backupUri.isNotEmpty)
        SettingsActionRow(
          label: app.backingUp ? 'Backing up…' : 'Update auto-backup now',
          chevron: true,
          onTap: app.backingUp
              ? null
              : () async {
                  if (await app.backupNow()) app.showToast('Backed up to ${st.backupName}');
                },
        ),
    ],
  );
}
