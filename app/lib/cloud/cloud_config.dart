/// RecKip's own Firebase project (separate from the other apps).
/// These are public identifiers, not secrets: access is controlled by
/// Firestore rules, and everything stored is encrypted on the device first.
///
/// Fill these in from the Firebase console (see README → Firebase).
class CloudConfig {
  /// Web app config → apiKey
  static const apiKey = '';

  /// Web app config → projectId
  static const projectId = '';

  /// Authentication → Sign-in method → Google → Web client ID
  static const webClientId = '';

  /// iOS app → GoogleService-Info.plist → CLIENT_ID (Google sign-in on iPhone)
  static const iosClientId = '531210885808-93ja0qrpck0je014r6bdmndk12g53b5g.apps.googleusercontent.com';

  /// Firestore collection for each account's encrypted copy.
  static const collection = 'reckip';

  static bool get ready => apiKey.isNotEmpty && projectId.isNotEmpty;
}
