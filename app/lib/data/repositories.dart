import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:mime/mime.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';

const vaultBucket = 'vault';

class ProfilesRepository {
  ProfilesRepository(this._db);
  final SupabaseClient _db;

  Future<List<Profile>> list() async {
    final rows = await _db.from('profiles').select().order('created_at', ascending: true);
    return rows.map(Profile.fromMap).toList();
  }

  Future<Profile> get(String id) async =>
      Profile.fromMap(await _db.from('profiles').select().eq('id', id).single());

  Future<Profile> create(Map<String, dynamic> values) async =>
      Profile.fromMap(await _db.from('profiles').insert(values).select().single());

  Future<void> update(String id, Map<String, dynamic> values) async {
    await _db.from('profiles').update(values).eq('id', id);
  }

  Future<void> delete(String id) async {
    // Remove stored files first; DB rows cascade.
    final files = await _db.from('attachments').select('storage_path').eq('profile_id', id);
    final paths = files.map((f) => f['storage_path'] as String).toList();
    if (paths.isNotEmpty) await _db.storage.from(vaultBucket).remove(paths);
    await _db.from('profiles').delete().eq('id', id);
  }

  Future<List<ProfileShare>> shares(String profileId) async {
    final rows = await _db.rpc('profile_share_list', params: {'p_profile_id': profileId}) as List;
    return rows.map((r) => ProfileShare.fromMap(Map<String, dynamic>.from(r as Map))).toList();
  }

  Future<void> share(String profileId, String email, String role) async {
    await _db.rpc('share_profile',
        params: {'p_profile_id': profileId, 'p_email': email.trim(), 'p_role': role});
  }

  Future<void> unshare(String profileId, String userId) async {
    await _db.from('profile_shares').delete().eq('profile_id', profileId).eq('user_id', userId);
  }
}

class CategoriesRepository {
  CategoriesRepository(this._db);
  final SupabaseClient _db;

  Future<List<Category>> list() async {
    final rows = await _db.from('categories').select().order('sort_order', ascending: true);
    return rows.map(Category.fromMap).toList();
  }
}

class RecordsRepository {
  RecordsRepository(this._db);
  final SupabaseClient _db;

  static const _withProfile = '*, profiles(full_name)';

  /// Every record you can see (family-sized data, so one query is fine).
  Future<List<VaultRecord>> all() async {
    final rows = await _db.from('records').select(_withProfile).order('expiry_date', ascending: true);
    return rows.map(VaultRecord.fromMap).toList();
  }

  Future<List<VaultRecord>> forProfile(String profileId) async {
    final rows = await _db
        .from('records')
        .select(_withProfile)
        .eq('profile_id', profileId)
        .order('updated_at', ascending: false);
    return rows.map(VaultRecord.fromMap).toList();
  }

  Future<List<VaultRecord>> forCategory(String categoryId) async {
    final rows = await _db
        .from('records')
        .select(_withProfile)
        .eq('category_id', categoryId)
        .order('updated_at', ascending: false);
    return rows.map(VaultRecord.fromMap).toList();
  }

  Future<VaultRecord> get(String id) async =>
      VaultRecord.fromMap(await _db.from('records').select(_withProfile).eq('id', id).single());

  /// Already expired, or expiring within [days].
  Future<List<VaultRecord>> expiring({int days = 60}) async {
    final until = DateFormat('yyyy-MM-dd').format(DateTime.now().add(Duration(days: days)));
    final rows = await _db
        .from('expiring_records')
        .select()
        .lte('expiry_date', until)
        .order('expiry_date', ascending: true);
    return rows.map(VaultRecord.fromMap).toList();
  }

  Future<List<VaultRecord>> search(String query) async {
    final q = query.trim().replaceAll(RegExp(r'[,%()]'), ' ');
    if (q.isEmpty) return [];
    final rows = await _db
        .from('records')
        .select(_withProfile)
        .or('title.ilike.%$q%,notes.ilike.%$q%')
        .order('updated_at', ascending: false)
        .limit(50);
    return rows.map(VaultRecord.fromMap).toList();
  }

  Future<VaultRecord> create(Map<String, dynamic> values) async =>
      VaultRecord.fromMap(await _db.from('records').insert(values).select(_withProfile).single());

  Future<void> update(String id, Map<String, dynamic> values) async {
    await _db.from('records').update(values).eq('id', id);
  }

  Future<void> delete(String id) async {
    final files = await _db.from('attachments').select('storage_path').eq('record_id', id);
    final paths = files.map((f) => f['storage_path'] as String).toList();
    if (paths.isNotEmpty) await _db.storage.from(vaultBucket).remove(paths);
    await _db.from('records').delete().eq('id', id);
  }
}

class AttachmentsRepository {
  AttachmentsRepository(this._db);
  final SupabaseClient _db;
  static const _uuid = Uuid();

  Future<List<Attachment>> forRecord(String recordId) async {
    final rows = await _db.from('attachments').select().eq('record_id', recordId).order('created_at', ascending: true);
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

    await _db.storage.from(vaultBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: false),
        );
    try {
      final row = await _db
          .from('attachments')
          .insert({
            'record_id': record.id,
            'profile_id': record.profileId,
            'storage_path': path,
            'file_name': fileName,
            'mime_type': mime,
            'size_bytes': bytes.length,
          })
          .select()
          .single();
      return Attachment.fromMap(row);
    } catch (_) {
      await _db.storage.from(vaultBucket).remove([path]); // don't leave orphans
      rethrow;
    }
  }

  /// Short-lived link for viewing/downloading a private file.
  Future<String> signedUrl(String path, {int seconds = 120}) =>
      _db.storage.from(vaultBucket).createSignedUrl(path, seconds);

  Future<Uint8List> download(String path) => _db.storage.from(vaultBucket).download(path);

  Future<void> delete(Attachment a) async {
    await _db.storage.from(vaultBucket).remove([a.storagePath]);
    await _db.from('attachments').delete().eq('id', a.id);
  }
}

class NotesRepository {
  NotesRepository(this._db);
  final SupabaseClient _db;

  static const _withProfile = '*, profiles(full_name)';

  Future<List<Note>> all() async {
    final rows = await _db
        .from('notes')
        .select(_withProfile)
        .order('is_pinned', ascending: false)
        .order('updated_at', ascending: false);
    return rows.map(Note.fromMap).toList();
  }

  Future<Note> get(String id) async =>
      Note.fromMap(await _db.from('notes').select(_withProfile).eq('id', id).single());

  Future<Note> create(Map<String, dynamic> values) async =>
      Note.fromMap(await _db.from('notes').insert(values).select(_withProfile).single());

  Future<void> update(String id, Map<String, dynamic> values) async {
    await _db.from('notes').update(values).eq('id', id);
  }

  Future<void> setDone(String id, bool done) => update(id, {'is_done': done});

  Future<void> delete(String id) async {
    await _db.from('notes').delete().eq('id', id);
  }
}

class CardsRepository {
  CardsRepository(this._db);
  final SupabaseClient _db;
  static const _uuid = Uuid();

  Future<List<BusinessCard>> all() async {
    final rows = await _db.from('business_cards').select().order('created_at', ascending: true);
    return rows.map(BusinessCard.fromMap).toList();
  }

  Future<BusinessCard> get(String id) async =>
      BusinessCard.fromMap(await _db.from('business_cards').select().eq('id', id).single());

  Future<BusinessCard> create(BusinessCard draft) async => BusinessCard.fromMap(
      await _db.from('business_cards').insert(draft.toEditable()).select().single());

  Future<void> update(String id, BusinessCard draft) async {
    await _db.from('business_cards').update(draft.toEditable()).eq('id', id);
  }

  Future<void> delete(BusinessCard c) async {
    final paths = [
      if (c.logoPath != null) c.logoPath!,
      '${c.profileId}/cards/${c.id}.pkpass',
    ];
    await _db.storage.from(vaultBucket).remove(paths);
    await _db.from('business_cards').delete().eq('id', c.id);
  }

  /// Uploads a logo image and returns its storage path.
  Future<String> uploadLogo(String profileId, String fileName, Uint8List bytes) async {
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'png';
    final path = '$profileId/cards/logo-${_uuid.v4()}.$ext';
    await _db.storage.from(vaultBucket).uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: lookupMimeType(fileName) ?? 'image/png'),
        );
    return path;
  }

  Future<Uint8List> downloadLogo(String path) => _db.storage.from(vaultBucket).download(path);

  /// Asks the server for an "add to wallet" link. platform: 'apple' | 'google'.
  Future<String> walletUrl(String cardId, String platform) async {
    final FunctionResponse res;
    try {
      res = await _db.functions.invoke('wallet-pass', body: {'cardId': cardId, 'platform': platform});
    } on FunctionException catch (e) {
      final d = e.details;
      throw Exception(d is Map && d['error'] != null ? d['error'] : 'Wallet service error (${e.status})');
    }
    final data = res.data;
    if (data is Map && data['url'] is String) return data['url'] as String;
    throw Exception(data is Map && data['error'] != null ? data['error'] : 'Could not create the wallet pass');
  }
}
