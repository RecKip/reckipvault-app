import 'dart:convert';
import 'dart:typed_data';

import 'local_db.dart';

/// A backup is one JSON file: every row plus every attached file (base64).
/// Restoring merges by id, so restoring the same backup twice is harmless.
class Backup {
  static const format = 'reckip-backup';
  static const version = 1;

  static Future<Uint8List> export() async {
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
      throw const FormatException('That file isn\'t a RecKip backup.');
    }
    if (doc is! Map || doc['format'] != format) {
      throw const FormatException('That file isn\'t a RecKip backup.');
    }
    if ((doc['version'] as num? ?? 0) > version) {
      throw const FormatException('This backup was made by a newer RecKip. Update the app first.');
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
