// The error log (last 50, newest first, user-facing errors left out) and
// "Could not save", which now says why and offers RETRY.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/core/error_log.dart';
import 'package:subwayboard/core/errors.dart';
import 'package:subwayboard/core/model.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/services/platform.dart';
import 'package:subwayboard/ui/error_log_sheet.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(errorLog.clear);

  group('error log', () {
    test('keeps the last 50, newest first', () {
      var t = 1000;
      final log = ErrorLog()..clock = () => t++;
      for (var i = 0; i < 60; i++) {
        log.record('step $i', StateError('failure $i'));
      }
      expect(log.entries, hasLength(ErrorLog.capacity));
      expect(log.entries.first.where, 'step 59');
      expect(log.entries.last.where, 'step 10');
      expect(log.entries.first.message, contains('failure 59'));
      expect(log.entries.first.at, greaterThan(log.entries.last.at));
      log.clear();
      expect(log.entries, isEmpty);
    });

    test('messages already shown to the user are not logged again', () {
      final log = ErrorLog()
        ..recordUnexplained('sync', const UserFacingError('could not connect'))
        ..recordUnexplained('sync', const FormatException('bad date'), StackTrace.current);
      expect(log.entries, hasLength(1));
      expect(log.entries.single.message, contains('bad date'));
      expect(log.entries.single.stack, isNotNull);
    });

    test('a sync that fails on a broken feed is logged; an offline one is not', () async {
      final app = AppState(Alerts(), GoogleAuth())..s.events = [];
      app.s.settings
        ..mode = 'ical'
        ..feeds = [Feed('f1', 'not a link')];
      await app.sync.run(manual: true);
      // "not a calendar URL" is a UserFacingError: it's on the sync line already.
      expect(app.s.settings.lastSyncError, contains('not a calendar URL'));
      expect(errorLog.entries, isEmpty);
      app.dispose();
    });
  });

  group('could not save', () {
    test('the reason is the system\'s own words', () {
      expect(
        saveFailReason(const FileSystemException('x', 'p', OSError('No space left on device', 28))),
        'No space left on device',
      );
      expect(saveFailReason(const FileSystemException('Cannot rename file', 'p')), 'Cannot rename file');
      expect(saveFailReason(const FileSystemException('', 'p')), 'the file could not be written');
    });

    test('a failed save says why, is logged, and RETRY saves once the cause is gone', () async {
      final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}subwayboard-savefail-$pid');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      AppPlatform.useStartArgs(['docs=${dir.path}']);
      final app = AppState(Alerts(), GoogleAuth());
      await app.load(headless: true); // headless: each save writes at once
      final data = File('${dir.path}${Platform.pathSeparator}subway3.json');
      // A folder where the temporary file goes: the write fails.
      final block = Directory('${data.path}.tmp')..createSync(recursive: true);

      app.s.lines.first.name = 'Renamed';
      app.save();
      await app.flush();
      await Future<void>.delayed(Duration.zero);

      final toast = app.toast;
      expect(toast, isNotNull);
      expect(toast!.text, startsWith('Could not save · '));
      expect(toast.text.length, greaterThan('Could not save · '.length));
      expect(toast.action?.label, 'RETRY');
      expect(errorLog.entries.single.where, 'save');
      expect(data.existsSync() && data.readAsStringSync().contains('Renamed'), isFalse);

      block.deleteSync();
      app.runToastAction();
      await app.flush();
      expect(data.readAsStringSync(), contains('Renamed'));

      app.dispose();
      dir.deleteSync(recursive: true);
    });
  });

  testWidgets('About → Error log lists what went wrong and Clear empties it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    errorLog.record('widget update', StateError('channel closed'));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Scaffold(body: ErrorLogRow()),
          ),
        ),
      ),
    );
    expect(find.text('Error log'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Error log'));
    await tester.pumpAndSettle();
    expect(find.textContaining('WIDGET UPDATE'), findsOneWidget);
    expect(find.textContaining('channel closed'), findsOneWidget);
    expect(find.text('COPY ALL'), findsOneWidget);

    await tester.tap(find.text('CLEAR'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing has gone wrong.'), findsOneWidget);
    expect(errorLog.entries, isEmpty);

    await tester.tap(find.bySemanticsLabel('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Empty'), findsOneWidget);
    app.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  });
}
