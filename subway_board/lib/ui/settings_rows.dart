// Shared settings UI primitives: grouped cards, row types, notifications banner, and page frame.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../main.dart' show palFor;
import 'haptics.dart';
import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shared page frame for the Settings hub and sub-pages.
class SettingsScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? bottomBar;
  final String? heroId;

  /// The hub closes Settings (✕); sub-pages go back one level (‹).
  final bool hub;
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.children,
    this.bottomBar,
    this.heroId,
    this.hub = false,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final pad = MediaQuery.paddingOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final body = HeadWash(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(18, 10 + pad.top, 18, 0),
                child: PageHead(
                  title: title,
                  titleHeroTag: heroId == null ? null : 'settings-title-$heroId',
                  trailing: hub
                      ? const CloseCircleBtn()
                      : CircleBtn(
                          label: 'Back',
                          onTap: () => Navigator.pop(context),
                          child: Icon(Icons.arrow_back_rounded, size: 20, color: pal.text),
                        ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    4,
                    18,
                    (bottomBar == null ? 28 : 16) + (bottomBar == null ? pad.bottom : 0),
                  ),
                  children: children,
                ),
              ),
              ?bottomBar,
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: heroId == null || reduce ? pal.bg : Colors.transparent,
      body: heroId == null
          ? body
          : Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(decoration: BoxDecoration(color: pal.bg)),
                ),
                Positioned.fill(
                  child: HeroMode(
                    enabled: !reduce,
                    child: Hero(
                      tag: 'settings-surface-$heroId',
                      createRectTween: (begin, end) => MaterialRectArcTween(begin: begin, end: end),
                      flightShuttleBuilder: (_, anim, _, _, _) => AnimatedBuilder(
                        animation: anim,
                        builder: (_, _) {
                          final t = Curves.easeOutCubic.transform(anim.value);
                          final shuttleOpacity =
                              1.0 - const Interval(0.35, 0.75, curve: Curves.easeOut).transform(anim.value);
                          return Opacity(
                            opacity: shuttleOpacity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color.lerp(pal.panel, pal.bg, t),
                                borderRadius: BorderRadius.circular(16 * (1 - t)),
                                border: Border.all(color: pal.panelRule.withValues(alpha: pal.panelRule.a * (1 - t))),
                              ),
                            ),
                          );
                        },
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
                body,
              ],
            ),
    );
  }
}

/// Pushes a settings sub-page while preserving AppState and PalScope (live in the app, captured in tests).
/// When [heroId] is given, uses a container-transform transition (or a plain short fade under reduce motion).
Route<T> settingsRoute<T>(BuildContext context, Widget page, {String? heroId}) {
  final app = context.read<AppState>();
  final pal = Pal.of(context);
  final hasOuterPal = Navigator.of(context).context.dependOnInheritedWidgetOfExactType<PalScope>() != null;
  final reduce = MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<T>(
    transitionDuration: reduce ? const Duration(milliseconds: 140) : Motion.smoothDur,
    reverseTransitionDuration: reduce ? const Duration(milliseconds: 120) : const Duration(milliseconds: 340),
    pageBuilder: (ctx, _, _) {
      final wrapped = ChangeNotifierProvider.value(value: app, child: page);
      if (hasOuterPal) return wrapped;
      final theme = ctx.select<AppState, String>((a) => a.s.settings.theme);
      return PalScope(pal: palFor(theme, ctx).light == pal.light ? pal : palFor(theme, ctx), child: wrapped);
    },
    transitionsBuilder: (ctx, anim, _, child) {
      if (MediaQuery.disableAnimationsOf(ctx)) {
        return FadeTransition(opacity: anim, child: child);
      }
      if (heroId != null) {
        final fade = CurvedAnimation(
          parent: anim,
          curve: const Interval(0.25, 0.75, curve: Curves.easeOut),
          reverseCurve: const Interval(0.25, 0.75, curve: Curves.easeIn),
        );
        return FadeTransition(opacity: fade, child: child);
      }
      return SlideTransition(
        position: Tween(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(CurvedAnimation(parent: anim, curve: Motion.smooth, reverseCurve: Curves.easeInCubic)),
        child: child,
      );
    },
  );
}

/// Grouped rounded card with condensed caps heading and optional footer help text.
class SettingsGroup extends StatelessWidget {
  final String? title;
  final String? footer;
  final List<Widget> children;
  final bool first;
  const SettingsGroup({super.key, this.title, this.footer, required this.children, this.first = false});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) rows.add(Container(height: 1, color: pal.panelRule));
      rows.add(children[i]);
    }
    return Padding(
      padding: EdgeInsets.only(top: first ? 8 : 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(title!.toUpperCase(), style: cond(14, FontWeight.w800, ls: .08, color: pal.label)),
            ),
          Container(
            decoration: BoxDecoration(
              color: pal.panel,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: pal.panelRule),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(footer!, style: inter(12.5, FontWeight.w500, height: 1.45, color: pal.label)),
            ),
        ],
      ),
    );
  }
}

/// Switch row: whole row toggles, label + optional subtitle on the left, PillSwitch on the right.
class SettingsSwitchRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  const SettingsSwitchRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final enabled = onChanged != null;
    final on = value && enabled;
    return Semantics(
      toggled: on,
      enabled: enabled,
      label: subtitle == null ? label : '$label, $subtitle',
      child: InkWell(
        onTap: enabled ? tapped(() => onChanged!(!value)) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: inter(16, FontWeight.w500, color: enabled ? pal.rowLabel : pal.placeholder),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 120 : 200),
                            layoutBuilder: (cur, prev) =>
                                Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                            child: Text(
                              subtitle!,
                              key: ValueKey(subtitle),
                              style: inter(
                                12.5,
                                FontWeight.w500,
                                height: 1.35,
                                color: enabled ? pal.label : pal.placeholder,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ExcludeSemantics(
                  child: PillSwitch(value: value, onChanged: onChanged),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Value row: label + optional subtitle on the left, value + chevron on the right, opens a picker.
class SettingsValueRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final String value;
  final Widget? valueLeading;
  final VoidCallback? onTap;
  const SettingsValueRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    this.valueLeading,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final enabled = onTap != null;
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: '$label, $value',
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? tapped(onTap) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: inter(16, FontWeight.w500, color: enabled ? pal.rowLabel : pal.placeholder),
                        ),
                        if (subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: AnimatedSwitcher(
                              duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 120 : 200),
                              layoutBuilder: (cur, prev) =>
                                  Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                              child: Text(
                                subtitle!,
                                key: ValueKey(subtitle),
                                style: inter(
                                  12.5,
                                  FontWeight.w500,
                                  height: 1.35,
                                  color: enabled ? pal.label : pal.placeholder,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .55),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (valueLeading != null) ...[valueLeading!, const SizedBox(width: 7)],
                        Flexible(
                          child: AnimatedSwitcher(
                            duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 120 : 200),
                            layoutBuilder: (cur, prev) =>
                                Stack(alignment: Alignment.centerRight, children: [...prev, ?cur]),
                            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                            child: Text(
                              value,
                              key: ValueKey(value),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: inter(15, FontWeight.w500, color: enabled ? pal.label : pal.placeholder),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.chevron_right_rounded, size: 22, color: pal.placeholder),
                      ],
                    ),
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

/// Link row: label + optional subtitle on the left, optional trailing text + chevron on the right.
class SettingsLinkRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final String? trailing;
  final VoidCallback onTap;
  const SettingsLinkRow({super.key, required this.label, this.subtitle, this.trailing, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Semantics(
      button: true,
      label: [label, ?trailing, ?subtitle].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: tapped(onTap),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: inter(16, FontWeight.w500, color: pal.rowLabel),
                        ),
                        if (subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(subtitle!, style: inter(12.5, FontWeight.w500, height: 1.35, color: pal.label)),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 120 : 200),
                        layoutBuilder: (cur, prev) =>
                            Stack(alignment: Alignment.centerRight, children: [...prev, ?cur]),
                        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                        child: Text(
                          trailing!,
                          key: ValueKey(trailing),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(14, FontWeight.w500, color: pal.label),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 22, color: pal.placeholder),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Action / destructive row: taps trigger an action (destructive rows render in red).
class SettingsActionRow extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool destructive;
  final bool chevron;
  final VoidCallback? onTap;
  const SettingsActionRow({
    super.key,
    required this.label,
    this.subtitle,
    this.destructive = false,
    this.chevron = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final enabled = onTap != null;
    final fg = !enabled ? pal.placeholder : (destructive ? pal.red : pal.rowLabel);
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: subtitle == null ? label : '$label, $subtitle',
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? tapped(onTap) : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: inter(16, destructive ? FontWeight.w600 : FontWeight.w500, color: fg),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(subtitle!, style: inter(12.5, FontWeight.w500, height: 1.35, color: pal.label)),
                        ),
                    ],
                  ),
                ),
                if (chevron) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 22, color: pal.placeholder),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Container for custom inline controls (like fields, checklists, status text) inside a SettingsGroup.
class SettingsInlineRow extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const SettingsInlineRow({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Padding(padding: padding, child: child);
}

/// Banner shown at top of an alerts group when Notifications is off.
class NotificationsOffBanner extends StatelessWidget {
  const NotificationsOffBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final app = context.read<AppState>();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      color: pal.infoBg,
      child: Row(
        children: [
          Icon(Icons.notifications_off_outlined, size: 20, color: pal.infoFg),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Notifications are off', style: inter(14, FontWeight.w600, color: pal.infoFg)),
          ),
          const SizedBox(width: 8),
          Pressable(
            scale: .94,
            onTap: () async {
              final ok = await app.setNotify(true);
              if (!ok) app.showToast('Notifications are blocked in phone settings');
              await app.refreshNotify();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 40),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: kYellow, borderRadius: BorderRadius.circular(10)),
                child: Text('TURN ON', style: cond(13, FontWeight.w800, ls: .06, color: pal.onAccent)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
