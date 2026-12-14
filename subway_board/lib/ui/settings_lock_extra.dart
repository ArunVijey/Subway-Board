// Privacy settings group (App lock) shown on the Money settings page.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../services/platform.dart';
import 'settings_rows.dart';

/// Privacy section in Money settings containing the global App lock toggle.
class SettingsLockGroup extends StatefulWidget {
  const SettingsLockGroup({super.key});

  @override
  State<SettingsLockGroup> createState() => _SettingsLockGroupState();
}

class _SettingsLockGroupState extends State<SettingsLockGroup> with WidgetsBindingObserver {
  bool? _canLock;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshCanLock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshCanLock());
    }
  }

  Future<void> _refreshCanLock() async {
    final ok = await AppPlatform.canLock();
    if (mounted && _canLock != ok) {
      setState(() => _canLock = ok);
    }
  }

  @override
  Widget build(BuildContext context) {
    context.select<AppState, (bool, bool)>((a) => (a.lock.enabled, a.widgetPrivate));
    final app = context.read<AppState>();
    final on = app.lock.enabled;
    final can = _canLock;
    final subtitle = can == false
        ? 'Set a screen lock in phone settings first'
        : 'Locks the whole app with your screen lock';

    return SettingsGroup(
      title: 'Privacy',
      children: [
        SettingsSwitchRow(
          label: 'App lock',
          subtitle: subtitle,
          value: on,
          onChanged: can == true && !_busy
              ? (v) async {
                  setState(() => _busy = true);
                  try {
                    await app.lock.setEnabled(v);
                    await _refreshCanLock();
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                }
              : null,
        ),
        if (on)
          SettingsSwitchRow(
            label: 'Hide details on the widget',
            subtitle: app.widgetPrivate
                ? 'Times and lines only: no titles, places or amounts'
                : 'The widget shows everything, even while locked',
            value: app.widgetPrivate,
            onChanged: app.setWidgetPrivate,
          ),
      ],
    );
  }
}
