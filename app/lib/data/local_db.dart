import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

import 'seed_categories.dart';

/// Everything RecKip Vault keeps lives on this device:
///  • Android / iOS: Hive files in the app's private support folder
///  • Web: the browser's IndexedDB for this site
/// Rows are stored as JSON strings keyed by id; attachment and logo bytes
/// live in a lazy box so they're only loaded when opened.
///
/// Encrypted at rest (AES-256, Hive's AES cipher):
///  • phones: the key lives in the Android Keystore / iOS Keychain
///  • web: the key is locked with your PIN, so the data opens only after unlock
/// Only `prefs` (PIN check, lock timer, theme) is stored unencrypted.
class LocalDb {
  LocalDb._();

  static late Box<String> prefs;
  static late Box<String> profiles;
  static late Box<String> records;
  static late Box<String> attachments;
  static late Box<String> notes;
  static late Box<String> cards;
  static late Box<String> categories;
  static late Box<String> meta;
  static late LazyBox<Uint8List> files;

  /// True once the encrypted boxes are open (on the web: after the PIN).
  static bool isOpen = false;

  /// Settings needed before unlock live in [prefs], unencrypted.
  static const prefKeys = {
    'pin_hash', 'pin_salt', 'pin_len', 'pin_fails', 'pin_wait_until', //
    'auto_lock', 'biometric', 'theme', 'local_key', 'local_key_salt',
  };

  static const _names = ['profiles', 'records', 'attachments', 'notes', 'cards', 'categories', 'meta'];
  static List<int>? _key; // web: kept in memory to lock it again when the PIN changes
  static final List<Future<void> Function()> _onOpen = [];

  /// Runs [f] once the data is open (now, if it already is).
  static Future<void> whenOpen(Future<void> Function() f) async {
    if (isOpen) return f();
    _onOpen.add(f);
  }

  static Future<void> open() async {
    if (!kIsWeb) {
      final dir = await getApplicationSupportDirectory();
      Hive.init('${dir.path}/reckip_vault');
    }
    await _openPrefs();
    if (kIsWeb) {
      // First run (no PIN yet): a new key, locked with the PIN once it's set.
      if (prefs.get('local_key') == null && prefs.get('pin_hash') == null) {
        _key = Hive.generateSecureKey();
        try {
          await _openBoxes(_key!);
        } catch (_) {
          // Data left by an earlier first run that never got a PIN: its key was never saved,
          // so nobody can read it. Clear it and start fresh instead of showing a blank page.
          await _deleteEncryptedBoxes();
          await _openBoxes(_key!);
        }
      }
      return; // otherwise opened by [unlockWithPin]
    }
    await _openBoxes(await DeviceKey.get());
  }

  /// For tests: store in [path] instead of the app folder (key from the path).
  static Future<void> openAt(String path) async {
    Hive.init(path);
    isOpen = false;
    await _openPrefs();
    await _openBoxes(sha256.convert(utf8.encode('reckip-vault-test:$path')).bytes);
  }

  /// Web: opens the data with the PIN (after the PIN was checked).
  static Future<void> unlockWithPin(String pin) async {
    if (isOpen) return;
    final salt = prefs.get('local_key_salt'), locked = prefs.get('local_key');
    List<int> key;
    if (salt != null && locked != null) {
      key = await _webKeyCrypto(pin, salt, locked, unwrap: true);
    } else {
      // Data from before encryption: make a key and lock it with the PIN.
      key = Hive.generateSecureKey();
      await _lockWebKey(key, pin);
    }
    _key = key;
    await _openBoxes(key);
  }

  /// Web: locks the in-memory key with a new PIN (called when the PIN changes).
  static Future<void> pinChanged(String pin) async {
    if (kIsWeb && _key != null) await _lockWebKey(_key!, pin);
  }

  static Future<void> _lockWebKey(List<int> key, String pin) async {
    final salt = base64Encode(List<int>.generate(16, (_) => _rnd.nextInt(256)));
    final locked = base64Encode(await _webKeyCrypto(pin, salt, base64Encode(key), unwrap: false));
    await prefs.put('local_key_salt', salt);
    await prefs.put('local_key', locked);
  }

  static final _rnd = Random.secure();

  /// PBKDF2-SHA256 (600,000 rounds, the browser's own WebCrypto) + AES-GCM.
  static Future<List<int>> _webKeyCrypto(String pin, String salt, String data, {required bool unwrap}) async {
    final k = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 600000, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: base64Decode(salt));
    final aes = AesGcm.with256bits();
    if (unwrap) {
      final box = SecretBox.fromConcatenation(base64Decode(data), nonceLength: 12, macLength: 16);
      return aes.decrypt(box, secretKey: k);
    }
    return (await aes.encrypt(base64Decode(data), secretKey: k)).concatenation();
  }

  /// Erases everything, including data that's still locked (web "Forgot PIN").
  static Future<void> wipeLocked() async {
    await _deleteEncryptedBoxes();
    for (final n in [..._names, 'files']) {
      await Hive.deleteBoxFromDisk(n);
    }
    await prefs.clear();
    _key = Hive.generateSecureKey();
    await _openBoxes(_key!);
  }

  static Future<void> _deleteEncryptedBoxes() async {
    for (final n in [..._names.map((n) => '${n}_e'), 'files_e']) {
      await Hive.deleteBoxFromDisk(n);
    }
  }

  static Future<void> _openPrefs() async {
    prefs = await Hive.openBox<String>('prefs');
    // Earlier versions kept these in the (unencrypted) meta box.
    if (prefs.isEmpty && await Hive.boxExists('meta')) {
      final old = await Hive.openBox<String>('meta');
      for (final k in prefKeys) {
        final v = old.get(k);
        if (v != null) await prefs.put(k, v);
      }
      await old.close();
    }
  }

  static Future<void> _openBoxes(List<int> key) async {
    final cipher = HiveAesCipher(key);
    final boxes = <String, Box<String>>{};
    for (final name in _names) {
      final box = await Hive.openBox<String>('${name}_e', encryptionCipher: cipher);
      // Move data from before encryption, then remove the unencrypted copy.
      if (await Hive.boxExists(name)) {
        final old = await Hive.openBox<String>(name);
        for (final k in old.keys) {
          if (name == 'meta' && prefKeys.contains(k)) continue;
          final v = old.get(k);
          if (v != null) await box.put(k, v);
        }
        await old.deleteFromDisk();
      }
      boxes[name] = box;
    }
    profiles = boxes['profiles']!;
    records = boxes['records']!;
    attachments = boxes['attachments']!;
    notes = boxes['notes']!;
    cards = boxes['cards']!;
    categories = boxes['categories']!;
    meta = boxes['meta']!;
    files = await Hive.openLazyBox<Uint8List>('files_e', encryptionCipher: cipher);
    if (await Hive.boxExists('files')) {
      final old = await Hive.openLazyBox<Uint8List>('files');
      for (final k in old.keys.toList()) {
        final v = await old.get(k);
        if (v != null) await files.put(k, v);
      }
      await old.deleteFromDisk();
    }
    await seedBuiltInCategories();
    isOpen = true;
    final pending = List.of(_onOpen);
    _onOpen.clear();
    for (final f in pending) {
      await f();
    }
  }

  /// Adds built-in categories that aren't on this device yet (first run, or
  /// new ones from an app update), skipping any the user deleted.
  static Future<void> seedBuiltInCategories() async {
    final deleted = ((jsonDecode(meta.get('deleted_categories') ?? '[]') as List)).cast<String>().toSet();
    for (final c in seedCategories) {
      final id = c['id'] as String;
      if (categories.containsKey(id) || deleted.contains(id)) continue;
      await categories.put(id, jsonEncode({...c, 'built_in': true}));
    }
    await _addNewBuiltInFields();
  }

  /// Fields added to built-in types in later versions: added once to types
  /// already on the device (after the field they follow), never re-added if
  /// the user removes them.
  static const _newFields = {
    'wifi': ['router_username'],
    'medical': ['record_date'],
  };

  static Future<void> _addNewBuiltInFields() async {
    final done = ((jsonDecode(meta.get('seed_fields_added') ?? '[]') as List)).cast<String>().toSet();
    var changed = false;
    for (final e in _newFields.entries) {
      final seed = seedCategories.where((c) => c['id'] == e.key).firstOrNull;
      final raw = categories.get(e.key);
      for (final key in e.value) {
        final tag = '${e.key}:$key';
        if (done.contains(tag)) continue;
        done.add(tag);
        changed = true;
        if (seed == null || raw == null) continue;
        final cat = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        final fields = [for (final f in (cat['field_schema'] as List? ?? const [])) Map<String, dynamic>.from(f as Map)];
        if (fields.any((f) => f['key'] == key)) continue;
        final seedFields = (seed['field_schema'] as List).cast<Map>();
        final i = seedFields.indexWhere((f) => f['key'] == key);
        final before = i > 0 ? seedFields[i - 1]['key'] : null;
        final at = fields.indexWhere((f) => f['key'] == before);
        fields.insert(i == 0 ? 0 : (at < 0 ? fields.length : at + 1), Map<String, dynamic>.from(seedFields[i]));
        await categories.put(e.key, jsonEncode({...cat, 'field_schema': fields}));
      }
    }
    if (changed) await meta.put('seed_fields_added', jsonEncode(done.toList()));
  }

  /// Boxes that hold rows (everything except file bytes and meta).
  static Map<String, Box<String>> get tables => {
        'profiles': profiles,
        'records': records,
        'attachments': attachments,
        'notes': notes,
        'cards': cards,
        'categories': categories,
      };

  static Map<String, dynamic> decode(String s) => Map<String, dynamic>.from(jsonDecode(s) as Map);
  static String encode(Map<String, dynamic> m) => jsonEncode(m);

  static List<Map<String, dynamic>> rows(Box<String> box) => box.values.map(decode).toList();

  static Map<String, dynamic>? row(Box<String> box, String id) {
    final s = box.get(id);
    return s == null ? null : decode(s);
  }

  static Future<void> put(Box<String> box, Map<String, dynamic> m) => box.put(m['id'] as String, encode(m));

  static String now() => DateTime.now().toUtc().toIso8601String();
}

/// The database key on phones, kept by the system's secure key store
/// (Android Keystore, iOS Keychain), never in the app's files.
class DeviceKey {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  static const _name = 'reckip_vault_db_key_v1';

  static Future<List<int>> get() async {
    final saved = await _storage.read(key: _name);
    if (saved != null) return base64Decode(saved);
    final key = Hive.generateSecureKey();
    await _storage.write(key: _name, value: base64Encode(key));
    return key;
  }
}
