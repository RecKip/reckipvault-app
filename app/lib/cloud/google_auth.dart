import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'cloud_config.dart';
import 'firebase_rest.dart';

/// Google sign-in, used for "Continue with Google" and for Google Drive backups.
class GoogleAuth {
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
        scopes: const ['email'],
      );

  /// A Google access token, signing in if needed. [scopes] adds permissions
  /// (asked for once), e.g. Google Drive's app folder.
  static Future<String> accessToken({List<String> scopes = const []}) async {
    if (!available) throw CloudError('Google sign-in is not set up for this version of the app yet. Use email and password.');
    GoogleSignInAccount? account;
    try {
      account = _client.currentUser ?? await _client.signInSilently();
    } catch (_) {}
    try {
      account ??= await _client.signIn();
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
    if (scopes.isNotEmpty) {
      final ok = await _client.requestScopes(scopes);
      if (!ok) throw CloudError('Google Drive access was not allowed.', code: 'cancelled');
    }
    final token = (await account.authentication).accessToken;
    if (token == null) throw CloudError('Google did not return a sign-in token.');
    return token;
  }

  static Future<void> signOut() async {
    try {
      await _g?.signOut();
    } catch (_) {}
  }
}
