// Backup & restore settings sub-page: automatic daily backup, manual save, and restore.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/tasks.dart';
import '../core/util.dart';
import '../services/backup.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

void openBackupSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const BackupSettingsPage()));
}

class BackupSettingsPage extends StatefulWidget {
  const BackupSettingsPage({super.key});
  @override
  State<BackupSettingsPage> createState() => _BackupSettingsPageState();
}

class _BackupSettingsPageState extends State<BackupSettingsPage> {
  late final AppState app = context.read<AppState>();

  Future<String?> _pickText() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return null;
    return utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
  }

  Future<void> _save(String name, String text, String mime, String done) async {
    try {
      final uri = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: mime);
      if (uri != null) app.showToast(done);
    } on Exception catch (e) {
      debugPrint('Backup file save error: $e');
      app.showToast('Could not save the file');
    }
  }

  Future<void> _restore() async {
    final text = await _pickText();
    if (text == null || !mounted) return;
    await _restoreText(text);
  }

  String _when(int ms) => '${dueLabel(dstr(ms), nowMs())}, ${fmtT(ms, use24h: app.use24h)}';

  /// Lists the copies kept on the phone (the system picker can't open their folder).
  Future<void> _restoreLocal() async {
    final list = await BackupFile.listLocal();
    if (!mounted) return;
    if (list.isEmpty) {
      app.showToast('No phone copies yet · one is made each day');
      return;
    }
    final pick = await pickOption<LocalBackup?>(
      context,
      'Phone copies',
      [for (final b in list) (b, '${_when(b.at)}${b.beforeRestore ? ' · before a restore' : ''}')],
      null,
    );
    if (pick == null || !mounted) return;
    String text;
    try {
      text = await pick.file.readAsString();
    } on FileSystemException catch (_) {
      app.showToast('Could not read that copy');
      return;
    }
    if (mounted) await _restoreText(text);
  }

  Future<void> _restoreText(String text) async {
    final b = app.readBackup(text);
    if (b == null) {
      app.showToast("That isn't a Subway Board backup");
      return;
    }
    final (state, at) = b;
    final when = at == null ? '' : DateTime.tryParse(at)?.toLocal();
    final ok = await ask<bool>(
      context,
      'Restore backup?',
      'This replaces everything on this device with the backup${when is DateTime ? ' from ${monthDay(when.millisecondsSinceEpoch)} ${when.year}, ${fmtT(when.millisecondsSinceEpoch, use24h: app.use24h)}' : ''}. A copy of what’s here now is kept in Phone copies.',
      const [AskBtn('Replace with backup', true, BtnKind.red)],
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.restoreBackup(state);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    context.watch<AppState>();
    final st = app.s.settings;
    final statusText = app.backupError.isNotEmpty
        ? '⚠ ${app.backupError}'
        : [
            if (st.lastBackup > 0)
              'Last auto-backup ${dueLabel(dstr(st.lastBackup), nowMs()).toLowerCase()} at ${fmtT(st.lastBackup, use24h: app.use24h)}${st.backupName.isNotEmpty ? ' to ${st.backupName}' : ''}.',
            'Auto-backup overwrites one chosen file daily (for example in Google Drive). The phone also keeps a copy from each of the last 7 days, restorable under Phone copies; uninstalling the app deletes them, so keep a backup file elsewhere too.',
          ].join(' ');

    return SettingsScaffold(
      title: 'Backup',
      children: [
        SettingsGroup(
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
        ),
        SettingsGroup(
          title: 'Manual',
          children: [
            SettingsLinkRow(
              label: 'Save backup file (.json)',
              onTap: () => _save('subway-board-backup-${todayStr()}.json', app.backupJson(), 'application/json', 'Backup saved'),
            ),
            SettingsActionRow(
              label: 'Restore from backup file',
              destructive: true,
              chevron: true,
              onTap: _restore,
            ),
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
            style: inter(12.5, FontWeight.w500, height: 1.45, color: app.backupError.isNotEmpty ? pal.red : pal.label),
          ),
        ),
      ],
    );
  }
}
