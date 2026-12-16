// Reminder notifications (scheduled ahead, so they fire with the app closed)
// and the in-app chime.
import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/error_log.dart';
import 'platform.dart';

/// One alert to schedule.
/// iOS keeps at most 64 pending notifications; stay under that everywhere.
const kMaxScheduledAlerts = 60;

class Alert {
  final int at;
  final String title, body;
  final bool boarding; // true = "Now boarding" (before), false = "Now departing"

  /// 'board' (event and task reminders), 'announce' (platform announcements),
  /// 'summary' (the daily summaries), 'money' (bills due, the evening log
  /// nudge) or [kLowBalKind] (a bill its account may not cover).
  final String kind;

  /// Accent for the notification (the event's line colour, 0xAARRGGBB).
  final int? color;
  const Alert(this.at, this.title, this.body, {this.boarding = false, this.kind = 'board', this.color});
}

/// A low-balance bill warning (shown once per bill occurrence).
const kLowBalKind = 'lowbal';

/// How many daily summaries keep a place whatever else is due first.
const kPinnedSummaries = 2;

/// How many low-balance warnings keep a place too (after the summaries').
const kPinnedLowBalance = 3;

/// [alerts] in time order, at most [max] of them: the soonest, except that
/// the next [kPinnedSummaries] daily summaries (the next morning and evening
/// ones, when both are on) and the next [kPinnedLowBalance] low-balance
/// warnings always get a place, in place of the latest others. Without that,
/// a busy week's reminders could push tomorrow's summary out.
List<Alert> fitAlerts(List<Alert> alerts, int max) {
  final sorted = [...alerts]..sort((a, b) => a.at.compareTo(b.at));
  if (sorted.length <= max) return sorted;
  final out = sorted.take(max).toList();
  final pinned = [
    ...sorted.where((a) => a.kind == 'summary').take(kPinnedSummaries),
    ...sorted.where((a) => a.kind == kLowBalKind).take(kPinnedLowBalance),
  ];
  for (final p in pinned) {
    if (out.contains(p)) continue;
    final i = out.lastIndexWhere((a) => !pinned.contains(a));
    if (i < 0) break;
    out
      ..removeAt(i)
      ..add(p);
  }
  return out..sort((a, b) => a.at.compareTo(b.at));
}

class Alerts {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Future<void>? _starting;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Starts the plugin; everything below waits for it, so it can run alongside the app's own loading.
  Future<void> init() => _starting ??= _init();

  Future<void> _init() async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _ready = true;
    } on Exception catch (e, st) {
      errorLog.record('notifications setup', e, st);
    }
  }

  /// Asks for permission. Returns whether notifications may be shown.
  Future<bool> requestPermission() async {
    await _starting;
    if (!_ready) return false;
    final a = _android;
    if (a != null) return await a.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  Future<bool> enabled() async {
    await _starting;
    if (!_ready) return false;
    final a = _android;
    if (a != null) return await a.areNotificationsEnabled() ?? false;
    return true;
  }

  static const _channels = {
    'boarding': ('Boarding alerts', 'Before a departure', 'chime_boarding'),
    'departing': ('Departure alerts', 'When an event starts', 'chime_departing'),
    'silent': ('Silent alerts', 'Reminders without the chime', null),
    'announce': ('Platform announcements', 'A notice shortly before each event', 'chime_boarding'),
    'money': ('Money', 'Bills due, the evening log reminder and budget alerts', null),
    'summary': ('Daily summary', 'The morning timetable and the evening wrap-up', null),
  };

  NotificationDetails _details(Alert a, {required bool sound}) {
    final ch = switch (a.kind) {
      'money' || kLowBalKind => 'money',
      'summary' => 'summary',
      _ when !sound => 'silent',
      'announce' => 'announce',
      _ => a.boarding ? 'boarding' : 'departing',
    };
    final (name, desc, raw) = _channels[ch]!;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        ch,
        name,
        channelDescription: desc,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        playSound: raw != null || ch == 'money' || ch == 'summary',
        sound: raw == null ? null : RawResourceAndroidNotificationSound(raw),
        color: a.color == null ? null : Color(a.color!),
        // A summary's body is several lines: shown in full when expanded.
        styleInformation: ch == 'summary' ? BigTextStyleInformation(a.body) : null,
      ),
      iOS: DarwinNotificationDetails(
        presentSound: sound,
        sound: sound ? (a.boarding || a.kind == 'announce' ? 'chime_boarding.wav' : 'chime_departing.wav') : null,
      ),
    );
  }

  /// What was last handed to the system, so an unchanged list isn't cancelled
  /// and re-registered (each one is an alarm plus a write the plugin keeps).
  String? _scheduled;

  /// Replaces every pending reminder with [alerts].
  Future<void> schedule(List<Alert> alerts, {required bool sound}) async {
    await _starting;
    if (!_ready) return;
    try {
      final exact = await _android?.canScheduleExactNotifications() ?? true;
      final sig = [
        sound,
        exact,
        for (final a in alerts) '${a.at}|${a.kind}|${a.boarding}|${a.color}|${a.title}|${a.body}',
      ].join('\n');
      if (sig == _scheduled) return;
      _scheduled = null;
      await _plugin.cancelAllPendingNotifications();
      if (alerts.isEmpty) {
        _scheduled = sig;
        return;
      }
      var id = 1;
      for (final a in alerts) {
        await _plugin.zonedSchedule(
          id: id++,
          scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, a.at),
          notificationDetails: _details(a, sound: sound),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
          title: a.title,
          body: a.body,
        );
      }
      _scheduled = sig;
    } on Exception catch (e, st) {
      errorLog.record('schedule reminders', e, st);
    }
  }

  /// Shows a notification right away (budget alerts).
  Future<void> showNow(int id, String title, String body) async {
    await _starting;
    if (!_ready) return;
    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details(Alert(0, title, body, kind: 'money'), sound: true),
      );
    } on Exception catch (e, st) {
      errorLog.record('money alert', e, st);
    }
  }

  Future<void> cancelAll() async {
    await _starting;
    _scheduled = null;
    if (_ready) await _plugin.cancelAllPendingNotifications();
  }

  /// Plays the chime now (res/raw, the same sound as the notifications).
  Future<void> chime({required bool boarding}) => AppPlatform.chime(boarding: boarding);
}
