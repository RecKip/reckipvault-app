import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:mime/mime.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'local_db.dart';

const _uuid = Uuid();
const localOwner = 'local';

class NotFound implements Exception {
  NotFound(this.what);
  final String what;
  @override
  String toString() => '$what not found. It may have been deleted.';
}

int _byUpdatedDesc(Map<String, dynamic> a, Map<String, dynamic> b) =>
    (b['updated_at'] as String).compareTo(a['updated_at'] as String);

/// Adds the person's name to a row that has a profile_id (for lists that
/// show who a record or note belongs to).
Map<String, dynamic> _withProfileName(Map<String, dynamic> m) {
  final pid = m['profile_id'] as String?;
  if (pid == null) return m;
  final p = LocalDb.row(LocalDb.profiles, pid);
  return {...m, 'profile_name': p?['full_name']};
}

Future<void> _deleteFiles(Iterable<String> paths) async {
  for (final p in paths) {
    await LocalDb.files.delete(p);
  }
}

class ProfilesRepository {
  Future<List<Profile>> list() async {
    final rows = LocalDb.rows(LocalDb.profiles)
      ..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
    return rows.map(Profile.fromMap).toList();
  }

  Future<Profile> get(String id) async {
    final m = LocalDb.row(LocalDb.profiles, id);
    if (m == null) throw NotFound('This person');
    return Profile.fromMap(m);
  }

  /// Your own profile ("Self"). Finds it, or creates it, and remembers its id.
  static Future<String> ensureMe(String name) async {
    final saved = LocalDb.meta.get('me_profile_id');
    if (saved != null && LocalDb.profiles.containsKey(saved)) return saved;
    final self = LocalDb.rows(LocalDb.profiles).where((p) => p['relationship'] == 'Self' && p['kind'] != 'group').firstOrNull;
    String id;
    if (self != null) {
      id = self['id'] as String;
    } else {
      final now = LocalDb.now();
      id = _uuid.v4();
      await LocalDb.put(LocalDb.profiles, {
        ...Profile.editable(fullName: name.trim().isEmpty ? 'Me' : name, relationship: 'Self'),
        'id': id,
        'owner_id': localOwner,
        'created_at': now,
        'updated_at': now,
      });
    }
    await LocalDb.meta.put('me_profile_id', id);
    return id;
  }

  static String? get meId {
    final id = LocalDb.meta.get('me_profile_id');
    return id != null && LocalDb.profiles.containsKey(id) ? id : null;
  }

  Future<Profile> create(Map<String, dynamic> values) async {
    final now = LocalDb.now();
    final m = {...values, 'id': _uuid.v4(), 'owner_id': localOwner, 'created_at': now, 'updated_at': now};
    await LocalDb.put(LocalDb.profiles, m);
    return Profile.fromMap(m);
  }

  Future<void> update(String id, Map<String, dynamic> values) async {
    final m = LocalDb.row(LocalDb.profiles, id);
    if (m == null) throw NotFound('This person');
    await LocalDb.put(LocalDb.profiles, {...m, ...values, 'updated_at': LocalDb.now()});
  }

  /// Stores a profile picture and returns nothing; replaces any old one.
  Future<void> setAvatar(String id, String fileName, Uint8List bytes) async {
    final m = LocalDb.row(LocalDb.profiles, id);
    if (m == null) throw NotFound('This person');
    final old = m['avatar_path'] as String?;
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg';
    final path = '$id/avatar-${_uuid.v4()}.$ext';
    await LocalDb.files.put(path, bytes);
    await LocalDb.put(LocalDb.profiles, {...m, 'avatar_path': path, 'updated_at': LocalDb.now()});
    if (old != null) await LocalDb.files.delete(old);
  }

  Future<void> removeAvatar(String id) async {
    final m = LocalDb.row(LocalDb.profiles, id);
    if (m == null) return;
    final old = m['avatar_path'] as String?;
    await LocalDb.put(LocalDb.profiles, {...m, 'avatar_path': null, 'updated_at': LocalDb.now()});
    if (old != null) await LocalDb.files.delete(old);
  }

  Future<Uint8List?> avatar(String path) => LocalDb.files.get(path);

  /// Deletes the person and everything that belongs to them.
  Future<void> delete(String id) async {
    for (final r in LocalDb.rows(LocalDb.records).where((r) => r['profile_id'] == id)) {
      await RecordsRepository().delete(r['id'] as String);
    }
    for (final n in LocalDb.rows(LocalDb.notes).where((n) => n['profile_id'] == id)) {
      await LocalDb.notes.delete(n['id']);
    }
    for (final c in LocalDb.rows(LocalDb.cards).where((c) => c['profile_id'] == id)) {
      await CardsRepository().delete(BusinessCard.fromMap(c));
    }
    // Leave any groups this person was a member of.
    for (final g in LocalDb.rows(LocalDb.profiles)) {
      final members = ((g['member_ids'] as List?) ?? const []).cast<String>();
      if (members.contains(id)) {
        await LocalDb.put(LocalDb.profiles, {...g, 'member_ids': members.where((x) => x != id).toList()});
      }
    }
    final avatar = LocalDb.row(LocalDb.profiles, id)?['avatar_path'] as String?;
    if (avatar != null) await LocalDb.files.delete(avatar);
    await LocalDb.profiles.delete(id);
  }
}

class CategoriesRepository {
  /// The fallback type; it can be edited but not deleted.
  static const otherId = 'other';

  Future<List<Category>> list() async {
    final cats = LocalDb.rows(LocalDb.categories).map(Category.fromMap).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return cats;
  }

  Future<Category> get(String id) async {
    final m = LocalDb.row(LocalDb.categories, id);
    if (m == null) throw NotFound('This type');
    return Category.fromMap(m);
  }

  /// Number of records using a type.
  int usage(String id) => LocalDb.rows(LocalDb.records).where((r) => r['category_id'] == id).length;

  Future<Category> create(Map<String, dynamic> values) async {
    final rows = LocalDb.rows(LocalDb.categories);
    final maxOrder = rows.fold<int>(0, (m, r) => ((r['sort_order'] as num?)?.toInt() ?? 0) > m ? (r['sort_order'] as num).toInt() : m);
    final m = {
      ...values,
      'id': 'c-${_uuid.v4()}',
      'key': 'custom',
      'sort_order': maxOrder + 1,
      'built_in': false,
    };
    await LocalDb.put(LocalDb.categories, m);
    return Category.fromMap(m);
  }

  Future<void> update(String id, Map<String, dynamic> values) async {
    final m = LocalDb.row(LocalDb.categories, id);
    if (m == null) throw NotFound('This type');
    await LocalDb.put(LocalDb.categories, {...m, ...values});
  }

  /// Deletes a type. Records using it move to "Other" (nothing is lost).
  Future<int> delete(String id) async {
    if (id == otherId) throw StateError('"Other" can\'t be deleted.');
    var moved = 0;
    for (final r in LocalDb.rows(LocalDb.records).where((r) => r['category_id'] == id)) {
      await LocalDb.put(LocalDb.records, {...r, 'category_id': otherId});
      moved++;
    }
    await LocalDb.categories.delete(id);
    final deleted = ((jsonDecode(LocalDb.meta.get('deleted_categories') ?? '[]') as List)).cast<String>().toSet()..add(id);
    await LocalDb.meta.put('deleted_categories', jsonEncode(deleted.toList()));
    return moved;
  }

  /// Saves a new order (ids from top to bottom).
  Future<void> reorder(List<String> ids) async {
    for (var i = 0; i < ids.length; i++) {
      final m = LocalDb.row(LocalDb.categories, ids[i]);
      if (m != null) await LocalDb.put(LocalDb.categories, {...m, 'sort_order': i});
    }
  }

  /// Brings back built-in types that were deleted.
  Future<void> restoreBuiltIns() async {
    await LocalDb.meta.delete('deleted_categories');
    await LocalDb.seedBuiltInCategories();
  }
}

class RecordsRepository {
  List<VaultRecord> _sorted(Iterable<Map<String, dynamic>> rows) {
    final list = rows.map(_withProfileName).toList()..sort(_byUpdatedDesc);
    return list.map(VaultRecord.fromMap).toList();
  }

  /// Every record, soonest expiry first (records without expiry last).
  Future<List<VaultRecord>> all() async {
    final list = _sorted(LocalDb.rows(LocalDb.records));
    list.sort((a, b) {
      if (a.expiryDate == null && b.expiryDate == null) return 0;
      if (a.expiryDate == null) return 1;
      if (b.expiryDate == null) return -1;
      return a.expiryDate!.compareTo(b.expiryDate!);
    });
    return list;
  }

  Future<List<VaultRecord>> forProfile(String profileId) async =>
      _sorted(LocalDb.rows(LocalDb.records).where((r) => r['profile_id'] == profileId));

  Future<List<VaultRecord>> forCategory(String categoryId) async =>
      _sorted(LocalDb.rows(LocalDb.records).where((r) => r['category_id'] == categoryId));

  Future<VaultRecord> get(String id) async {
    final m = LocalDb.row(LocalDb.records, id);
    if (m == null) throw NotFound('This record');
    return VaultRecord.fromMap(_withProfileName(m));
  }

  /// Already expired, or expiring within [days].
  Future<List<VaultRecord>> expiring({int days = 60}) async {
    final until = DateFormat('yyyy-MM-dd').format(DateTime.now().add(Duration(days: days)));
    final list = _sorted(LocalDb.rows(LocalDb.records).where((r) {
      final e = r['expiry_date'] as String?;
      return e != null && e.compareTo(until) <= 0;
    }));
    list.sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
    return list;
  }

  /// Matches title, notes and any field value (e.g. a passport number).
  Future<List<VaultRecord>> search(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    bool hit(Map<String, dynamic> r) {
      final text = [
        r['title'],
        r['notes'],
        ...((r['fields'] as Map?)?.values ?? const []),
      ].whereType<Object>().join(' ').toLowerCase();
      return text.contains(q);
    }

    return _sorted(LocalDb.rows(LocalDb.records).where(hit)).take(50).toList();
  }

  Future<VaultRecord> create(Map<String, dynamic> values) async {
    final now = LocalDb.now();
    final m = {...values, 'id': _uuid.v4(), 'created_at': now, 'updated_at': now};
    await LocalDb.put(LocalDb.records, m);
    return VaultRecord.fromMap(_withProfileName(m));
  }

  /// Saves your own order (top to bottom) for a profile's records, or with
  /// [inCategory] for a record type's list.
  Future<void> setPinned(String id, bool pinned) async {
    final m = LocalDb.row(LocalDb.records, id);
    if (m != null) await LocalDb.put(LocalDb.records, {...m, 'pinned': pinned});
  }

  Future<void> reorder(List<String> ids, {bool inCategory = false}) async {
    for (var i = 0; i < ids.length; i++) {
      final m = LocalDb.row(LocalDb.records, ids[i]);
      if (m != null) await LocalDb.put(LocalDb.records, {...m, inCategory ? 'cat_sort_index' : 'sort_index': i});
    }
  }

  Future<void> update(String id, Map<String, dynamic> values) async {
    final m = LocalDb.row(LocalDb.records, id);
    if (m == null) throw NotFound('This record');
    await LocalDb.put(LocalDb.records, {...m, ...values, 'updated_at': LocalDb.now()});
  }

  Future<void> delete(String id) async {
    final atts = LocalDb.rows(LocalDb.attachments).where((a) => a['record_id'] == id).toList();
    await _deleteFiles(atts.map((a) => a['storage_path'] as String));
    for (final a in atts) {
      await LocalDb.attachments.delete(a['id']);
    }
    // Notes attached to this record become notes on the person.
    for (final n in LocalDb.rows(LocalDb.notes).where((n) => n['record_id'] == id)) {
      await LocalDb.put(LocalDb.notes, {...n, 'record_id': null});
    }
    await LocalDb.records.delete(id);
  }
}

class AttachmentsRepository {
  Future<List<Attachment>> forRecord(String recordId) async {
    final rows = LocalDb.rows(LocalDb.attachments).where((a) => a['record_id'] == recordId).toList()
      ..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
    return rows.map(Attachment.fromMap).toList();
  }

  Future<Attachment> upload({
    required VaultRecord record,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = '${record.profileId}/${record.id}/${_uuid.v4()}-$safeName';
    final header = bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
    final mime = lookupMimeType(fileName, headerBytes: header) ?? 'application/octet-stream';
    await LocalDb.files.put(path, bytes);
    final m = {
      'id': _uuid.v4(),
      'record_id': record.id,
      'profile_id': record.profileId,
      'storage_path': path,
      'file_name': fileName,
      'mime_type': mime,
      'size_bytes': bytes.length,
      'created_at': LocalDb.now(),
    };
    await LocalDb.put(LocalDb.attachments, m);
    return Attachment.fromMap(m);
  }

  Future<Uint8List> bytes(String path) async {
    final b = await LocalDb.files.get(path);
    if (b == null) throw NotFound('This file');
    return b;
  }

  Future<void> delete(Attachment a) async {
    await LocalDb.files.delete(a.storagePath);
    await LocalDb.attachments.delete(a.id);
  }
}

class NotesRepository {
  Future<List<Note>> all() async {
    final rows = LocalDb.rows(LocalDb.notes).map(_withProfileName).toList()
      ..sort((a, b) {
        final pin = ((b['is_pinned'] as bool? ?? false) ? 1 : 0) - ((a['is_pinned'] as bool? ?? false) ? 1 : 0);
        return pin != 0 ? pin : _byUpdatedDesc(a, b);
      });
    return rows.map(Note.fromMap).toList();
  }

  Future<Note> get(String id) async {
    final m = LocalDb.row(LocalDb.notes, id);
    if (m == null) throw NotFound('This note');
    return Note.fromMap(_withProfileName(m));
  }

  Map<String, dynamic> _syncProfile(Map<String, dynamic> m) {
    final rid = m['record_id'] as String?;
    if (rid == null) return m;
    final r = LocalDb.row(LocalDb.records, rid);
    return {...m, 'profile_id': r?['profile_id'] ?? m['profile_id']};
  }

  Future<Note> create(Map<String, dynamic> values) async {
    final now = LocalDb.now();
    final m = _syncProfile({...values, 'id': _uuid.v4(), 'owner_id': localOwner, 'created_at': now, 'updated_at': now});
    await LocalDb.put(LocalDb.notes, m);
    return Note.fromMap(_withProfileName(m));
  }

  Future<void> update(String id, Map<String, dynamic> values) async {
    final m = LocalDb.row(LocalDb.notes, id);
    if (m == null) throw NotFound('This note');
    await LocalDb.put(LocalDb.notes, _syncProfile({...m, ...values, 'updated_at': LocalDb.now()}));
  }

  Future<void> setDone(String id, bool done) => update(id, {'is_done': done});

  Future<void> delete(String id) => LocalDb.notes.delete(id);
}

class CardsRepository {
  Future<List<BusinessCard>> all() async {
    final rows = LocalDb.rows(LocalDb.cards)
      ..sort((a, b) => (a['created_at'] as String).compareTo(b['created_at'] as String));
    return rows.map(BusinessCard.fromMap).toList();
  }

  Future<BusinessCard> get(String id) async {
    final m = LocalDb.row(LocalDb.cards, id);
    if (m == null) throw NotFound('This card');
    return BusinessCard.fromMap(m);
  }

  Future<BusinessCard> create(BusinessCard draft) async {
    final now = LocalDb.now();
    final m = {...draft.toEditable(), 'id': _uuid.v4(), 'created_at': now, 'updated_at': now};
    await LocalDb.put(LocalDb.cards, m);
    return BusinessCard.fromMap(m);
  }

  Future<void> update(String id, BusinessCard draft) async {
    final m = LocalDb.row(LocalDb.cards, id);
    if (m == null) throw NotFound('This card');
    final old = m['logo_path'] as String?;
    final next = draft.toEditable();
    if (old != null && old != next['logo_path']) await LocalDb.files.delete(old);
    await LocalDb.put(LocalDb.cards, {...m, ...next, 'updated_at': LocalDb.now()});
  }

  Future<void> delete(BusinessCard c) async {
    if (c.logoPath != null) await LocalDb.files.delete(c.logoPath!);
    await LocalDb.cards.delete(c.id);
  }

  /// Stores a logo image and returns its key.
  Future<String> uploadLogo(String profileId, String fileName, Uint8List bytes) async {
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'png';
    final path = '$profileId/cards/logo-${_uuid.v4()}.$ext';
    await LocalDb.files.put(path, bytes);
    return path;
  }

  Future<Uint8List> downloadLogo(String path) async {
    final b = await LocalDb.files.get(path);
    if (b == null) throw NotFound('This logo');
    return b;
  }
}
