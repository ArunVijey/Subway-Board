// The foot of Settings: Check for updates (with the version), which finds,
// downloads and installs a newer release, and the error log. Nothing here
// runs unless tapped.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/error_log.dart';
import '../services/platform.dart';
import '../services/updates.dart';
import 'error_log_sheet.dart';
import 'settings_rows.dart';
import 'widgets.dart';

const kAppVersion = '2.11.0';

/// Check for updates: asks GitHub for the latest release and, when it's
/// newer, offers to download and install it. Progress shows in the row.
class UpdateRow extends StatefulWidget {
  const UpdateRow({super.key});

  @override
  State<UpdateRow> createState() => _UpdateRowState();
}

class _UpdateRowState extends State<UpdateRow> with WidgetsBindingObserver {
  String? _status;
  bool _busy = false;
  bool _downloading = false;

  /// Android's install screen is up. Coming back to the app with it gone
  /// means it was cancelled (a finished install restarts the app).
  bool _confirming = false;

  /// A download waiting for "Install unknown apps" to be allowed: tried again,
  /// once, when the user comes back from that setting.
  ({String path, String? sha256, String version})? _waiting;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_confirming) {
      _confirming = false;
      _say(null);
    }
    final w = _waiting;
    if (w == null) return;
    _waiting = null;
    _install(w.path, w.sha256, w.version, retry: false);
  }

  Future<void> _install(String path, String? sha256, String version, {bool retry = true}) async {
    final app = context.read<AppState>();
    _say('Installing…');
    switch (await AppPlatform.installApk(path, sha256)) {
      case 'started':
        _confirming = true;
        _say('Confirm to install');
      case 'permission':
        _say('v$version downloaded');
        if (retry) {
          // The setting is open now; carry on when the user comes back.
          _waiting = (path: path, sha256: sha256, version: version);
          app.showToast('Allow "Install unknown apps" for Subway Board, then come back');
        } else {
          app.showToast('Installs from Subway Board are still off, so the update waits');
        }
      case 'checksum':
        _say(null);
        app.showToast("The download didn't match the release, so nothing was installed");
      default:
        _say(null);
        app.showToast("Couldn't install the update");
    }
  }

  void _say(String? s) {
    if (mounted) setState(() => _status = s);
  }

  String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  Future<void> _check() async {
    if (_busy) return;
    final app = context.read<AppState>();
    _busy = true;
    _say('Checking…');
    final client = http.Client();
    try {
      final r = await latestRelease(client);
      if (compareVersions(r.version, kAppVersion) <= 0) {
        _say('Up to date');
        app.showToast('You have the latest version (v$kAppVersion)');
        return;
      }
      _say('v${r.version} is out');
      if (!mounted) return;
      final size = r.size == null ? '' : ' (${_mb(r.size!)})';
      final notes = r.notes.isEmpty ? '' : '\n\n${r.notes.length > 280 ? '${r.notes.substring(0, 280)}…' : r.notes}';
      final go = await ask<bool>(
        context,
        'Update to ${r.version}',
        'You have $kAppVersion. Download version ${r.version}$size and install it? Your data stays.$notes',
        const [AskBtn('Download and install', true, BtnKind.yellow)],
      );
      if (go != true) {
        _say('v${r.version} is out');
        return;
      }
      var shown = -1;
      _downloading = true;
      final file = await downloadRelease(
        client,
        r,
        await AppPlatform.updatesDir(),
        onProgress: (p) {
          final pct = (p * 100).floor();
          if (pct != shown) _say('Downloading ${shown = pct}%');
        },
      );
      _downloading = false;
      await _install(file.path, r.sha256, r.version);
    } on Object catch (e, st) {
      errorLog.record('update check', e, st);
      _say(null);
      app.showToast("Couldn't reach GitHub. Check your connection and try again");
    } finally {
      client.close();
      _busy = false;
      _downloading = false;
    }
  }

  @override
  Widget build(BuildContext context) => SettingsGroup(
    children: [
      SettingsLinkRow(
        label: 'Check for updates',
        trailing: _status ?? 'v$kAppVersion',
        fade: !_downloading,
        onTap: _check,
      ),
      // Only once something went wrong: an empty log is no use on the hub.
      if (errorLog.entries.isNotEmpty) const ErrorLogRow(),
    ],
  );
}
