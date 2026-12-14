// Settings → About → Error log: what went wrong since the app opened, newest
// first, to copy into a bug report. Kept in memory only (see core/error_log.dart).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/error_log.dart';
import '../core/util.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

/// The row under Check for updates: how many entries, and opens the log.
class ErrorLogRow extends StatefulWidget {
  const ErrorLogRow({super.key});

  @override
  State<ErrorLogRow> createState() => _ErrorLogRowState();
}

class _ErrorLogRowState extends State<ErrorLogRow> {
  @override
  Widget build(BuildContext context) {
    final n = errorLog.entries.length;
    return SettingsLinkRow(
      label: 'Error log',
      trailing: n == 0 ? 'Empty' : '$n',
      onTap: () async {
        final app = context.read<AppState>();
        await showSheet<void>(context, (_) => ChangeNotifierProvider.value(value: app, child: const _ErrorLogSheet()));
        if (mounted) setState(() {}); // cleared, or new entries since
      },
    );
  }
}

class _ErrorLogSheet extends StatefulWidget {
  const _ErrorLogSheet();

  @override
  State<_ErrorLogSheet> createState() => _ErrorLogSheetState();
}

class _ErrorLogSheetState extends State<_ErrorLogSheet> {
  /// Read once: the list doesn't move while it is being read.
  late List<ErrorEntry> _entries = errorLog.entries;

  String _time(ErrorEntry e, bool use24h) => '${dstr(e.at)} ${fmtT(e.at, use24h: use24h)}';

  String _asText(bool use24h) => [
    'Subway Board error log',
    for (final e in _entries) '${_time(e, use24h)} · ${e.where}: ${e.message}${e.stack == null ? '' : '\n${e.stack}'}',
  ].join('\n\n');

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    final use24h = app.use24h;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Error log'),
        Text(
          'The last ${ErrorLog.capacity} things that went wrong since the app opened. '
          'Nothing here leaves the phone, and it empties when the app closes.',
          style: Typo.meta(color: pal.label, height: kProseHeight),
        ),
        const SizedBox(height: 14),
        if (_entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(
              'Nothing has gone wrong.',
              textAlign: TextAlign.center,
              style: Typo.body(color: pal.sub),
            ),
          )
        else
          for (final e in _entries)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: pal.panelRule)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_time(e, use24h)} · ${e.where}'.toUpperCase(), style: Typo.tag(color: pal.sub)),
                  const SizedBox(height: 4),
                  SelectableText(
                    e.message,
                    style: Typo.meta(color: pal.ink, height: kProseHeight),
                  ),
                ],
              ),
            ),
        if (_entries.isNotEmpty) ...[
          const SizedBox(height: 6),
          SheetBtn(
            'Copy all',
            kind: BtnKind.yellow,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: _asText(use24h)));
              app.showToast('Error log copied');
            },
          ),
          SheetBtn(
            'Clear',
            onTap: () => setState(() {
              errorLog.clear();
              _entries = errorLog.entries;
            }),
          ),
        ],
      ],
    );
  }
}
