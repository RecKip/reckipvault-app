import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';
import 'settings.dart';

/// On-device reminders (Android/iOS). Every sync cancels and re-schedules
/// the next [maxScheduled] alerts, so edits and deletes are always reflected.
/// Web has no scheduled notifications; email reminders cover it.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  static const maxScheduled = 60; // iOS allows 64 pending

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
    try {
      await _requestPermission();
    } catch (_) {
      // No notification support on this device: reminders still show in the app.
    }
  }

  Future<void> _requestPermission() async {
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
    try {
      await init();
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp ?? false) return details!.notificationResponse?.payload;
    } catch (_) {}
    return null;
  }

  /// Shows a notification now (e.g. "New sign-in on Pixel 8").
  Future<void> showNow(int id, String title, String body, {String? route}) async {
    if (!supported) return;
    try {
      await init();
      await _plugin.show(
        1000 + id % 100000,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'reckip_vault_security',
            'Sign-in alerts',
            channelDescription: 'New sign-ins to your RecKip Vault account',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: route,
      );
    } catch (_) {}
  }

  Future<void> sync({required List<VaultRecord> records, required List<Note> notes}) async {
    if (!supported) return;
    try {
      await _sync(records, notes);
    } catch (_) {}
  }

  Future<void> _sync(List<VaultRecord> records, List<Note> notes) async {
    await init();
    final alerts = upcomingAlerts(records: records, notes: notes, now: DateTime.now(), hour: Settings.instance.reminderHour)
        .take(maxScheduled)
        .toList();
    // Only the scheduled reminders (ids below maxScheduled), not security alerts.
    for (var i = 0; i < maxScheduled; i++) {
      await _plugin.cancel(i);
    }
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'reckip_vault_reminders',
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
  int hour = 9, // expiry alerts fire at this local hour
}) {
  final out = <Alert>[];
  for (final r in records) {
    final exp = r.expiryDate;
    if (exp == null || !r.remind) continue;
    final who = r.profileName == null ? '' : ' (${r.profileName})';
    for (final d in r.remindDays) {
      final day = exp.subtract(Duration(days: d));
      final at = DateTime(day.year, day.month, day.day, hour);
      if (!at.isAfter(now)) continue;
      out.add(Alert(
        at,
        '${r.title}$who expires ${d == 1 ? 'tomorrow' : 'in $d days'}',
        'Expiry date: ${exp.year}-${_2(exp.month)}-${_2(exp.day)}. Tap to open.',
        '/records/${r.id}',
      ));
    }
    // and on the day itself
    final onDay = DateTime(exp.year, exp.month, exp.day, hour);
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
