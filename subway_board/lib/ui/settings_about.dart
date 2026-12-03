// The foot of Settings: the app and its version (opens the releases on
// GitHub) and Check for updates, which finds, downloads and installs a newer
// release, and the error log. Nothing here runs unless tapped.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/store.dart';
import '../core/error_log.dart';
import '../services/platform.dart';
import '../services/updates.dart';
import 'error_log_sheet.dart';
import 'haptics.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

const kAppVersion = '2.10.1';

/// The app's name and version; tapping it opens the release notes on GitHub.
class AboutCard extends StatelessWidget {
  const AboutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: 'Subway Board, version $kAppVersion. Opens the releases on GitHub.',
      excludeSemantics: true,
      child: Material(
        color: pal.panel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: tapped(() => launchUrl(kReleasesPage, mode: LaunchMode.externalApplication)),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.panelRule),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Subway Board', style: Typo.label(color: pal.ink).tight),
                      const SizedBox(height: 2),
                      Text('Calendar, tasks and money on one departure board.', style: Typo.meta(color: pal.label)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text('v$kAppVersion', style: Typo.label(color: pal.accentInk)),
                const SizedBox(width: 2),
                Icon(Icons.north_east_rounded, size: 16, color: pal.accentInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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
      SettingsLinkRow(label: 'Check for updates', trailing: _status, fade: !_downloading, onTap: _check),
      const ErrorLogRow(),
    ],
  );
}
