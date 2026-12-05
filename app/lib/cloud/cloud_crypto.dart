import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encryption for the cloud copy and Google Drive backups.
///
/// A random 256-bit data key encrypts everything (AES-256-GCM). The data key
/// itself is stored in the cloud only "wrapped" (encrypted) with a key derived
/// from your PIN (PBKDF2-HMAC-SHA256), so neither Firebase nor Google can read
/// your records, and changing the PIN only re-wraps the key.
class CloudCrypto {
  static final _aes = AesGcm.with256bits();
  static const iterations = 210000;

  static List<int> randomBytes(int n) {
    final r = Random.secure();
    return List<int>.generate(n, (_) => r.nextInt(256));
  }

  static Future<SecretKey> pinKey(String pin, List<int> salt) => Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);

  static SecretKey newDataKey() => SecretKey(randomBytes(32));

  static Future<String> seal(SecretKey key, List<int> data) async {
    final box = await _aes.encrypt(data, secretKey: key);
    return base64Encode(box.concatenation());
  }

  /// Throws [SecretBoxAuthenticationError] when the key is wrong.
  static Future<Uint8List> open(SecretKey key, String sealed) async {
    final box = SecretBox.fromConcatenation(base64Decode(sealed), nonceLength: 12, macLength: 16, copy: false);
    return Uint8List.fromList(await _aes.decrypt(box, secretKey: key));
  }

  /// Raw form for files in Google Drive: nonce | ciphertext | tag.
  static Future<Uint8List> sealBytes(SecretKey key, List<int> data) async {
    final box = await _aes.encrypt(data, secretKey: key);
    return Uint8List.fromList(box.concatenation());
  }

  static Future<Uint8List> openBytes(SecretKey key, List<int> sealed) async {
    final box = SecretBox.fromConcatenation(sealed, nonceLength: 12, macLength: 16, copy: false);
    return Uint8List.fromList(await _aes.decrypt(box, secretKey: key));
  }

  // ---------------------------------------------------------------- sharing
  static final _x25519 = X25519();

  /// A new key pair for receiving shares: (public, private) raw bytes.
  static Future<(List<int>, List<int>)> newShareKeys() async {
    final kp = await _x25519.newKeyPair();
    return ((await kp.extractPublicKey()).bytes, await kp.extractPrivateKeyBytes());
  }

  /// The key two people derive for one share: X25519 between my private key
  /// and their public key, then HKDF-SHA256 bound to the share id.
  static Future<SecretKey> shareWrapKey(List<int> myPrivate, List<int> theirPublic, String shareId) async {
    final kp = await _x25519.newKeyPairFromSeed(myPrivate);
    final shared = await _x25519.sharedSecretKey(
      keyPair: kp,
      remotePublicKey: SimplePublicKey(theirPublic, type: KeyPairType.x25519),
    );
    return Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(secretKey: shared, nonce: utf8.encode(shareId), info: utf8.encode('reckip-vault-share-v1'));
  }

  // ---------------------------------------------------------------- PIN / password keys
  /// Salts of keys made with Argon2id start with this; older ones (PBKDF2) don't.
  static const _argon = 'a2:';

  /// Argon2id (OWASP settings: 19 MiB memory, 2 passes): every guess costs
  /// memory and time, so trying all PINs or passwords is slow and expensive.
  static final _argon2id = Argon2id(parallelism: 1, memory: 19456, iterations: 2, hashLength: 32);

  static bool isLegacy(String salt) => !salt.startsWith(_argon);

  /// The key for a PIN or password, made the way [salt] says (Argon2id, or
  /// PBKDF2 for keys made by earlier versions).
  static Future<SecretKey> secretKeyFor(String secret, String salt) {
    if (salt.startsWith(_argon)) {
      return _argon2id.deriveKey(secretKey: SecretKey(utf8.encode(secret)), nonce: base64Decode(salt.substring(_argon.length)));
    }
    return pinKey(secret, base64Decode(salt));
  }

  static String newSalt() => '$_argon${base64Encode(randomBytes(16))}';

  /// Encrypts [dataKey] with the PIN. Returns (salt, wrapped).
  static Future<(String, String)> wrap(SecretKey dataKey, String pin) async {
    final salt = newSalt();
    final k = await secretKeyFor(pin, salt);
    return (salt, await seal(k, await dataKey.extractBytes()));
  }

  /// Null when the PIN is wrong.
  static Future<SecretKey?> unwrap(String salt, String wrapped, String pin) async {
    try {
      final k = await secretKeyFor(pin, salt);
      return SecretKey(await open(k, wrapped));
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  /// Encrypts [data] with a password. Returns (salt, sealed).
  static Future<(String, String)> lock(String password, List<int> data) async {
    final salt = newSalt();
    return (salt, await seal(await secretKeyFor(password, salt), data));
  }

  /// Null when the password is wrong.
  static Future<Uint8List?> unlock(String password, String salt, String sealed) async {
    try {
      return await open(await secretKeyFor(password, salt), sealed);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }
}
