// The toast: a short message at the foot of the screen, with an optional action.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import 'haptics.dart';
import 'motion.dart';
import 'theme.dart';

/// [page] with the toast over it, for routes pushed over the shell.
Widget withToasts(Widget page) => Stack(fit: StackFit.expand, children: [page, const ToastLayer()]);

/// The app's toast, at the foot of the screen. In the shell (above the tab
/// bar) and in every page pushed over it, so a message from Settings, Search
/// or a Money page is seen there too (see [withToasts]).
class ToastLayer extends StatefulWidget {
  const ToastLayer({super.key});
  @override
  State<ToastLayer> createState() => _ToastLayerState();
}

class _ToastLayerState extends State<ToastLayer> {
  ToastMsg? _last; // kept while fading out

  @override
  Widget build(BuildContext context) {
    final t = context.select<AppState, ToastMsg?>((a) => a.toast);
    final app = context.read<AppState>();
    final pal = Pal.of(context);
    if (t != null) _last = t;
    final shown = _last;
    final on = t != null;
    return Positioned(
      left: 0,
      right: 0,
      // Clear of the system bar on pushed pages; the shell's body ends above its tab bar.
      bottom: 16 + MediaQuery.paddingOf(context).bottom,
      // Its own Material: over a pushed page it sits outside that page's
      // Scaffold, and text with no Material above it is drawn underlined.
      child: Material(
        type: MaterialType.transparency,
        child: IgnorePointer(
          ignoring: !on || t.action == null,
          // Springs up with a little overshoot; drops away on an ease-in.
          child: AnimatedSlide(
            duration: on ? Motion.bouncyDur : Motion.swap,
            curve: on ? Motion.bouncy : Curves.easeInCubic,
            offset: on ? Offset.zero : const Offset(0, .6),
            child: AnimatedOpacity(
              duration: Duration(milliseconds: on ? 200 : 240),
              opacity: on ? 1 : 0,
              child: Center(
                child: shown == null
                    ? const SizedBox.shrink()
                    : Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .9),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 15),
                        decoration: BoxDecoration(
                          color: pal.toastBg,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [BoxShadow(color: pal.shadow, blurRadius: 30, offset: const Offset(0, 10))],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(shown.text, style: inter(14, FontWeight.w700, color: pal.toastFg)),
                            ),
                            if (shown.action != null) ...[
                              const SizedBox(width: 12),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: tapped(app.runToastAction),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minWidth: kMinTap, minHeight: kMinTap),
                                  child: Center(
                                    widthFactor: 1,
                                    heightFactor: 1,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                                      decoration: BoxDecoration(
                                        color: pal.toastActionBg,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        shown.action!.label,
                                        style: inter(12, FontWeight.w900, color: kYellow),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
