// Calendar settings sub-page: board lines, reminders, sync, and .ics import/export.
import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/store.dart';
import '../core/logic.dart';
import '../core/model.dart';
import '../core/util.dart';
import '../services/google_auth.dart';
import 'haptics.dart';
import 'lines.dart';
import 'motion.dart';
import 'settings_calendar_extra.dart';
import 'settings_rows.dart';
import 'theme.dart';
import 'widgets.dart';

void openCalendarSettings(BuildContext context) {
  Navigator.of(context).push(settingsRoute<void>(context, const CalendarSettingsPage(), heroId: 'calendar'));
}

class CalendarSettingsPage extends StatefulWidget {
  const CalendarSettingsPage({super.key});
  @override
  State<CalendarSettingsPage> createState() => _CalendarSettingsPageState();
}

class _CalendarSettingsPageState extends State<CalendarSettingsPage> {
  late final AppState app = context.read<AppState>();
  late String mode = app.s.settings.mode;
  late final _feeds = TextEditingController(text: app.s.settings.feeds.map((f) => f.url).join('\n'));
  late final _client = TextEditingController(text: app.s.settings.clientId);
  bool _connecting = false;
  bool _syncDone = false;
  Timer? _syncDoneTimer;

  @override
  void initState() {
    super.initState();
    _feeds.addListener(_onSyncFieldChanged);
    _client.addListener(_onSyncFieldChanged);
    app.refreshNotify();
  }

  void _onSyncFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _syncDoneTimer?.cancel();
    _feeds.removeListener(_onSyncFieldChanged);
    _client.removeListener(_onSyncFieldChanged);
    _feeds.dispose();
    _client.dispose();
    super.dispose();
  }

  List<String> get _urls => _feeds.text.split(RegExp(r'\s+')).map((u) => u.trim()).where((u) => u.isNotEmpty).toList();

  bool get _syncDirty {
    final st = app.s.settings;
    return mode != st.mode ||
        _urls.join('\n') != st.feeds.map((f) => f.url).join('\n') ||
        _client.text.trim() != st.clientId;
  }

  Future<void> _saveSync() async {
    var removeOld = false;
    final n = app.pendingModeSwitchCount(mode);
    if (n > 0) {
      removeOld =
          await ask<bool>(
            context,
            'Switch sync method?',
            'Remove the $n events from your previous sync? They stay in Google Calendar.',
            const [AskBtn('Remove them', true)],
          ) ==
          true;
      if (!mounted) return;
    }
    app.applySync(mode, _urls, _client.text, removeOld: removeOld);
    final st = app.s.settings;
    if (st.mode == 'none') {
      app.boardEpoch++;
      _markSyncSuccess();
      app.showToast('Saved');
      return;
    }
    if (st.mode == 'ical' && st.feeds.isEmpty) {
      app.showToast('Add an iCal link first');
      return;
    }
    if (st.mode == 'api' && app.clientId.isEmpty) {
      app.showToast('Paste your OAuth Client ID first');
      return;
    }
    await app.runSync(manual: true);
    if (!mounted) return;
    if (st.lastSyncError.isEmpty) {
      app.boardEpoch++;
      _markSyncSuccess();
      app.showToast('Synced · ${st.lastSyncMsg}');
    }
  }

  void _markSyncSuccess() {
    _syncDoneTimer?.cancel();
    setState(() => _syncDone = true);
    _syncDoneTimer = Timer(const Duration(milliseconds: 950), () {
      if (mounted) setState(() => _syncDone = false);
    });
  }

  Future<void> _connect() async {
    if (kGoogleClientId.isEmpty && _client.text.trim().isEmpty) {
      app.showToast('Paste your OAuth Client ID first');
      return;
    }
    app.applySync(mode, _urls, _client.text);
    setState(() => _connecting = true);
    try {
      await app.connectGoogle();
      app.showToast('Connected to Google');
    } on Exception catch (e) {
      debugPrint('Google connect error: $e');
      app.showToast('Could not connect to Google. Try again.');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _disconnect() async {
    await app.disconnectGoogle();
    app.showToast('Disconnected');
  }

  Future<String?> _pickText() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return null;
    return utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
  }

  Future<void> _importIcs() async {
    final text = await _pickText();
    if (text == null || !mounted) return;
    if (!RegExp('BEGIN:VCALENDAR', caseSensitive: false).hasMatch(text)) {
      app.showToast("That isn't an .ics calendar file");
      return;
    }
    final r = app.importIcs(text);
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.showToast('Imported ${r.added} new, ${r.updated} updated');
  }

  Future<void> _save(String name, String text, String mime, String done) async {
    try {
      final uri = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: mime);
      if (uri != null) app.showToast(done);
    } on Exception catch (e) {
      debugPrint('Calendar export error: $e');
      app.showToast('Could not save the file');
    }
  }

  Future<void> _googleImport() async {
    final r = await showSheet<MergeResult>(context, (_) => const GoogleImportSheet());
    if (r == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.switchTab('board');
    app.showToast('Imported ${r.added} new, ${r.updated} updated');
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    context.watch<AppState>();
    final st = app.s.settings;
    final pad = MediaQuery.paddingOf(context);
    final hidden = app.hiddenCount;
    final notifyOn = app.notifyOn;

    String? status;
    Color statusColor = pal.label;
    if (mode == st.mode && mode != 'none') {
      if (app.syncing) {
        status = 'Syncing…';
      } else if (st.lastSyncError.isNotEmpty) {
        status = '⚠ ${st.lastSyncError}';
        statusColor = pal.red;
      } else if (st.lastSync > 0) {
        status = '✓ Synced ${fmtT(st.lastSync, use24h: app.use24h)} · ${st.lastSyncMsg}';
        statusColor = pal.green;
      }
    }
    if (mode == 'api') {
      final who = app.google.email;
      final c = app.gConnected ? '● Connected${who != null ? ' as $who' : ''}' : '○ Not connected';
      status = status == null ? c : '$c · $status';
    }

    const modes = [('none', 'This device only'), ('ical', 'iCal links (read-only)'), ('api', 'Google Calendar')];
    final syncDirty = _syncDirty;
    final showSyncBar = syncDirty || mode != 'none' || _syncDone;
    final syncCanTap = !app.syncing && !_syncDone && (syncDirty || mode != 'none');
    final syncBtnLabel = app.syncing
        ? 'SYNCING…'
        : _syncDone
        ? (st.mode == 'none' ? 'SAVED' : 'SYNCED')
        : (syncDirty ? (mode == 'none' ? 'APPLY SYNC SETTINGS' : 'APPLY & SYNC NOW') : 'SYNC NOW');
    final reduce = MediaQuery.disableAnimationsOf(context);

    return SettingsScaffold(
      title: 'Calendar',
      heroId: 'calendar',
      bottomBar: _StickySyncBar(
        visible: showSyncBar,
        enabled: syncCanTap,
        syncing: app.syncing,
        done: _syncDone,
        label: syncBtnLabel,
        reduce: reduce,
        padBottom: pad.bottom,
        onTap: _saveSync,
      ),
      children: [
        SettingsGroup(
          title: 'Board',
          first: true,
          children: [
            SettingsLinkRow(
              label: 'Lines',
              subtitle: 'Categories, colours and import keywords',
              trailing: '${app.s.lines.length}',
              onTap: () => openLinesPage(context),
            ),
            if (hidden > 0)
              SettingsActionRow(
                label: 'Restore $hidden hidden event${hidden > 1 ? 's' : ''}',
                chevron: true,
                onTap: () {
                  app.restoreHidden();
                  app.showToast(
                    st.mode == 'none'
                        ? 'Hidden events return when you import again'
                        : 'Hidden events return on next sync',
                  );
                },
              ),
          ],
        ),
        const CalendarExtraSettings(),
        SettingsGroup(
          title: 'Alerts',
          children: [
            if (!notifyOn) const NotificationsOffBanner(),
            SettingsValueRow(
              label: 'Event reminder',
              subtitle: 'Default for new events',
              value: kRemind[st.remindDefault]!,
              onTap: () async {
                final x = await pickOption<int>(
                  context,
                  'Event reminder',
                  kRemind.entries.map((e) => (e.key, e.value)).toList(),
                  st.remindDefault,
                );
                if (x != null) app.setRemindDefault(x);
              },
            ),
            SettingsSwitchRow(
              label: 'Chime',
              subtitle: 'Play sound while app is open',
              value: st.sound,
              onChanged: app.setSound,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Sync',
          footer: syncDirty ? 'Tap Apply below to save your calendar sync changes.' : null,
          children: [
            SettingsValueRow(
              label: 'Method',
              value: modes.firstWhere((m) => m.$1 == mode).$2,
              onTap: () async {
                final x = await pickOption<String>(context, 'Sync method', modes, mode);
                if (x != null) setState(() => mode = x);
              },
            ),
            if (mode == 'ical')
              SettingsInlineRow(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('ICAL LINKS, ONE PER LINE', style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
                    const SizedBox(height: 8),
                    SheetField(
                      controller: _feeds,
                      hint: 'https://calendar.google.com/calendar/ical/…/basic.ics',
                      maxLines: 5,
                      keyboard: TextInputType.url,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Checked every 10 minutes while the app is open. Events from these links are read-only here.',
                        style: inter(12, FontWeight.w500, height: 1.45, color: pal.label),
                      ),
                    ),
                  ],
                ),
              ),
            if (mode == 'api') ...[
              if (kGoogleClientId.isEmpty)
                SettingsInlineRow(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('GOOGLE CLIENT ID', style: inter(11, FontWeight.w800, ls: .1, color: pal.label)),
                      const SizedBox(height: 8),
                      SheetField(controller: _client, hint: '…apps.googleusercontent.com'),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Enter your Google Client ID if you use a custom sync setup.',
                          style: inter(12, FontWeight.w500, height: 1.45, color: pal.label),
                        ),
                      ),
                    ],
                  ),
                ),
              if (kGoogleClientId.isNotEmpty && !app.gConnected)
                SettingsInlineRow(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Text(
                    'Sign in to see and edit your Google Calendar events here. Changes sync both ways.',
                    style: inter(12.5, FontWeight.w500, height: 1.45, color: pal.label),
                  ),
                ),
              SettingsActionRow(
                label: _connecting ? 'Connecting…' : (app.gConnected ? 'Reconnect' : 'Sign in with Google'),
                chevron: true,
                onTap: _connecting ? null : _connect,
              ),
              if (app.gConnected) SettingsActionRow(label: 'Disconnect', destructive: true, onTap: _disconnect),
              if (st.calendars.isNotEmpty)
                SettingsInlineRow(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('SHOW CALENDARS', style: cond(13, FontWeight.w800, ls: .08, color: pal.label)),
                      const SizedBox(height: 6),
                      for (final c in st.calendars)
                        InkWell(
                          onTap: tapped(
                            c.id == st.defaultCalId ? null : () => app.setCalendarEnabled(c.id, !c.enabled),
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  Icon(
                                    c.enabled || c.id == st.defaultCalId
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank,
                                    size: 22,
                                    color: c.id == st.defaultCalId ? pal.placeholder : pal.accentInk,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(c.name, style: inter(15, FontWeight.w500, color: pal.ink)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            if (status != null)
              SettingsInlineRow(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(status, style: inter(13, FontWeight.w600, height: 1.4, color: statusColor)),
              ),
          ],
        ),
        SettingsGroup(
          title: 'Import & export',
          children: [
            SettingsLinkRow(label: 'Import a calendar link', onTap: _googleImport),
            SettingsLinkRow(label: 'Import .ics file', onTap: _importIcs),
            SettingsLinkRow(
              label: 'Export .ics file',
              onTap: () => _save('subway-board.ics', app.exportIcsText(), 'text/calendar', 'Calendar exported'),
            ),
          ],
        ),
      ],
    );
  }
}

class _StickySyncBar extends StatefulWidget {
  final bool visible, enabled, syncing, done, reduce;
  final String label;
  final double padBottom;
  final VoidCallback onTap;
  const _StickySyncBar({
    required this.visible,
    required this.enabled,
    required this.syncing,
    required this.done,
    required this.label,
    required this.reduce,
    required this.padBottom,
    required this.onTap,
  });

  @override
  State<_StickySyncBar> createState() => _StickySyncBarState();
}

class _StickySyncBarState extends State<_StickySyncBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: widget.visible ? 1 : 0,
    duration: _forwardDur,
    reverseDuration: _reverseDur,
  );

  Duration get _forwardDur => widget.reduce ? const Duration(milliseconds: 140) : Motion.snappyDur;
  Duration get _reverseDur => widget.reduce ? const Duration(milliseconds: 120) : const Duration(milliseconds: 260);

  @override
  void didUpdateWidget(_StickySyncBar old) {
    super.didUpdateWidget(old);
    _c.duration = _forwardDur;
    _c.reverseDuration = _reverseDur;
    if (widget.visible != old.visible) {
      if (widget.visible) {
        _c.forward();
      } else {
        _c.reverse();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final activeBg = widget.done ? pal.green : ((widget.enabled || widget.syncing) ? kYellow : pal.field);
    final activeFg = widget.done ? onColor(pal.green) : ((widget.enabled || widget.syncing) ? pal.onAccent : pal.sub);
    final content = Container(
      padding: EdgeInsets.fromLTRB(18, 10, 18, 12 + widget.padBottom),
      decoration: BoxDecoration(
        color: pal.bg,
        border: Border(top: BorderSide(color: pal.panelRule)),
      ),
      child: Opacity(
        opacity: (widget.enabled || widget.syncing || widget.done) ? 1 : .45,
        child: Material(
          color: activeBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: widget.enabled ? tapped(widget.onTap) : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.all(14),
              alignment: Alignment.center,
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: widget.reduce ? 120 : 220),
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                child: Row(
                  key: ValueKey('${widget.syncing}-${widget.done}-${widget.label}'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.syncing) ...[
                      SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2.2, color: activeFg),
                      ),
                      const SizedBox(width: 10),
                    ] else if (widget.done) ...[
                      Icon(Icons.check_rounded, size: 20, color: activeFg),
                      const SizedBox(width: 8),
                    ],
                    Text(widget.label, style: cond(15, FontWeight.w800, ls: .06, color: activeFg)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        if (_c.isDismissed && !widget.visible) return const SizedBox.shrink();
        if (widget.reduce) {
          return IgnorePointer(
            ignoring: !widget.visible,
            child: ExcludeSemantics(
              excluding: !widget.visible,
              child: Opacity(opacity: _c.value.clamp(0.0, 1.0), child: content),
            ),
          );
        }
        final slideT = (_c.status == AnimationStatus.reverse ? Curves.easeInCubic : Motion.snappy)
            .transform(_c.value)
            .clamp(0.0, 1.0);
        final fadeT = Curves.easeOut.transform(_c.value).clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: !widget.visible,
          child: ExcludeSemantics(
            excluding: !widget.visible,
            child: ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: slideT,
                child: FractionalTranslation(
                  translation: Offset(0, 1 - slideT),
                  child: Opacity(opacity: fadeT, child: content),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One-time copy of a Google Calendar using its secret iCal address.
class GoogleImportSheet extends StatefulWidget {
  const GoogleImportSheet({super.key});
  @override
  State<GoogleImportSheet> createState() => _GoogleImportSheetState();
}

class _GoogleImportSheetState extends State<GoogleImportSheet> {
  final _url = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final app = context.read<AppState>();
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Paste the secret address first');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await app.importFromUrl(url);
      if (mounted) Navigator.pop(context, r);
    } on Object catch (e) {
      // A malformed calendar can throw any error while parsing; show it as a failed import.
      debugPrint('Google iCal import error: $e');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not import from that link. Check the address and internet connection.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    final hint = inter(14, FontWeight.w500, height: 1.5, color: pal.label);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetHead('Import Google'),
        Text(
          'Copies your Google Calendar events onto the board once. Later changes in Google won’t show up here until you import again.',
          style: hint,
        ),
        const SizedBox(height: 12),
        Text(
          '1. Open calendar.google.com on a computer\n'
          '2. Settings → pick your calendar under “Settings for my calendars”\n'
          '3. Integrate calendar → copy “Secret address in iCal format”\n'
          '4. Paste it below',
          style: hint,
        ),
        const SizedBox(height: 14),
        SheetField(
          controller: _url,
          hint: 'https://calendar.google.com/calendar/ical/…/basic.ics',
          maxLines: 3,
          keyboard: TextInputType.url,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Keep this address private: anyone with it can read the calendar. It is used once and not stored.',
            style: inter(12, FontWeight.w500, height: 1.45, color: pal.label),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_error!, style: inter(13, FontWeight.w600, color: pal.red)),
          ),
        SheetBtn(_busy ? 'Importing…' : 'Import', kind: BtnKind.yellow, onTap: _busy ? null : _go),
      ],
    );
  }
}
