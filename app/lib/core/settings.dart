import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_db.dart';

/// App settings and the PIN, kept in the local `meta` box.
/// The PIN itself is never stored: only a salted, stretched SHA-256 hash.
class Settings extends ChangeNotifier {
  Settings._();
  static final instance = Settings._();

  // Lock settings live in the small unencrypted `prefs` box (needed before
  // unlock); everything else in the encrypted `meta` box.
  static bool _isPref(String k) => LocalDb.prefKeys.contains(k);

  String _get(String k, [String d = '']) {
    if (_isPref(k)) return LocalDb.prefs.get(k) ?? d;
    return LocalDb.isOpen ? (LocalDb.meta.get(k) ?? d) : d;
  }

  Future<void> _put(String k, String v) => _isPref(k) ? LocalDb.prefs.put(k, v) : LocalDb.meta.put(k, v);
  Future<void> _del(String k) => _isPref(k) ? LocalDb.prefs.delete(k) : LocalDb.meta.delete(k);

  Future<void> _set(String k, String v) async {
    await _put(k, v);
    notifyListeners();
  }

  // ---------------------------------------------------------------- profile
  String get userName => _get('user_name');
  String get userEmail => _get('user_email');
  String get userPhone => _get('user_phone');
  Future<void> setUser({required String name, String email = '', String phone = ''}) async {
    await LocalDb.meta.put('user_name', name.trim());
    await LocalDb.meta.put('user_email', email.trim());
    await LocalDb.meta.put('user_phone', phone.trim());
    notifyListeners();
  }

  /// Storage key of your profile picture in the files box, if any.
  String get userAvatar => _get('user_avatar');

  Future<void> setUserAvatar(String fileName, List<int>? bytes) async {
    final old = userAvatar;
    if (bytes == null) {
      await LocalDb.meta.delete('user_avatar');
    } else {
      final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg';
      final key = 'me/avatar-${DateTime.now().microsecondsSinceEpoch}.$ext';
      await LocalDb.files.put(key, Uint8List.fromList(bytes));
      await LocalDb.meta.put('user_avatar', key);
    }
    if (old.isNotEmpty) await LocalDb.files.delete(old);
    notifyListeners();
  }

  String get initials {
    final parts = userName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  // ---------------------------------------------------------------- appearance
  ThemeMode get themeMode => switch (_get('theme', 'system')) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
  Future<void> setThemeMode(ThemeMode m) => _set('theme', m.name);

  // ---------------------------------------------------------------- reminders
  /// Hour of day (0–23) when expiry reminders fire.
  int get reminderHour => int.tryParse(_get('reminder_hour', '9')) ?? 9;
  Future<void> setReminderHour(int h) => _set('reminder_hour', '$h');

  // ---------------------------------------------------------------- security
  bool get hasPin => _get('pin_hash').isNotEmpty;
  int get pinLength => int.tryParse(_get('pin_len', '4')) ?? 4;

  /// Seconds in the background before the app locks again (0 = immediately).
  int get autoLockSeconds => int.tryParse(_get('auto_lock', '60')) ?? 60;
  Future<void> setAutoLockSeconds(int s) => _set('auto_lock', '$s');

  bool get biometricEnabled => _get('biometric') == '1';
  Future<void> setBiometric(bool on) => _set('biometric', on ? '1' : '0');

  static String _hash(String pin, String salt) {
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var i = 0; i < 20000; i++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64Encode(bytes);
  }

  Future<void> setPin(String pin) async {
    final rnd = Random.secure();
    final salt = base64Encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
    await _put('pin_salt', salt);
    await _put('pin_hash', _hash(pin, salt));
    await _put('pin_len', '${pin.length}');
    await _put('pin_fails', '0');
    await _del('pin_wait_until');
    await LocalDb.pinChanged(pin); // web: lock the data key with the new PIN
    notifyListeners();
  }

  bool checkPin(String pin) => hasPin && _hash(pin, _get('pin_salt')) == _get('pin_hash');

  int get failedAttempts => int.tryParse(_get('pin_fails', '0')) ?? 0;

  /// After 5 wrong tries, each further try waits longer (30s, 60s, 2m… up to 15m).
  DateTime? get waitUntil {
    final s = _get('pin_wait_until');
    return s.isEmpty ? null : DateTime.tryParse(s);
  }

  Future<void> noteFailed() async {
    final n = failedAttempts + 1;
    await _put('pin_fails', '$n');
    if (n >= 5) {
      final secs = min(30 * pow(2, n - 5).toInt(), 900);
      await _put('pin_wait_until', DateTime.now().add(Duration(seconds: secs)).toIso8601String());
    }
    notifyListeners();
  }

  Future<void> noteSuccess() async {
    await _put('pin_fails', '0');
    await _del('pin_wait_until');
  }

  /// True while the first-run steps (account, PIN, Drive) are on screen, so
  /// setting the PIN partway through doesn't jump into the app.
  bool onboarding = false;

  void finishOnboarding() {
    onboarding = false;
    notifyListeners();
  }

  /// Tells screens that settings changed (e.g. after a sync).
  void reload() => notifyListeners();

  /// Wipes every record, file, note, card and setting on this device.
  Future<void> eraseEverything() async {
    if (!LocalDb.isOpen) {
      await LocalDb.wipeLocked();
      notifyListeners();
      return;
    }
    for (final box in LocalDb.tables.values) {
      await box.clear();
    }
    await LocalDb.files.clear();
    await LocalDb.meta.clear();
    await LocalDb.prefs.clear();
    await LocalDb.seedBuiltInCategories();
    notifyListeners();
  }
}

/// Rebuilds watchers when settings change. Settings is an app-wide singleton,
/// so the provider listens to it instead of owning (and disposing) it.
final settingsProvider = Provider<Settings>((ref) {
  final s = Settings.instance;
  void changed() => ref.notifyListeners();
  s.addListener(changed);
  ref.onDispose(() => s.removeListener(changed));
  return s;
});
