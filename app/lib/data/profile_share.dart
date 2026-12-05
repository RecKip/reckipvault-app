import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../models/models.dart';
import 'local_db.dart';

/// What the person sharing chose to include.
class ShareOptions {
  ShareOptions({
    required this.recordIds,
    this.details = true,
    this.sensitive = false,
    this.files = true,
    this.notes = false,
    this.photo = true,
    this.password,
  });

  final Set<String> recordIds;
  bool details; // date of birth, blood group, emergency contact
  bool sensitive; // numbers, passwords, PINs (secret fields) and sensitive notes
  bool files; // attached photos and documents
  bool notes; // notes about this person
  bool photo; // profile picture
  String? password; // encrypts the file when set
}

class ShareSummary {
  ShareSummary({required this.name, required this.sharedBy, required this.records, required this.files, required this.notes, this.sharedAt});
  final String name;
  final String sharedBy;
  final int records;
  final int files;
  final int notes;
  final DateTime? sharedAt;
}

class WrongPassword implements Exception {
  @override
  String toString() => 'That password doesn\'t open this file.';
}

class NeedsPassword implements Exception {}

/// Profile sharing without a server: the owner makes a share file (optionally
/// password-protected with AES-256-GCM), sends it however they like, and the
/// other person imports it as a read-only "Shared by …" profile. Importing a
/// newer file from the same person replaces the old copy.
class ProfileShare {
  static const format = 'reckip-vault-share';
  static const lockedFormat = 'reckip-vault-share-locked';

  /// Share files made before the app was renamed RecKip Vault (.reckip files) still open.
  static const _legacyFormat = 'reckip-share';
  static const _legacyLockedFormat = 'reckip-share-locked';
  static bool _isPlain(Object? f) => f == format || f == _legacyFormat;
  static bool _isLocked(Object? f) => f == lockedFormat || f == _legacyLockedFormat;
  static const _iterations = 210000;

  static Set<String> _secretKeys(String categoryId) {
    final cat = LocalDb.row(LocalDb.categories, categoryId);
    final fields = (cat?['field_schema'] as List?) ?? const [];
    return {for (final f in fields) if ((f as Map)['type'] == 'secret') f['key'] as String};
  }

  /// Builds the share file bytes.
  static Future<Uint8List> export(String profileId, ShareOptions o, {required String sharedBy}) async {
    final p = LocalDb.row(LocalDb.profiles, profileId);
    if (p == null) throw StateError('Profile not found');

    final profile = <String, dynamic>{
      'id': p['id'],
      'full_name': p['full_name'],
      'kind': p['kind'] ?? 'person',
      'group_type': p['group_type'],
      'relationship': p['relationship'],
      if (o.details) ...{
        'date_of_birth': p['date_of_birth'],
        'gender': p['gender'],
        'blood_group': p['blood_group'],
        'emergency_contact': p['emergency_contact'],
      },
    };
    final files = <String, String>{};
    if (o.photo && p['avatar_path'] != null) {
      final b = await LocalDb.files.get(p['avatar_path'] as String);
      if (b != null) {
        profile['avatar_path'] = p['avatar_path'];
        files[p['avatar_path'] as String] = base64Encode(b);
      }
    }

    final records = <Map<String, dynamic>>[];
    for (final r in LocalDb.rows(LocalDb.records).where((r) => r['profile_id'] == profileId && o.recordIds.contains(r['id']))) {
      final secret = _secretKeys(r['category_id'] as String);
      final fields = Map<String, dynamic>.from((r['fields'] as Map?) ?? const {});
      if (!o.sensitive) fields.removeWhere((k, _) => secret.contains(k));
      records.add({
        ...r,
        'fields': fields,
        'notes': (!o.sensitive && (r['is_sensitive'] == true)) ? null : r['notes'],
      });
    }

    final attachments = <Map<String, dynamic>>[];
    if (o.files) {
      for (final a in LocalDb.rows(LocalDb.attachments).where((a) => o.recordIds.contains(a['record_id']))) {
        final b = await LocalDb.files.get(a['storage_path'] as String);
        if (b == null) continue;
        attachments.add(a);
        files[a['storage_path'] as String] = base64Encode(b);
      }
    }

    final notes = o.notes ? LocalDb.rows(LocalDb.notes).where((n) => n['profile_id'] == profileId).toList() : const <Map<String, dynamic>>[];

    final usedCats = {for (final r in records) r['category_id'] as String};
    final doc = {
      'categories': [for (final id in usedCats) if (LocalDb.row(LocalDb.categories, id) != null) LocalDb.row(LocalDb.categories, id)],
      'format': format,
      'version': 1,
      'shared_by': sharedBy,
      'shared_at': LocalDb.now(),
      'includes_sensitive': o.sensitive,
      'profile': profile,
      'records': records,
      'attachments': attachments,
      'notes': notes,
      'files': files,
    };
    final clear = utf8.encode(jsonEncode(doc));
    final pw = o.password?.trim() ?? '';
    if (pw.isEmpty) return Uint8List.fromList(clear);
    return _encrypt(clear, pw);
  }

  static Future<Uint8List> _encrypt(List<int> clear, String password) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final key = await Pbkdf2.hmacSha256(iterations: _iterations, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
    final box = await AesGcm.with256bits().encrypt(clear, secretKey: key);
    return Uint8List.fromList(utf8.encode(jsonEncode({
      'format': lockedFormat,
      'version': 1,
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': _iterations,
      'salt': base64Encode(salt),
      'data': base64Encode(box.concatenation()),
    })));
  }

  /// Whether a file needs a password before it can be read.
  static bool isLocked(Uint8List bytes) {
    try {
      final doc = jsonDecode(utf8.decode(bytes));
      return doc is Map && _isLocked(doc['format']);
    } catch (_) {
      return false;
    }
  }

  /// Parses (and if needed decrypts) a share file.
  static Future<Map<String, dynamic>> read(Uint8List bytes, {String? password}) async {
    Object? doc;
    try {
      doc = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const FormatException('That file isn\'t a RecKip Vault share file.');
    }
    if (doc is Map && _isLocked(doc['format'])) {
      if (password == null || password.isEmpty) throw NeedsPassword();
      final salt = base64Decode(doc['salt'] as String);
      final key = await Pbkdf2.hmacSha256(iterations: (doc['iterations'] as num).toInt(), bits: 256)
          .deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
      final box = SecretBox.fromConcatenation(base64Decode(doc['data'] as String), nonceLength: 12, macLength: 16);
      try {
        final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
        doc = jsonDecode(utf8.decode(clear));
      } on SecretBoxAuthenticationError {
        throw WrongPassword();
      }
    }
    if (doc is! Map || !_isPlain(doc['format'])) throw const FormatException('That file isn\'t a RecKip Vault share file.');
    return Map<String, dynamic>.from(doc);
  }

  static ShareSummary summarize(Map<String, dynamic> doc) => ShareSummary(
        name: (doc['profile'] as Map)['full_name'] as String,
        sharedBy: (doc['shared_by'] as String?) ?? 'Someone',
        records: (doc['records'] as List).length,
        files: (doc['attachments'] as List).length,
        notes: (doc['notes'] as List).length,
        sharedAt: DateTime.tryParse((doc['shared_at'] as String?) ?? '')?.toLocal(),
      );

  /// Imports a share as a read-only profile and returns its id. Ids are
  /// prefixed so a newer file from the same person replaces the old copy.
  static Future<String> import(Map<String, dynamic> doc) async {
    String sid(Object? id) => 'shared-$id';
    String spath(String path) => 'shared/$path';
    final src = Map<String, dynamic>.from(doc['profile'] as Map);
    final pid = sid(src['id']);

    // Remove the previous copy of this shared profile.
    for (final r in LocalDb.rows(LocalDb.records).where((r) => r['profile_id'] == pid)) {
      for (final a in LocalDb.rows(LocalDb.attachments).where((a) => a['record_id'] == r['id'])) {
        await LocalDb.files.delete(a['storage_path'] as String);
        await LocalDb.attachments.delete(a['id']);
      }
      await LocalDb.records.delete(r['id']);
    }
    for (final n in LocalDb.rows(LocalDb.notes).where((n) => n['profile_id'] == pid)) {
      await LocalDb.notes.delete(n['id']);
    }
    final old = LocalDb.row(LocalDb.profiles, pid);
    if (old?['avatar_path'] != null) await LocalDb.files.delete(old!['avatar_path'] as String);

    final files = Map<String, dynamic>.from((doc['files'] as Map?) ?? const {});
    Future<String?> copyFile(String? path) async {
      if (path == null || files[path] == null) return null;
      final np = spath(path);
      await LocalDb.files.put(np, base64Decode(files[path] as String));
      return np;
    }

    // Types the sender made themselves: add any this device doesn't have.
    for (final c in ((doc['categories'] as List?) ?? const []).cast<Map>()) {
      if (!LocalDb.categories.containsKey(c['id'])) {
        await LocalDb.put(LocalDb.categories, {...Map<String, dynamic>.from(c), 'sort_order': 900});
      }
    }

    final now = LocalDb.now();
    await LocalDb.put(LocalDb.profiles, {
      ...src,
      'id': pid,
      'owner_id': 'shared',
      'avatar_path': await copyFile(src['avatar_path'] as String?),
      'member_ids': const <String>[],
      'shared_by': doc['shared_by'],
      'shared_at': doc['shared_at'],
      'created_at': old?['created_at'] ?? now,
      'updated_at': now,
    });
    for (final r in (doc['records'] as List).cast<Map>()) {
      await LocalDb.put(LocalDb.records, {...Map<String, dynamic>.from(r), 'id': sid(r['id']), 'profile_id': pid});
    }
    for (final a in (doc['attachments'] as List).cast<Map>()) {
      final path = await copyFile(a['storage_path'] as String?);
      if (path == null) continue;
      await LocalDb.put(LocalDb.attachments, {
        ...Map<String, dynamic>.from(a),
        'id': sid(a['id']),
        'record_id': sid(a['record_id']),
        'profile_id': pid,
        'storage_path': path,
      });
    }
    for (final n in (doc['notes'] as List).cast<Map>()) {
      await LocalDb.put(LocalDb.notes, {
        ...Map<String, dynamic>.from(n),
        'id': sid(n['id']),
        'profile_id': pid,
        'record_id': n['record_id'] == null ? null : sid(n['record_id']),
        'owner_id': 'shared',
      });
    }
    return pid;
  }
}
