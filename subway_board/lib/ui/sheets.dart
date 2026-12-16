// Bottom sheets and dialogs: showSheet, sheet heading and buttons, ask, pickOption, and the themed date and time pickers.
part of 'widgets.dart';

/// Opens a bottom sheet with the web app's look. [scrolls] false: the contents
/// get the sheet's bounded height and scroll themselves (to pin a button below).
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder, {bool scrolls = true}) {
  final pal = Pal.of(context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  // The status bar's height from the window itself: the page's MediaQuery
  // (inside a Scaffold) and the sheet's own both have it removed.
  final topSafe = MediaQueryData.fromView(View.of(context)).viewPadding.top;
  // The frame below follows the keyboard, so it rebuilds on every frame the
  // keyboard moves. The contents are made once and handed back unchanged,
  // which lets Flutter skip them; they still rebuild on their own changes.
  Widget? content;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: pal.scrim,
    sheetAnimationStyle: AnimationStyle(
      duration: reduce ? Motion.reduced : Motion.smoothDur,
      reverseDuration: Duration(milliseconds: reduce ? 100 : 280),
      curve: reduce ? Curves.linear : Motion.smooth,
    ),
    builder: (ctx) => PalScope(
      pal: pal,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ConstrainedBox(
          // Never taller than the space between the status bar and the
          // keyboard, so the top row can't slide under the clock.
          constraints: BoxConstraints(
            maxHeight: math.max(
              0,
              math.min(
                MediaQuery.sizeOf(ctx).height * .9,
                MediaQuery.sizeOf(ctx).height - MediaQuery.viewInsetsOf(ctx).bottom - topSafe - 8,
              ),
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            padding: EdgeInsets.fromLTRB(18, 20, 18, 20 + MediaQuery.paddingOf(ctx).bottom),
            child: scrolls ? SingleChildScrollView(child: content ??= builder(ctx)) : content ??= builder(ctx),
          ),
        ),
      ),
    ),
  );
}

/// Sheet title row: big condensed title + ✕ (>= 48dp touch target).
class SheetHead extends StatelessWidget {
  final String title;
  const SheetHead(this.title, {super.key});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              label: title,
              excludeSemantics: true,
              child: Text(title.toUpperCase(), style: Typo.headline(color: pal.ink)),
            ),
          ),
          Semantics(
            button: true,
            label: 'Close',
            excludeSemantics: true,
            child: Pressable(
              scale: .85,
              onTap: () => Navigator.pop(context),
              child: SizedBox(
                width: kMinTap,
                height: kMinTap,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pal.btn, shape: BoxShape.circle),
                    child: Icon(Icons.close_rounded, size: 18, color: pal.ink),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum BtnKind { plain, yellow, red }

/// Full-width uppercase button used in sheets.
class SheetBtn extends StatelessWidget {
  final String label;
  final BtnKind kind;
  final VoidCallback? onTap;
  const SheetBtn(this.label, {super.key, this.kind = BtnKind.plain, this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final (bg, fg) = switch (kind) {
      BtnKind.yellow => (pal.accent, pal.onAccent),
      BtnKind.red => (pal.redBtn, Colors.white),
      BtnKind.plain => (pal.btn, pal.ink),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Pressable(
        scale: .97,
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: kMinTap),
            padding: const EdgeInsets.all(14),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Text(label.toUpperCase(), style: Typo.label(color: fg)),
          ),
        ),
      ),
    );
  }
}

class AskBtn<T> {
  final String label;
  final T value;
  final BtnKind kind;
  const AskBtn(this.label, this.value, [this.kind = BtnKind.plain]);
}

/// Confirmation sheet; resolves to the tapped button's value, or null on cancel.
Future<T?> ask<T>(BuildContext context, String title, String text, List<AskBtn<T>> btns) {
  return showSheet<T>(context, (ctx) {
    final pal = Pal.of(ctx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(title.toUpperCase(), style: Typo.headline(color: pal.ink)),
        ),
        if (text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              text,
              style: Typo.body(color: pal.label, height: kProseHeight),
            ),
          ),
        for (final b in btns) SheetBtn(b.label, kind: b.kind, onTap: () => Navigator.pop(ctx, b.value)),
        SheetBtn('Cancel', onTap: () => Navigator.pop(ctx)),
      ],
    );
  });
}

/// Option list sheet (stands in for the web app's <select>).
Future<T?> pickOption<T>(BuildContext context, String title, List<(T, String)> options, T current) {
  return showSheet<T>(context, (ctx) {
    final pal = Pal.of(ctx);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHead(title),
        for (final (v, label) in options)
          InkWell(
            onTap: tapped(() => Navigator.pop(ctx, v)),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: pal.panelRule)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label, style: Typo.body(color: pal.ink)),
                  ),
                  if (v == current) Icon(Icons.check, color: pal.accentInk, size: 20),
                ],
              ),
            ),
          ),
      ],
    );
  });
}

AppState? _maybeApp(BuildContext context) {
  try {
    return Provider.of<AppState>(context, listen: false);
  } on ProviderNotFoundException catch (_) {
    // Shown outside the app (tests, previews): no app state to read.
    return null;
  }
}

class _WeekStartMaterialLocalizations extends DefaultMaterialLocalizations {
  final int _firstDay;
  const _WeekStartMaterialLocalizations(this._firstDay);
  @override
  int get firstDayOfWeekIndex => _firstDay;
}

class _WeekStartLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  final int firstDayIndex;
  const _WeekStartLocalizationsDelegate(this.firstDayIndex);
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) async => _WeekStartMaterialLocalizations(firstDayIndex);
  @override
  bool shouldReload(_WeekStartLocalizationsDelegate old) => old.firstDayIndex != firstDayIndex;
}

/// Date picker themed to match.
Future<DateTime?> pickDate(BuildContext context, DateTime initial, {int? weekStart}) {
  final pal = Pal.of(context);
  final ws = normalizeWeekStart(weekStart ?? _maybeApp(context)?.calendarPrefs.weekStart);
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
    builder: (ctx, child) => Theme(
      data: pickerTheme(pal),
      child: Localizations.override(context: ctx, delegates: [_WeekStartLocalizationsDelegate(ws % 7)], child: child),
    ),
  );
}

/// The time picker, themed to match. [helpText] replaces its "Select time"
/// heading ("ENDS" for an event's end).
Future<TimeOfDay?> pickTime(BuildContext context, TimeOfDay initial, {bool? use24h, String? helpText}) {
  final pal = Pal.of(context);
  final u24 = use24h ?? _maybeApp(context)?.use24h;
  return showTimePicker(
    context: context,
    initialTime: initial,
    helpText: helpText,
    builder: (ctx, child) {
      final themed = Theme(data: pickerTheme(pal), child: child!);
      if (u24 == null) return themed;
      return MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: u24),
        child: themed,
      );
    },
  );
}

ThemeData pickerTheme(Pal pal) {
  final scheme = pal.light
      ? ColorScheme.light(primary: pal.onBg, onPrimary: pal.accent, surface: pal.panel, onSurface: pal.ink)
      : ColorScheme.dark(primary: pal.accent, onPrimary: pal.onAccent, surface: pal.panel, onSurface: pal.ink);
  final base = ThemeData(
    // The time picker paints the chosen AM / PM with the tertiary container, teal
    // unless it's set: match the chosen hour instead.
    colorScheme: scheme.copyWith(tertiaryContainer: scheme.primary, onTertiaryContainer: scheme.onPrimary),
    useMaterial3: true,
    fontFamily: 'Inter',
    textTheme: Typo.material(),
  );
  // The pickers speak the board's type too, not Material's own scale.
  return base.copyWith(
    datePickerTheme: DatePickerThemeData(
      headerHelpStyle: Typo.tag(),
      headerHeadlineStyle: Typo.headline(),
      rangePickerHeaderHelpStyle: Typo.tag(),
      rangePickerHeaderHeadlineStyle: Typo.headline(),
      weekdayStyle: Typo.tag(),
      dayStyle: Typo.body().num,
      yearStyle: Typo.body().num,
    ),
    timePickerTheme: TimePickerThemeData(
      helpTextStyle: Typo.tag(),
      hourMinuteTextStyle: Typo.hero(),
      dayPeriodTextStyle: Typo.label(),
      dialTextStyle: Typo.body().num,
    ),
    // (The month and year above the days, "December 2026", is titleSmall: a label.)
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: Typo.label())),
  );
}

/// The yellow pill in a page header that jumps back to today (or this month).
