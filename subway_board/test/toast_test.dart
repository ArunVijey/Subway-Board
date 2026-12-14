import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:subwayboard/app/store.dart';
import 'package:subwayboard/services/alerts.dart';
import 'package:subwayboard/services/google_auth.dart';
import 'package:subwayboard/ui/settings.dart';
import 'package:subwayboard/ui/theme.dart';

void main() {
  testWidgets('a toast shows over Settings, not just under it', (t) async {
    final app = AppState(Alerts(), GoogleAuth())..s.events = [];
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(
          home: PalScope(
            pal: Pal.dark,
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(onPressed: () => openSettings(context), child: const Text('open')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    app.showToast('You have the latest version');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('You have the latest version'), findsOneWidget);
    // With no Material above it, Flutter draws the text with warning underlines.
    expect(find.ancestor(of: find.text('You have the latest version'), matching: find.byType(Material)), findsWidgets);
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
  });
}
