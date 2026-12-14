// Shown instead of the app when the saved data couldn't be read at launch:
// says so, and offers a backup or a fresh start. Nothing is written until the
// user picks one (AppState.held).
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../services/backup.dart';
import 'files.dart';
import 'settings_backup.dart';
import 'theme.dart';
import 'toast.dart';
import 'widgets.dart';

class RecoveryPage extends StatelessWidget {
  const RecoveryPage({super.key});

  Future<void> _restore(BuildContext context, AppState app) async {
    final from = await pickOption<String>(context, 'Restore a backup', [
      if (BackupFile.supported) ('phone', 'From a phone copy'),
      ('file', 'From a backup file'),
    ], '');
    if (from == null || !context.mounted) return;
    final text = from == 'phone' ? await pickPhoneCopy(context, app) : await pickTextFile();
    if (text != null && context.mounted) await restoreBackupText(context, app, text);
  }

  Future<void> _fresh(BuildContext context, AppState app) async {
    final ok = await ask<bool>(
      context,
      'Start fresh?',
      'The app starts empty. The copy of the unreadable data stays on this phone.',
      const [AskBtn('Start fresh', true, BtnKind.red)],
    );
    if (ok == true) app.startFresh();
  }

  @override
  Widget build(BuildContext context) {
    final kept = context.select<AppState, String?>((a) => a.unreadable);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    final mq = MediaQuery.of(context);
    final name = (kept ?? '').split(RegExp(r'[/\\]')).last;
    return withToasts(
      Scaffold(
        backgroundColor: pal.bg,
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 16 + mq.padding.top, 18, 16 + mq.padding.bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(0, 6, 0, 10),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: pal.text, width: 2)),
                    ),
                    child: Text('SUBWAY BOARD', style: Typo.label(color: pal.text)),
                  ),
                  const SizedBox(height: 24),
                  Text('DATA', style: Typo.tag(color: pal.red)),
                  const SizedBox(height: 6),
                  Semantics(
                    header: true,
                    child: Text('Your data couldn’t be read.', style: Typo.headline(color: pal.text)),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    kept == null || kept.isEmpty
                        ? 'The file is left as it was. Restore a backup, or start fresh.'
                        : 'A copy was kept. Restore a backup, or start fresh.',
                    style: Typo.body(height: kProseHeight, color: pal.sub),
                  ),
                  if (name.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(name, style: Typo.caption(color: pal.placeholder)),
                  ],
                  const Spacer(),
                  SheetBtn('Restore a backup', kind: BtnKind.yellow, onTap: () => _restore(context, app)),
                  SheetBtn('Start fresh', onTap: () => _fresh(context, app)),
                  const SizedBox(height: 12),
                  Text(
                    'Nothing is saved until you pick one.',
                    textAlign: TextAlign.center,
                    style: Typo.caption(height: kProseHeight, color: pal.placeholder),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
