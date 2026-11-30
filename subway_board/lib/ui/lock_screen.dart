// App lock gate and Subway Board dark departure-board lock screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../main.dart' show overlayStyleFor;
import 'motion.dart';
import 'theme.dart';

/// Covers the main app UI when [AppState.locked] is true and blanks the
/// underlying content while keeping its navigation and scroll state intact.
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> {
  bool _promptedThisLock = false;

  @override
  Widget build(BuildContext context) {
    final locked = context.select<AppState, bool>((a) => a.locked);
    final authenticating = context.select<AppState, bool>((a) => a.authenticating);

    if (locked && !_promptedThisLock) {
      _promptedThisLock = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final app = context.read<AppState>();
        if (app.locked && !app.authenticating) {
          unawaited(app.unlock());
        }
      });
    } else if (!locked) {
      _promptedThisLock = false;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: locked,
          child: ExcludeFocus(
            excluding: locked,
            child: Offstage(
              offstage: locked,
              child: widget.child,
            ),
          ),
        ),
        if (locked)
          Positioned.fill(
            child: LockScreen(
              authenticating: authenticating,
              onUnlock: () => unawaited(context.read<AppState>().unlock()),
            ),
          ),
      ],
    );
  }
}

/// Full-screen dark board lock cover shown until the device lock succeeds.
class LockScreen extends StatelessWidget {
  final bool authenticating;
  final VoidCallback onUnlock;
  const LockScreen({
    super.key,
    required this.authenticating,
    required this.onUnlock,
  });

  @override
  Widget build(BuildContext context) {
    const pal = Pal.dark;
    final mq = MediaQuery.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleFor(pal),
      child: PalScope(
        pal: pal,
        child: Scaffold(
          backgroundColor: pal.bg,
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 10 + mq.padding.top, 18, 22 + mq.padding.bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(0, 6, 0, 10),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: pal.text, width: 2)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'SUBWAY BOARD',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: cond(15, FontWeight.w800, ls: .08, color: pal.text),
                            ),
                          ),
                          Text(
                            'LOCKED',
                            style: cond(12, FontWeight.w800, ls: .08, color: kYellow),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 76,
                                height: 76,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: pal.board,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: pal.rule, width: 2),
                                ),
                                child: Icon(Icons.lock_outline_rounded, size: 34, color: kYellow),
                              ),
                              const SizedBox(height: 22),
                              Text(
                                'Subway Board',
                                textAlign: TextAlign.center,
                                style: cond(36, FontWeight.w800, ls: -.01, color: pal.text),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Board locked · Confirm your screen lock to continue',
                                textAlign: TextAlign.center,
                                style: inter(14, FontWeight.w500, height: 1.45, color: pal.sub),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: 'Unlock',
                      excludeSemantics: true,
                      child: Pressable(
                        scale: .97,
                        onTap: authenticating ? null : onUnlock,
                        child: Container(
                          height: 54,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: kYellow,
                            borderRadius: BorderRadius.circular(27),
                          ),
                          child: Text(
                            authenticating ? 'Unlocking…' : 'Unlock',
                            style: cond(18, FontWeight.w800, ls: .06, color: pal.onAccent),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
