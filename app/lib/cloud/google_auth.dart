import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../data/local_db.dart';

import 'cloud_config.dart';
import 'firebase_rest.dart';

/// Google sign-in, used for "Continue with Google" and for Google Drive backups.
class GoogleAuth {
  static const driveScope = 'https://www.googleapis.com/auth/drive.appdata';

  static GoogleSignIn? _g;

  static bool get _ios => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// False where this build has no Google client set up (e.g. iPhone before
  /// the iOS app is added in Firebase).
  static bool get available {
    if (!CloudConfig.ready) return false;
    if (kIsWeb) return CloudConfig.webClientId.isNotEmpty;
    if (_ios) return CloudConfig.iosClientId.isNotEmpty;
    return _android;
  }

  static GoogleSignIn get _client => _g ??= GoogleSignIn(
        clientId: kIsWeb ? CloudConfig.webClientId : (_ios ? CloudConfig.iosClientId : null),
        // RecKip Vault keeps synced data in the user's Drive app folder, so ask for it
        // up front: every token then carries the Drive permission.
        scopes: const ['email', driveScope],
      );

  /// A Google access token, signing in if needed. [scopes] adds permissions
  /// (asked for once), e.g. Google Drive's app folder. With [interactive]
  /// false nothing is shown: it throws `drive-reconnect` instead, so
  /// background sync never pops up a window.
  static Future<String> accessToken({List<String> scopes = const [], bool interactive = true}) async {
    if (!available) throw CloudError('Google sign-in is not set up for this version of the app yet.');
    // On the web Google can't hand out a new token silently, so the last one is
    // kept (encrypted with your data) for the hour it's valid, across reloads.
    final cached = _webCached();
    if (cached != null) return cached;
    GoogleSignInAccount? account;
    try {
      // On the web this can hang (e.g. third-party sign-in blocked), so don't wait long.
      account = _client.currentUser ??
          await _client.signInSilently(suppressErrors: true).timeout(const Duration(seconds: 10), onTimeout: () => null);
    } catch (_) {}
    if (account == null) {
      if (!interactive) throw CloudError('Reconnect Google Drive to keep syncing.', code: 'drive-reconnect');
      try {
        account = await _client.signIn();
      } catch (e) {
        final s = '$e';
        if (s.contains('10:') || s.contains('DEVELOPER_ERROR') || s.contains('ApiException: 10')) {
          throw CloudError("Google sign-in is not set up for this app yet (add the app's SHA-1 in Firebase → Project settings → Android app).");
        }
        if (s.contains('popup_closed') || s.contains('canceled') || s.contains('cancelled')) {
          throw CloudError('Google sign-in was closed before finishing.', code: 'cancelled');
        }
        throw CloudError('Google sign-in failed: $s');
      }
      if (account == null) throw CloudError('Google sign-in was closed before finishing.', code: 'cancelled');
    }
    if (scopes.isNotEmpty) {
      if (interactive) {
        final ok = await _client.requestScopes(scopes);
        if (!ok) throw CloudError('Google Drive access was not allowed.', code: 'cancelled');
      } else if (kIsWeb && !await _client.canAccessScopes(scopes).timeout(const Duration(seconds: 10), onTimeout: () => false)) {
        throw CloudError('Reconnect Google Drive to keep syncing.', code: 'drive-reconnect');
      }
    }
    final token = (await account.authentication.timeout(const Duration(seconds: 20), onTimeout: () => throw CloudError('Google did not answer. Try again.', code: interactive ? 'offline' : 'drive-reconnect'))).accessToken;
    if (token == null) {
      if (!interactive) throw CloudError('Reconnect Google Drive to keep syncing.', code: 'drive-reconnect');
      throw CloudError('Google did not return a sign-in token.');
    }
    if (kIsWeb) await _webSave(token);
    return token;
  }

  static const _webKey = 'web_google_token';

  static String? _webCached() {
    if (!kIsWeb || !LocalDb.isOpen) return null;
    final raw = LocalDb.meta.get(_webKey);
    if (raw == null) return null;
    final i = raw.indexOf('|');
    final until = DateTime.fromMillisecondsSinceEpoch(int.tryParse(raw.substring(0, i < 0 ? 0 : i)) ?? 0);
    return i > 0 && DateTime.now().isBefore(until) ? raw.substring(i + 1) : null;
  }

  static Future<void> _webSave(String token) async {
    if (!LocalDb.isOpen) return;
    final until = DateTime.now().add(const Duration(minutes: 55)).millisecondsSinceEpoch;
    await LocalDb.meta.put(_webKey, '$until|$token');
  }

  /// Forgets cached tokens (e.g. one issued before Drive was allowed).
  static Future<void> clearCache() async {
    if (LocalDb.isOpen) await LocalDb.meta.delete(_webKey);
    try {
      await _g?.currentUser?.clearAuthCache();
    } catch (_) {}
  }

  static Future<void> signOut() async {
    if (LocalDb.isOpen) await LocalDb.meta.delete(_webKey);
    try {
      await _g?.signOut();
    } catch (_) {}
  }
}
