import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';

import '../data/local_db.dart';
import 'cloud_crypto.dart';
import 'firebase_rest.dart';
import 'merge.dart';

/// One live share of a profile between its owner and one other RecKip Vault user.
class ShareInfo {
  ShareInfo(this.id, this.doc, {required this.myUid, this.title});
  final String id;
  final Map<String, dynamic> doc;
  final String myUid;

  /// The profile's name (decrypted), once known.
  String? title;

  bool get mine => doc['owner'] == myUid;
  String get profileId => '${doc['profileId']}';
  String get ownerName => '${doc['ownerName'] ?? ''}';
  String get recipientName => '${doc['recipientName'] ?? ''}';

  /// The other person in this share.
  String get otherName => mine ? recipientName : ownerName;
  bool get canEdit => doc['role'] == 'edit';
  String get role => canEdit ? 'edit' : 'view';
  bool get hideSensitive => doc['hideSensitive'] == true;

  /// The owner made this profile for the other person, who can claim it as theirs.
  bool get claimable => canEdit && doc['claimable'] == true;
  bool get claimed => doc['claimedAt'] != null;
  DateTime? get updatedAt =>
      doc['updatedAt'] is int ? DateTime.fromMillisecondsSinceEpoch(doc['updatedAt'] as int) : null;
}

/// Live profile sharing, end-to-end encrypted.
///
/// Firestore `shares/{id}` (one per profile and person):
///   owner, ownerName, ownerPub, recipient, recipientName, recipientPub,
///   readers [owner, recipient], editors [recipient] or [], role, hideSensitive,
///   profileId, title (encrypted name), key (share key, wrapped for the pair),
///   gen, chunks, updatedAt, device
///   shares/{id}/chunks/{gen}-{n}  encrypted snapshot of the profile
///   shares/{id}/files/{fid}-{n}   encrypted files up to [maxFileBytes]
///
/// The share key is wrapped with a key both people can derive (X25519 of the
/// owner's and the recipient's key pairs), so the server can't read anything.
class ShareSync {
  ShareSync({required this.api, required this.uid, required this.privateKey, required this.publicKey, required this.username, required this.onApplied});

  final CloudApi api;
  final String uid;
  final List<int> privateKey;
  final List<int> publicKey;
  final String? username;
  final void Function() onApplied;

  static const maxFileBytes = 10 * 1024 * 1024;
  static const _chunk = 700000;
  static final Map<String, SecretKey> _keys = {};

  /// Profiles shared *with* this device's user: profile id → {id, owner, role}.
  static Map<String, Map<String, dynamic>> get sharedIn =>
      {for (final e in (jsonDecode(LocalDb.meta.get('shares_in') ?? '{}') as Map).entries) e.key as String: Map<String, dynamic>.from(e.value as Map)};

  static Future<void> _saveSharedIn(Map<String, Map<String, dynamic>> m) => LocalDb.meta.put('shares_in', jsonEncode(m));

  /// 'view', 'edit', or null when the profile isn't shared with you.
  static String? roleFor(String profileId) => sharedIn[profileId]?['role'] as String?;
  static bool isViewOnly(String profileId) => roleFor(profileId) == 'view';
  static String? sharedBy(String profileId) => sharedIn[profileId]?['owner'] as String?;

  /// Shared with you as your own profile, not claimed yet / already claimed.
  static bool canClaim(String profileId) => sharedIn[profileId]?['claimable'] == true && !isClaimed(profileId);
  static bool isClaimed(String profileId) => sharedIn[profileId]?['claimed'] == true;

  /// Share ids you claimed (synced to your other devices).
  static Set<String> get claimedIds => ((jsonDecode(LocalDb.meta.get('shares_claimed') ?? '[]') as List)).cast<String>().toSet();

  static Set<String> get _hidden => ((jsonDecode(LocalDb.meta.get('shares_hidden') ?? '[]') as List)).cast<String>().toSet();

  // ------------------------------------------------------------ what's in a profile
  static Set<String> _recordIds(String pid) =>
      {for (final r in LocalDb.rows(LocalDb.records)) if (r['profile_id'] == pid) r['id'] as String};

  /// Rows and files that belong to [pid] (used for sharing, and to keep
  /// profiles shared with you out of your own Drive sync).
  static ({Map<String, Map<String, Map<String, dynamic>>> tables, Set<String> files}) rowsOf(String pid) {
    final recs = _recordIds(pid);
    Map<String, Map<String, dynamic>> pick(Iterable<Map<String, dynamic>> rows) => {for (final r in rows) r['id'] as String: r};
    final profile = LocalDb.row(LocalDb.profiles, pid);
    final attachments = pick(LocalDb.rows(LocalDb.attachments).where((a) => recs.contains(a['record_id'])));
    final files = <String>{
      for (final a in attachments.values)
        if (a['storage_path'] != null) a['storage_path'] as String,
      if (profile?['avatar_path'] != null) profile!['avatar_path'] as String,
    };
    return (
      tables: {
        'profiles': {if (profile != null) pid: profile},
        'records': pick(LocalDb.rows(LocalDb.records).where((r) => r['profile_id'] == pid)),
        'attachments': attachments,
        'notes': pick(LocalDb.rows(LocalDb.notes).where((n) => n['profile_id'] == pid)),
        'cards': pick(LocalDb.rows(LocalDb.cards).where((c) => c['profile_id'] == pid)),
      },
      files: files,
    );
  }

  /// Everything of profiles shared with you (kept out of your Drive sync).
  static ({Set<String> profiles, Set<String> rowIds, Set<String> files}) sharedInRows() {
    final pids = {for (final e in sharedIn.entries) if (e.value['claimed'] != true) e.key};
    final ids = <String>{};
    final files = <String>{};
    for (final pid in pids) {
      final r = rowsOf(pid);
      for (final t in r.tables.values) {
        ids.addAll(t.keys);
      }
      files.addAll(r.files);
    }
    return (profiles: pids, rowIds: ids, files: files);
  }

  Future<Snapshot> _local(String pid, {bool strip = false}) async {
    final r = rowsOf(pid);
    final tables = {for (final t in r.tables.entries) t.key: {for (final e in t.value.entries) e.key: Map<String, dynamic>.from(e.value)}};
    if (strip) {
      for (final rec in tables['records']!.values) {
        final cat = LocalDb.row(LocalDb.categories, '${rec['category_id']}');
        final secret = {
          for (final f in ((cat?['field_schema'] as List?) ?? const []))
            if ((f as Map)['type'] == 'secret') f['key'] as String
        };
        final fields = Map<String, dynamic>.from((rec['fields'] as Map?) ?? const {})..removeWhere((k, _) => secret.contains(k));
        rec['fields'] = fields;
        if (rec['is_sensitive'] == true) rec['notes'] = null;
      }
    }
    // Custom record types used here, so the other person can show them.
    final used = {for (final rec in tables['records']!.values) '${rec['category_id']}'};
    tables['categories'] = {
      for (final c in LocalDb.rows(LocalDb.categories))
        if (used.contains(c['id']) && c['built_in'] != true) c['id'] as String: c,
    };
    final files = <String, int>{};
    for (final k in r.files) {
      final b = await LocalDb.files.get(k);
      if (b != null && b.length <= maxFileBytes) files[k] = b.length;
    }
    return Snapshot(tables: tables, settings: const {}, files: files);
  }

  // ------------------------------------------------------------ keys
  Future<SecretKey> _shareKey(String id, Map<String, dynamic> doc) async {
    final cached = _keys[id];
    if (cached != null) return cached;
    final mine = doc['owner'] == uid;
    final other = base64Decode('${mine ? doc['recipientPub'] : doc['ownerPub']}');
    final wrap = await CloudCrypto.shareWrapKey(privateKey, other, id);
    final key = SecretKey(await CloudCrypto.open(wrap, '${doc['key']}'));
    return _keys[id] = key;
  }

  // ------------------------------------------------------------ user lookup
  static final _nameRule = RegExp(r'^[a-z0-9_.]{3,24}$');
  static String normalize(String name) => name.trim().toLowerCase().replaceFirst(RegExp(r'^@'), '');
  static String? checkName(String name) =>
      _nameRule.hasMatch(normalize(name)) ? null : 'Use 3–24 letters, numbers, dots or underscores.';

  // ------------------------------------------------------------ share / stop
  Future<ShareInfo> share(String pid, String toUsername, {required bool canEdit, bool hideSensitive = false, bool claimable = false}) async {
    if (username == null) throw CloudError('Choose your username first (Account and sync).');
    final name = normalize(toUsername);
    final user = await api.getDoc('usernames/$name');
    if (user == null) throw CloudError('No RecKip Vault user is called @$name.');
    if (user['uid'] == uid) throw CloudError("That's you. Enter the other person's username.");
    final existing = (await list()).where((s) => s.mine && s.profileId == pid && s.doc['recipient'] == user['uid']);
    if (existing.isNotEmpty) throw CloudError('This profile is already shared with @$name.');

    final id = base64Url.encode(CloudCrypto.randomBytes(15)).replaceAll(RegExp('[-_=]'), 'x');
    final shareKey = CloudCrypto.newDataKey();
    final wrap = await CloudCrypto.shareWrapKey(privateKey, base64Decode('${user['pub']}'), id);
    final profileName = '${LocalDb.row(LocalDb.profiles, pid)?['full_name'] ?? 'Profile'}';
    final doc = <String, dynamic>{
      'owner': uid,
      'ownerName': username,
      'ownerPub': base64Encode(publicKey),
      'recipient': user['uid'],
      'recipientName': name,
      'recipientPub': user['pub'],
      'readers': [uid, user['uid']],
      'editors': canEdit ? [user['uid']] : <String>[],
      'role': canEdit ? 'edit' : 'view',
      'hideSensitive': !canEdit && hideSensitive,
      'claimable': canEdit && claimable,
      'profileId': pid,
      'title': await CloudCrypto.seal(shareKey, utf8.encode(profileName)),
      'key': await CloudCrypto.seal(wrap, await shareKey.extractBytes()),
      'gen': '',
      'chunks': 0,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    };
    if (!await api.createDoc('shares', id, doc)) throw CloudError('Please try again.');
    _keys[id] = shareKey;
    await _syncOne(id, doc);
    return ShareInfo(id, doc, myUid: uid, title: profileName);
  }

  /// Owner: switch between view only and can edit.
  Future<void> setRole(ShareInfo s, {required bool canEdit}) async {
    final doc = await api.getDoc('shares/${s.id}');
    if (doc == null) return;
    await api.setDoc('shares/${s.id}', {
      ...doc,
      'role': canEdit ? 'edit' : 'view',
      'editors': canEdit ? [doc['recipient']] : <String>[],
      if (canEdit) 'hideSensitive': false,
      if (!canEdit) 'claimable': false,
    });
    await LocalDb.meta.delete('share_state_${s.id}'); // re-upload with the new rules
  }

  /// Owner: let the other person claim this profile as their own (or not).
  Future<void> setClaimable(ShareInfo s, bool claimable) async {
    final doc = await api.getDoc('shares/${s.id}');
    if (doc == null) return;
    await api.setDoc('shares/${s.id}', {
      ...doc,
      'claimable': claimable,
      if (claimable) ...{'role': 'edit', 'editors': [doc['recipient']], 'hideSensitive': false},
    });
  }

  /// Recipient: make a profile made for you your own. It stays shared (both
  /// of you can edit), and is now also kept in your own Google Drive, so it
  /// stays yours even if the owner stops sharing.
  Future<void> claim(ShareInfo s) async {
    final doc = await api.getDoc('shares/${s.id}');
    if (doc == null) throw CloudError('This profile is no longer shared with you.');
    if (doc['claimable'] != true || doc['role'] != 'edit') throw CloudError('@${doc['ownerName']} has not offered this profile to you.');
    await api.setDoc('shares/${s.id}', {...doc, 'claimedAt': DateTime.now().millisecondsSinceEpoch});
    await LocalDb.meta.put('shares_claimed', jsonEncode((claimedIds..add(s.id)).toList()));
    final m = sharedIn;
    if (m[s.profileId] != null) m[s.profileId]!['claimed'] = true;
    await _saveSharedIn(m);
  }

  /// Owner: stop sharing; the other person's copy disappears on their next sync.
  Future<void> stop(ShareInfo s) async {
    final doc = await api.getDoc('shares/${s.id}');
    if (doc != null) {
      try {
        final key = await _shareKey(s.id, doc);
        if ((doc['gen'] ?? '') != '') {
          final remote = await _download(s.id, doc, key);
          for (final f in remote.files.entries) {
            await _deleteFile(s.id, f.key, f.value);
          }
          for (var i = 0; i < (doc['chunks'] as int? ?? 0); i++) {
            await api.deleteDoc('shares/${s.id}/chunks/${doc['gen']}-$i');
          }
        }
      } catch (_) {}
      await api.deleteDoc('shares/${s.id}');
    }
    await LocalDb.meta.delete('share_state_${s.id}');
    _keys.remove(s.id);
  }

  /// Recipient: remove a profile shared with you from this account.
  Future<void> leave(ShareInfo s) async {
    final hidden = _hidden..add(s.id);
    await LocalDb.meta.put('shares_hidden', jsonEncode(hidden.toList()));
    if (isClaimed(s.profileId)) {
      await _saveSharedIn(sharedIn..remove(s.profileId)); // yours now: keep it
    } else {
      await _removeLocalCopy(s.profileId);
    }
  }

  // ------------------------------------------------------------ sync
  Future<List<ShareInfo>> list() async {
    final docs = await api.whereArrayContains('shares', 'readers', uid);
    final out = <ShareInfo>[];
    for (final (id, doc) in docs) {
      final s = ShareInfo(id, doc, myUid: uid);
      try {
        s.title = utf8.decode(await CloudCrypto.open(await _shareKey(id, doc), '${doc['title']}'));
      } catch (_) {}
      out.add(s);
    }
    return out;
  }

  /// Brings every share up to date. Returns the shares (for the Sharing screen).
  Future<List<ShareInfo>> syncAll() async {
    final shares = await list();
    final hidden = _hidden;
    final claimed = claimedIds;
    final incoming = <String, Map<String, dynamic>>{};
    for (final s in shares) {
      if (!s.mine && hidden.contains(s.id)) continue;
      if (!s.mine) {
        incoming[s.profileId] = {
          'id': s.id,
          'owner': s.ownerName,
          'role': s.role,
          'claimable': s.claimable,
          'claimed': s.claimable && claimed.contains(s.id),
        };
      }
    }
    // Mark incoming profiles before applying, so they stay out of Drive sync.
    final before = sharedIn;
    await _saveSharedIn(incoming);
    for (final s in shares) {
      if (!s.mine && hidden.contains(s.id)) continue;
      await _syncOne(s.id, s.doc);
    }
    // Shares that ended: remove the copy.
    for (final e in before.entries) {
      // A profile you claimed is yours: it stays when the share ends.
      if (!incoming.containsKey(e.key) && e.value['claimed'] != true) await _removeLocalCopy(e.key);
    }
    return shares;
  }

  (SyncBase, String?) _state(String id) {
    final s = LocalDb.meta.get('share_state_$id');
    if (s == null) return (SyncBase.empty(), null);
    final m = jsonDecode(s) as Map;
    return (SyncBase.fromJson(Map<String, dynamic>.from(m['base'] as Map)), m['gen'] as String?);
  }

  Future<void> _syncOne(String id, Map<String, dynamic> doc) async {
    final key = await _shareKey(id, doc);
    final mine = doc['owner'] == uid;
    final canEdit = doc['role'] == 'edit';
    final pid = '${doc['profileId']}';
    final (base, lastGen) = _state(id);
    final gen = '${doc['gen'] ?? ''}';

    final local = await _local(pid, strip: mine && doc['hideSensitive'] == true);
    Snapshot? remote;
    if (gen.isNotEmpty && gen != lastGen) remote = await _download(id, doc, key);
    final remoteFiles = remote?.files ?? {for (final k in base.files) k: _sizeOf(k)};

    Snapshot merged;
    var apply = false;
    if (mine && (!canEdit || base.isEmpty)) {
      // The owner's copy is the truth for view-only shares, and when a share
      // (re)starts, so a reduced copy never overwrites the owner's data.
      merged = local;
    } else if (!mine && !canEdit) {
      if (remote == null) {
        await _saveState(id, base, gen);
        return;
      }
      merged = remote;
      apply = true;
    } else {
      merged = remote == null ? local : mergeSnapshots(local, remote, base);
      apply = remote != null;
    }

    if (apply) await _apply(id, local, merged, remoteFiles, key);

    final fp = merged.fingerprint();
    final push = (mine || canEdit) &&
        (gen.isEmpty || (remote != null ? !remote.fingerprint().sameAs(fp) : !base.sameAs(fp)));
    var newGen = gen;
    if (push) newGen = await _upload(id, doc, key, merged, remoteFiles);
    await _saveState(id, fp, newGen);
  }

  Future<void> _saveState(String id, SyncBase base, String gen) =>
      LocalDb.meta.put('share_state_$id', jsonEncode({'gen': gen, 'base': base.toJson()}));

  int _sizeOf(String key) => (jsonDecode(LocalDb.meta.get('share_sizes') ?? '{}') as Map)[key] as int? ?? 0;
  Future<void> _rememberSize(String key, int size) async {
    final m = Map<String, dynamic>.from(jsonDecode(LocalDb.meta.get('share_sizes') ?? '{}') as Map)..[key] = size;
    await LocalDb.meta.put('share_sizes', jsonEncode(m));
  }

  Future<void> _apply(String id, Snapshot local, Snapshot merged, Map<String, int> remoteFiles, SecretKey key) async {
    for (final name in ['profiles', 'records', 'attachments', 'notes', 'cards']) {
      final box = LocalDb.tables[name]!;
      final want = merged.tables[name] ?? const <String, Map<String, dynamic>>{};
      final have = local.tables[name] ?? const <String, Map<String, dynamic>>{};
      for (final r in want.entries) {
        if (have[r.key] == null || rowHash(have[r.key]!) != rowHash(r.value)) await LocalDb.put(box, r.value);
      }
      for (final rid in have.keys) {
        if (!want.containsKey(rid)) await box.delete(rid);
      }
    }
    // Record types the sender made: add any missing here.
    for (final c in (merged.tables['categories'] ?? const <String, Map<String, dynamic>>{}).entries) {
      if (!LocalDb.categories.containsKey(c.key)) await LocalDb.put(LocalDb.categories, {...c.value, 'sort_order': 900});
    }
    for (final f in merged.files.entries) {
      if (local.files.containsKey(f.key) || await LocalDb.files.get(f.key) != null) continue;
      final bytes = await _downloadFile(id, f.key, remoteFiles[f.key] ?? f.value, key);
      await LocalDb.files.put(f.key, bytes);
      await _rememberSize(f.key, bytes.length);
    }
    for (final k in local.files.keys) {
      if (!merged.files.containsKey(k)) await LocalDb.files.delete(k);
    }
    onApplied();
  }

  Future<void> _removeLocalCopy(String pid) async {
    final r = rowsOf(pid);
    for (final t in r.tables.entries) {
      for (final rid in t.value.keys) {
        await LocalDb.tables[t.key]!.delete(rid);
      }
    }
    for (final f in r.files) {
      await LocalDb.files.delete(f);
    }
    final m = sharedIn..remove(pid);
    await _saveSharedIn(m);
    onApplied();
  }

  // ------------------------------------------------------------ Firestore I/O
  static List<String> _split(String s) =>
      [for (var i = 0; i < s.length || i == 0; i += _chunk) s.substring(i, i + _chunk > s.length ? s.length : i + _chunk)];

  static int _pieces(int size) {
    final sealedLen = 4 * ((size + 28 + 2) ~/ 3);
    return sealedLen == 0 ? 1 : (sealedLen + _chunk - 1) ~/ _chunk;
  }

  static String _fid(String key) => sha256.convert(utf8.encode(key)).toString().substring(0, 32);

  Future<Snapshot> _download(String id, Map<String, dynamic> doc, SecretKey key) async {
    final buf = StringBuffer();
    for (var i = 0; i < (doc['chunks'] as int); i++) {
      final d = await api.getDoc('shares/$id/chunks/${doc['gen']}-$i');
      if (d == null) throw CloudError('A shared profile changed while reading it. Trying again shortly.');
      buf.write(d['s']);
    }
    final json = utf8.decode(await CloudCrypto.open(key, buf.toString()));
    return Snapshot.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map));
  }

  Future<Uint8List> _downloadFile(String id, String fileKey, int size, SecretKey key) async {
    final buf = StringBuffer();
    for (var i = 0; i < _pieces(size); i++) {
      final d = await api.getDoc('shares/$id/files/${_fid(fileKey)}-$i');
      if (d == null) throw CloudError('A shared file is missing. Trying again shortly.');
      buf.write(d['s']);
    }
    return CloudCrypto.open(key, buf.toString());
  }

  Future<void> _deleteFile(String id, String fileKey, int size) async {
    for (var i = 0; i < _pieces(size); i++) {
      await api.deleteDoc('shares/$id/files/${_fid(fileKey)}-$i');
    }
  }

  Future<String> _upload(String id, Map<String, dynamic> doc, SecretKey key, Snapshot merged, Map<String, int> remoteFiles) async {
    for (final f in merged.files.entries) {
      if (remoteFiles.containsKey(f.key)) continue;
      final bytes = await LocalDb.files.get(f.key);
      if (bytes == null) continue;
      final pieces = _split(await CloudCrypto.seal(key, bytes));
      for (var i = 0; i < pieces.length; i++) {
        await api.setDoc('shares/$id/files/${_fid(f.key)}-$i', {'s': pieces[i]});
      }
      await _rememberSize(f.key, bytes.length);
    }
    final gen = base64Url.encode(CloudCrypto.randomBytes(6)).replaceAll('=', '');
    final pieces = _split(await CloudCrypto.seal(key, utf8.encode(jsonEncode(merged.toJson()))));
    for (var i = 0; i < pieces.length; i++) {
      await api.setDoc('shares/$id/chunks/$gen-$i', {'s': pieces[i]});
    }
    final fresh = await api.getDoc('shares/$id') ?? doc;
    await api.setDoc('shares/$id', {
      ...fresh,
      'gen': gen,
      'chunks': pieces.length,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'device': LocalDb.meta.get('device_id') ?? '',
    });
    final oldGen = '${fresh['gen'] ?? ''}';
    if (oldGen.isNotEmpty) {
      for (var i = 0; i < (fresh['chunks'] as int? ?? 0); i++) {
        await api.deleteDoc('shares/$id/chunks/$oldGen-$i');
      }
    }
    for (final f in remoteFiles.entries) {
      if (!merged.files.containsKey(f.key)) await _deleteFile(id, f.key, f.value);
    }
    doc
      ..['gen'] = gen
      ..['chunks'] = pieces.length;
    return gen;
  }
}
