import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';

/// On-device reminders (Android/iOS). Every sync cancels and re-schedules
/// the next [maxScheduled] alerts, so edits and deletes are always reflected.
/// Web has no scheduled notifications; email reminders cover it.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  static const maxScheduled = 60; // iOS allows 64 pending
  static const alertHour = 9; // expiry alerts fire at 9:00 local time

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Set by the app so tapping a notification opens the right screen.
  void Function(String route)? onOpen;

  bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> init() async {
    if (!supported || _ready) return;
    tzdata.initializeTimeZones();
    try {
      final name = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        final route = r.payload;
        if (route != null && route.isNotEmpty) onOpen?.call(route);
      },
    );
    _ready = true;
  }

  Future<void> requestPermission() async {
    if (!supported) return;
    await init();
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  /// Route to open when the app was launched by tapping a notification.
  Future<String?> launchRoute() async {
    if (!supported) return null;
    await init();
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details?.didNotificationLaunchApp ?? false) return details!.notificationResponse?.payload;
    return null;
  }

  Future<void> sync({required List<VaultRecord> records, required List<Note> notes}) async {
    if (!supported) return;
    await init();
    final alerts = upcomingAlerts(records: records, notes: notes, now: DateTime.now())
        .take(maxScheduled)
        .toList();
    await _plugin.cancelAll();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'reckip_reminders',
        'Reminders',
        channelDescription: 'Document expiry and note reminders',
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(),
    );
    for (var i = 0; i < alerts.length; i++) {
      final a = alerts[i];
      await _plugin.zonedSchedule(
        i,
        a.title,
        a.body,
        tz.TZDateTime.from(a.at, tz.local),
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: a.route,
      );
    }
  }
}

class Alert {
  final DateTime at;
  final String title;
  final String body;
  final String route;
  const Alert(this.at, this.title, this.body, this.route);
}

/// Pure function (easy to test): what should fire, soonest first.
List<Alert> upcomingAlerts({
  required List<VaultRecord> records,
  required List<Note> notes,
  required DateTime now,
}) {
  final out = <Alert>[];
  for (final r in records) {
    final exp = r.expiryDate;
    if (exp == null) continue;
    final who = r.profileName == null ? '' : ' (${r.profileName})';
    for (final d in r.remindDays) {
      final day = exp.subtract(Duration(days: d));
      final at = DateTime(day.year, day.month, day.day, NotificationService.alertHour);
      if (!at.isAfter(now)) continue;
      out.add(Alert(
        at,
        '${r.title}$who expires ${d == 1 ? 'tomorrow' : 'in $d days'}',
        'Expiry date: ${exp.year}-${_2(exp.month)}-${_2(exp.day)}. Tap to open.',
        '/records/${r.id}',
      ));
    }
    // and on the day itself
    final onDay = DateTime(exp.year, exp.month, exp.day, NotificationService.alertHour);
    if (onDay.isAfter(now)) {
      out.add(Alert(onDay, '${r.title}$who expires today', 'Renew it or update the expiry date.', '/records/${r.id}'));
    }
  }
  for (final n in notes) {
    final at = n.remindAt;
    if (at == null || n.isDone || !at.isAfter(now)) continue;
    final body = n.body.trim().isEmpty ? 'Tap to open the note.' : n.body.trim().split('\n').first;
    out.add(Alert(at, n.displayTitle, body, '/notes/${n.id}'));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

String _2(int v) => v.toString().padLeft(2, '0');
