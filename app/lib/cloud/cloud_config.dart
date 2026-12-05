/// RecKip Vault's own Firebase project, reckip-vault-prod, in the RecKip
/// Google Cloud org (separate from the other apps).
/// These are public identifiers, not secrets: access is controlled by
/// Firestore rules, and everything stored is encrypted on the device first.
///
/// Fill these in from the Firebase console (see README → Firebase).
class CloudConfig {
  /// Web app config → apiKey
  static const apiKey = 'AIzaSyDRfu8BNnlAIktQXNRwrJ5sDTfJrOTw1H0';

  /// Web app config → projectId
  static const projectId = 'reckip-vault-prod';

  /// Authentication → Sign-in method → Google → Web client ID
  static const webClientId = '535027220847-b36mp81fipnl7eqiron7r6evhdvl1gh8.apps.googleusercontent.com';

  /// iOS app → GoogleService-Info.plist → CLIENT_ID (Google sign-in on iPhone)
  static const iosClientId = '535027220847-3phthaanjefih6dtd42376k3usgt8t0a.apps.googleusercontent.com';

  /// Firestore collection for each account's encrypted copy.
  static const collection = 'users';

  static bool get ready => apiKey.isNotEmpty && projectId.isNotEmpty;
}
