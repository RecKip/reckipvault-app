import 'dart:convert';
import 'dart:typed_data';

import '../cloud/cloud_crypto.dart';
import 'local_db.dart';

/// A backup is one JSON file: every row plus every attached file (base64).
/// Restoring merges by id, so restoring the same backup twice is harmless.
class Backup {
  static const format = 'reckip-vault-backup';
  static const lockedFormat = 'reckip-vault-backup-locked';

  /// Backups made before the app was renamed RecKip Vault still restore.
  static const _legacyFormat = 'reckip-backup';
  static const _legacyLockedFormat = 'reckip-backup-locked';
  static bool _isPlain(Object? f) => f == format || f == _legacyFormat;
  static bool _isLocked(Object? f) => f == lockedFormat || f == _legacyLockedFormat;
  static const version = 1;

  /// A backup file. With a [password] it's encrypted (Argon2id + AES-256-GCM).
  static Future<Uint8List> export({String? password}) async {
    final plain = await _export();
    if (password == null || password.isEmpty) return plain;
    final (salt, sealed) = await CloudCrypto.lock(password, plain);
    return Uint8List.fromList(utf8.encode(jsonEncode({'format': lockedFormat, 'version': version, 'salt': salt, 'data': sealed})));
  }

  /// True for a password-protected backup file.
  static bool isLocked(Uint8List bytes) {
    try {
      final d = jsonDecode(utf8.decode(bytes));
      return d is Map && _isLocked(d['format']);
    } catch (_) {
      return false;
    }
  }

  /// Reads any backup file. Throws [BackupLocked] when it needs a password
  /// and [BackupWrongPassword] when the password is wrong.
  static Future<Map<String, dynamic>> open(Uint8List bytes, {String? password}) async {
    if (!isLocked(bytes)) return read(bytes);
    if (password == null || password.isEmpty) throw const BackupLocked();
    final d = jsonDecode(utf8.decode(bytes)) as Map;
    final plain = await CloudCrypto.unlock(password, '${d['salt']}', '${d['data']}');
    if (plain == null) throw const BackupWrongPassword();
    return read(plain);
  }

  static Future<Uint8List> _export() async {
    final tables = {
      for (final e in LocalDb.tables.entries) e.key: LocalDb.rows(e.value),
    };
    final files = <String, String>{};
    for (final key in LocalDb.files.keys.cast<String>()) {
      final bytes = await LocalDb.files.get(key);
      if (bytes != null) files[key] = base64Encode(bytes);
    }
    final doc = {
      'format': format,
      'version': version,
      'exported_at': LocalDb.now(),
      'tables': tables,
      'files': files,
    };
    await LocalDb.meta.put('last_backup', LocalDb.now());
    return Uint8List.fromList(utf8.encode(jsonEncode(doc)));
  }

  static DateTime? get lastBackup {
    final s = LocalDb.meta.get('last_backup');
    return s == null ? null : DateTime.parse(s).toLocal();
  }

  static BackupSummary summarize(Map<String, dynamic> doc) {
    final t = (doc['tables'] as Map?) ?? const {};
    int n(String k) => (t[k] as List?)?.length ?? 0;
    return BackupSummary(
      people: n('profiles'),
      records: n('records'),
      notes: n('notes'),
      cards: n('cards'),
      files: ((doc['files'] as Map?) ?? const {}).length,
      exportedAt: doc['exported_at'] == null ? null : DateTime.tryParse(doc['exported_at'] as String)?.toLocal(),
    );
  }

  /// Parses and checks a backup file. Throws FormatException if it isn't one.
  static Map<String, dynamic> read(Uint8List bytes) {
    final Object? doc;
    try {
      doc = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const FormatException('That file isn\'t a RecKip Vault backup.');
    }
    if (doc is! Map || !_isPlain(doc['format'])) {
      throw const FormatException('That file isn\'t a RecKip Vault backup.');
    }
    if ((doc['version'] as num? ?? 0) > version) {
      throw const FormatException('This backup was made by a newer RecKip Vault. Update the app first.');
    }
    return Map<String, dynamic>.from(doc);
  }

  /// Restores a backup. With [replace], everything currently stored is
  /// removed first; otherwise rows with the same id are overwritten.
  static Future<void> restore(Map<String, dynamic> doc, {required bool replace}) async {
    if (replace) {
      for (final box in LocalDb.tables.values) {
        await box.clear();
      }
      await LocalDb.files.clear();
    }
    final tables = Map<String, dynamic>.from(doc['tables'] as Map);
    for (final e in LocalDb.tables.entries) {
      for (final row in (tables[e.key] as List?) ?? const []) {
        await LocalDb.put(e.value, Map<String, dynamic>.from(row as Map));
      }
    }
    final files = Map<String, dynamic>.from((doc['files'] as Map?) ?? const {});
    for (final f in files.entries) {
      await LocalDb.files.put(f.key, base64Decode(f.value as String));
    }
    // Older backups have no record types: make sure the built-in ones exist.
    await LocalDb.seedBuiltInCategories();
  }
}

class BackupLocked implements Exception {
  const BackupLocked();
  @override
  String toString() => 'This backup is protected with a password.';
}

class BackupWrongPassword implements Exception {
  const BackupWrongPassword();
  @override
  String toString() => "That password didn't open the backup.";
}

class BackupSummary {
  const BackupSummary({
    required this.people,
    required this.records,
    required this.notes,
    required this.cards,
    required this.files,
    this.exportedAt,
  });
  final int people, records, notes, cards, files;
  final DateTime? exportedAt;

  String get describe =>
      '$people ${people == 1 ? 'person' : 'people'}, $records records, $notes notes, $cards cards, $files files';
}
