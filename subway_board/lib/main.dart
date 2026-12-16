import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app/store.dart';
import 'core/error_log.dart';
import 'core/quick.dart';
import 'services/alerts.dart';
import 'services/google_auth.dart';
import 'services/health_store.dart';
import 'services/platform.dart';
import 'services/resume.dart';
import 'services/widget_bridge.dart';
import 'ui/lock_screen.dart';
import 'ui/quick_add.dart';
import 'ui/theme.dart';
import 'ui/welcome.dart';

Future<void> main(List<String> args) async {
  final sw = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  logUncaughtErrors();
  AppPlatform.useStartArgs(args);
  // Orientation and notifications are set up alongside, not waited for: both
  // go through the Android side, which is busy starting up, and every alert
  // call waits for its own setup anyway.
  unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));
  final alerts = Alerts();
  unawaited(alerts.init());
  final app = AppState(alerts, GoogleAuth());
  await app.load();
  // A form left open when Android closed the app comes back (ui/shell.dart).
  resume.use(await AppPlatform.docsDir());
  final loaded = sw.elapsedMilliseconds;
  runApp(ChangeNotifierProvider.value(value: app, child: const SubwayApp()));
  // The crash log and usage counts: after the first frame, off the launch path.
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(health.load()));
  if (kProfileMode) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint('startup: loaded $loaded ms, first frame ${sw.elapsedMilliseconds} ms; load steps $loadTimes');
    });
  }
}

/// Errors nothing caught go to the error log (and, in the app, the crash
/// log in About) too; Flutter still reports them
/// as before (the previous handlers run after).
void logUncaughtErrors() {
  final flutter = FlutterError.onError;
  FlutterError.onError = (d) {
    errorLog.record('uncaught${d.library == null ? '' : ' (${d.library})'}', d.exception, d.stack);
    health.recordError(d.exception);
    flutter?.call(d);
  };
  final platform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (e, st) {
    errorLog.record('uncaught', e, st);
    health.recordError(e);
    return platform?.call(e, st) ?? false;
  };
}

/// Started by the home-screen widget when the app isn't open: applies the
/// ticks and adds queued on the widget, saves, refreshes the widget, and waits
/// for more until the widget lets it go.
@pragma('vm:entry-point')
Future<void> widgetWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  logUncaughtErrors();
  final app = AppState(Alerts(), GoogleAuth());
  await app.load(headless: true);
  Future<void> run() async {
    await app.drainWidget();
    await WidgetBridge.idle();
  }

  WidgetBridge.listen(onKick: run);
  await run();
}

/// The widget's + : just the quick-add sheet, over the home screen. It reads
/// the data but never writes it: what's added goes to the widget's queue.
@pragma('vm:entry-point')
Future<void> quickAddMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  logUncaughtErrors();
  final app = AppState(Alerts(), GoogleAuth());
  await app.load(readOnly: true);
  app.relay = WidgetBridge.enqueue;
  final mode = switch (await WidgetBridge.quickMode()) {
    'task' => QMode.task,
    'spend' => QMode.spend,
    _ => QMode.event,
  };
  runApp(ChangeNotifierProvider.value(value: app, child: QuickAddApp(mode)));
}

class QuickAddApp extends StatelessWidget {
  final QMode mode;
  const QuickAddApp(this.mode, {super.key});
  @override
  Widget build(BuildContext context) {
    final theme = context.select<AppState, String>((a) => a.s.settings.theme);
    final accent = context.select<AppState, Accent>((a) => a.accent);
    final wash = context.select<AppState, bool>((a) => a.darkWash);
    final strength = context.select<AppState, AccentStrength>((a) => a.accentStrength);
    final pal = palFor(theme, context).withAccent(accent, darkWash: wash, strength: strength);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(pal),
      color: Colors.transparent,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyleFor(pal),
        child: PalScope(pal: pal, child: child!),
      ),
      home: _QuickHost(mode),
    );
  }
}

class _QuickHost extends StatefulWidget {
  final QMode mode;
  const _QuickHost(this.mode);
  @override
  State<_QuickHost> createState() => _QuickHostState();
}

class _QuickHostState extends State<_QuickHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final app = context.read<AppState>();
      await openQuickAdd(context, mode: widget.mode);
      await app.relayed;
      await SystemNavigator.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    // The shell normally sets this; here there's no shell.
    context.read<AppState>().use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    return const Scaffold(backgroundColor: Colors.transparent);
  }
}

SystemUiOverlayStyle overlayStyleFor(Pal pal) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: pal.light ? Brightness.dark : Brightness.light,
  systemNavigationBarColor: pal.navBar,
  systemNavigationBarIconBrightness: pal.light ? Brightness.dark : Brightness.light,
);

ThemeData appTheme(Pal pal) {
  // Seeded from the accent, so whatever Material draws by itself (dialogs,
  // menus, progress, scrollbars, the text field's own bits) carries it too,
  // then pinned to the board's own colours. On the light paper the bright
  // accent is a fill, not an ink: primary is its dark ink there (white reads
  // on it), and the bright accent is the container with black on it.
  final brightness = pal.light ? Brightness.light : Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: pal.accent,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        primary: pal.light ? pal.accentInk : pal.accent,
        onPrimary: pal.light ? Colors.white : pal.onAccent,
        primaryContainer: pal.accent,
        onPrimaryContainer: pal.onAccent,
        secondaryContainer: pal.accentSoft,
        onSecondaryContainer: pal.ink,
        tertiaryContainer: pal.accent,
        onTertiaryContainer: pal.onAccent,
        surface: pal.panel,
        onSurface: pal.ink,
        onSurfaceVariant: pal.label,
        surfaceTint: pal.accent,
        surfaceContainerLowest: pal.bg,
        surfaceContainerLow: pal.board,
        surfaceContainer: pal.panel,
        surfaceContainerHigh: pal.field,
        surfaceContainerHighest: pal.btn,
        outline: pal.btnCircleBorder,
        outlineVariant: pal.panelRule,
        error: pal.red,
      );
  return ThemeData(
    brightness: brightness,
    scaffoldBackgroundColor: pal.bg,
    canvasColor: pal.panel,
    fontFamily: 'Inter',
    colorScheme: scheme,
    textTheme: Typo.material(),
    dividerTheme: DividerThemeData(color: pal.rule, space: 1, thickness: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pal.accent, linearTrackColor: pal.track),
    appBarTheme: AppBarTheme(
      backgroundColor: pal.bg,
      foregroundColor: pal.text,
      surfaceTintColor: pal.accent,
      elevation: 0,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: pal.accentInk,
      selectionColor: pal.accent.withValues(alpha: .35),
      selectionHandleColor: pal.accentInk,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: pal.text.withValues(alpha: .08),
  );
}

Pal palFor(String theme, BuildContext context) {
  final light = theme == 'light' || (theme == 'system' && MediaQuery.platformBrightnessOf(context) == Brightness.light);
  return light ? Pal.lightPal : Pal.dark;
}

class SubwayApp extends StatelessWidget {
  const SubwayApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.select<AppState, String>((a) => a.s.settings.theme);
    final accent = context.select<AppState, Accent>((a) => a.accent);
    final wash = context.select<AppState, bool>((a) => a.darkWash);
    final strength = context.select<AppState, AccentStrength>((a) => a.accentStrength);
    final pal = palFor(theme, context).withAccent(accent, darkWash: wash, strength: strength);
    return MaterialApp(
      title: 'Subway Board',
      debugShowCheckedModeBanner: false,
      theme: appTheme(pal),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyleFor(pal),
        child: PalScope(
          pal: pal,
          child: LockGate(child: child!),
        ),
      ),
      home: const AppRoot(),
    );
  }
}
