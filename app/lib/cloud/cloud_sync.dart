import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';

import '../core/settings.dart';
import '../data/local_db.dart';
import 'cloud_config.dart';
import 'cloud_crypto.dart';
import 'firebase_rest.dart';
import 'google_auth.dart';
import 'merge.dart';

enum CloudStatus { notConfigured, signedOut, needsPin, syncing, synced, error }

/// Keeps this device and the account's encrypted cloud copy in step.
///
/// Cloud layout (Firestore, RecKip's own project):
///   reckip/{uid}                 gen, chunks, updatedAt, device, salt, wrapped, pinLength
///   reckip/{uid}/chunks/{gen}-{n} encrypted snapshot, split into 700 kB pieces
///   reckip/{uid}/files/{id}-{n}   encrypted attachment and photo bytes
///
///  - after every local change: merge with the cloud and upload (debounced)
///  - every 2 minutes and when the app comes back: download changes from other devices
class CloudSync extends ChangeNotifier with WidgetsBindingObserver {
  CloudSync._();
  static final instance = CloudSync._();

  CloudApi? _api;
  CloudApi get api => _api ??= FirebaseRest();
  set api(CloudApi a) => _api = a;

  /// Tests switch this on with a stand-in [api].
  bool forceConfigured = false;

  /// Tests switch off the background timers and change watchers.
  bool autoSync = true;
  bool get configured => forceConfigured || CloudConfig.ready;

  CloudUser? user;
  CloudStatus status = CloudStatus.signedOut;
  String? error;
  DateTime? lastSync;

  /// The account already had a cloud copy when you signed in.
  bool remoteExists = false;

  /// Length of the account's PIN (from the device that set it).
  int remotePinLength = 4;

  /// The PIN was changed on another device (sync still works; we ask once).
  bool pinChangedElsewhere = false;

  /// Files over [maxFileBytes] stay on this device (and in backups).
  int skippedFiles = 0;

  /// Bumped after changes from the cloud are applied here, so screens reload.
  final applied = ValueNotifier<int>(0);

  static const maxFileBytes = 20 * 1024 * 1024;
  static const _chunk = 700000;
  static const syncedSettings = ['user_name', 'user_email', 'user_phone', 'user_avatar', 'me_profile_id', 'deleted_categories'];

  SecretKey? _key;
  bool _resumed = false;
  bool _applying = false;
  bool _observing = false;
  Future<void> _chain = Future.value();
  Timer? _debounce, _poll;
  List<StreamSubscription>? _subs;

  bool get connected => user != null && _key != null;
  String get _root => '${CloudConfig.collection}/${user!.uid}';
  String? _m(String k) => LocalDb.meta.get(k);

  // ------------------------------------------------------------ lifecycle
  Future<void> start() async {
    if (!configured) {
      _set(CloudStatus.notConfigured);
      return;
    }
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
    final saved = _savedUser();
    if (saved == null) {
      _set(CloudStatus.signedOut);
      return;
    }
    user = saved;
    final k = _m('cloud_key');
    if (k == null) {
      _set(CloudStatus.needsPin);
      return;
    }
    _key = SecretKey(base64Decode(k));
    _begin();
    unawaited(syncNow());
  }

  void _begin() {
    if (!autoSync) return;
    _subs ??= [
      for (final box in LocalDb.tables.values) box.watch().listen((_) => _changed()),
      LocalDb.files.watch().listen((_) => _changed()),
      LocalDb.meta.watch().listen((e) {
        if (syncedSettings.contains(e.key)) _changed();
      }),
    ];
    _poll ??= Timer.periodic(const Duration(minutes: 2), (_) => syncNow());
  }

  void _stop() {
    for (final s in _subs ?? const <StreamSubscription>[]) {
      s.cancel();
    }
    _subs = null;
    _poll?.cancel();
    _poll = null;
    _debounce?.cancel();
  }

  void _changed() {
    if (_applying || !connected) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 4), syncNow);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && connected) syncNow();
  }

  void _set(CloudStatus s, [String? err]) {
    status = s;
    error = err;
    notifyListeners();
  }

  // ------------------------------------------------------------ account
  CloudUser? _savedUser() {
    final s = _m('cloud_user');
    if (s == null) return null;
    final m = jsonDecode(s) as Map;
    return CloudUser(
      uid: m['uid'] as String,
      email: (m['email'] as String?) ?? '',
      name: m['name'] as String?,
      provider: (m['provider'] as String?) ?? 'password',
      refreshToken: m['refresh'] as String,
    );
  }

  Future<void> _saveUser(CloudUser u) => LocalDb.meta.put(
      'cloud_user', jsonEncode({'uid': u.uid, 'email': u.email, 'name': u.name, 'provider': u.provider, 'refresh': u.refreshToken}));

  Future<void> signInWithEmail(String email, String password, {bool create = false}) async {
    final u = create ? await api.signUp(email.trim(), password) : await api.signIn(email.trim(), password);
    await _signedIn(u);
  }

  Future<void> signInWithGoogle() async {
    final token = await GoogleAuth.accessToken();
    await _signedIn(await api.signInWithGoogle(token));
  }

  Future<void> resetPassword(String email) => api.resetPassword(email.trim());

  Future<void> _signedIn(CloudUser u) async {
    final previous = _savedUser();
    if (previous != null && previous.uid != u.uid) await _forgetKeys();
    user = u;
    _resumed = true;
    await _saveUser(u);
    final head = await api.getDoc(_root);
    remoteExists = head != null;
    remotePinLength = (head?['pinLength'] as int?) ?? Settings.instance.pinLength;
    _set(CloudStatus.needsPin);
  }

  /// Turns on sync with the PIN. With an existing cloud copy, the PIN must be
  /// the account's PIN (from another device); it then becomes this device's
  /// PIN too. Returns false for a wrong PIN.
  Future<bool> connect(String pin) async {
    if (!_resumed) {
      user = await api.resume(user!);
      _resumed = true;
    }
    final head = await api.getDoc(_root);
    final SecretKey key;
    if (head == null) {
      if (!Settings.instance.checkPin(pin)) return false;
      key = CloudCrypto.newDataKey();
      final (salt, wrapped) = await CloudCrypto.wrap(key, pin);
      await LocalDb.meta.put('cloud_salt', salt);
      await LocalDb.meta.put('cloud_wrapped', wrapped);
    } else {
      final k = await CloudCrypto.unwrap('${head['salt']}', '${head['wrapped']}', pin);
      if (k == null) return false;
      key = k;
      await LocalDb.meta.put('cloud_salt', '${head['salt']}');
      await LocalDb.meta.put('cloud_wrapped', '${head['wrapped']}');
      if (!Settings.instance.checkPin(pin)) await Settings.instance.setPin(pin);
    }
    await LocalDb.meta.put('cloud_key', base64Encode(await key.extractBytes()));
    await LocalDb.meta.delete('sync_state');
    _key = key;
    pinChangedElsewhere = false;
    _begin();
    await syncNow();
    return true;
  }

  /// After the PIN was changed on another device: confirm the new PIN so
  /// every device uses the same one. Returns false for a wrong PIN.
  Future<bool> adoptAccountPin(String pin) async {
    final head = await api.getDoc(_root);
    if (head == null) return false;
    final k = await CloudCrypto.unwrap('${head['salt']}', '${head['wrapped']}', pin);
    if (k == null) return false;
    await LocalDb.meta.put('cloud_salt', '${head['salt']}');
    await LocalDb.meta.put('cloud_wrapped', '${head['wrapped']}');
    await Settings.instance.setPin(pin);
    pinChangedElsewhere = false;
    notifyListeners();
    return true;
  }

  /// Call after the PIN changes here: re-wraps the data key with the new PIN.
  Future<void> pinChanged(String pin) async {
    if (!connected) return;
    final (salt, wrapped) = await CloudCrypto.wrap(_key!, pin);
    await LocalDb.meta.put('cloud_salt', salt);
    await LocalDb.meta.put('cloud_wrapped', wrapped);
    await _queue(() async {
      final head = await api.getDoc(_root);
      if (head == null) return;
      await api.setDoc(_root, {...head, 'salt': salt, 'wrapped': wrapped, 'pinLength': pin.length});
    });
  }

  Future<void> _forgetKeys() async {
    for (final k in ['cloud_user', 'cloud_key', 'cloud_salt', 'cloud_wrapped', 'sync_state']) {
      await LocalDb.meta.delete(k);
    }
  }

  /// Signs out. Everything stays on this device.
  Future<void> signOut() async {
    _stop();
    await _chain.catchError((_) {});
    await _reset();
  }

  Future<void> _reset() async {
    _stop();
    api.signOut();
    await GoogleAuth.signOut();
    await _forgetKeys();
    user = null;
    _key = null;
    _resumed = false;
    remoteExists = false;
    pinChangedElsewhere = false;
    lastSync = null;
    _set(configured ? CloudStatus.signedOut : CloudStatus.notConfigured);
  }

  /// Deletes the account's cloud copy (this device keeps everything), then signs out.
  Future<void> deleteCloudCopy() async {
    await _queue(() async {
      final head = await api.getDoc(_root);
      if (head != null) {
        try {
          final remote = await _download(head);
          for (final f in remote.files.entries) {
            await _deleteFile(f.key, f.value);
          }
        } catch (_) {}
        for (var i = 0; i < (head['chunks'] as int? ?? 0); i++) {
          await api.deleteDoc('$_root/chunks/${head['gen']}-$i');
        }
        await api.deleteDoc(_root);
      }
    });
    await signOut();
  }

  // ------------------------------------------------------------ sync
  Future<void> syncNow() => _queue(_sync);

  Future<void> _queue(Future<void> Function() job) {
    final f = _chain.then((_) => job());
    _chain = f.catchError((_) {});
    return f;
  }

  Future<void> _sync() async {
    if (!connected) return;
    _set(CloudStatus.syncing);
    try {
      if (!_resumed) {
        user = await api.resume(user!);
        _resumed = true;
      }
      final st = _state();
      final base = st.$1 == user!.uid ? st.$2 : SyncBase.empty();
      final local = await _readLocal();
      final head = await api.getDoc(_root);
      if (head != null && '${head['salt']}' != _m('cloud_salt')) {
        pinChangedElsewhere = true;
        remotePinLength = (head['pinLength'] as int?) ?? remotePinLength;
      }

      Snapshot merged;
      Map<String, int> remoteFiles;
      Snapshot? remote;
      if (head == null) {
        merged = local;
        remoteFiles = {};
      } else if (head['gen'] == st.$3 && !base.isEmpty) {
        merged = local; // nothing new in the cloud since our last sync
        remoteFiles = {for (final k in base.files) k: _sizes[k] ?? 0};
      } else {
        try {
          remote = await _download(head);
        } on SecretBoxAuthenticationError {
          // The cloud copy was deleted and started again elsewhere with another key.
          _key = null;
          await LocalDb.meta.delete('cloud_key');
          remoteExists = true;
          _set(CloudStatus.needsPin);
          return;
        }
        remoteFiles = remote.files;
        merged = mergeSnapshots(local, remote, base);
        if (base.isEmpty) _dropSpareMe(local, merged);
      }

      final changedHere = await _apply(local, merged, remoteFiles);
      final fp = merged.fingerprint();
      final push = head == null || (remote != null ? !remote.fingerprint().sameAs(fp) : !base.sameAs(fp));
      var gen = '${head?['gen'] ?? ''}';
      if (push) gen = await _upload(merged, head, remoteFiles);

      await LocalDb.meta.put('sync_state', jsonEncode({'uid': user!.uid, 'gen': gen, 'base': fp.toJson()}));
      final refreshed = (api is FirebaseRest) ? (api as FirebaseRest).user : null;
      if (refreshed != null) {
        user = refreshed;
        await _saveUser(refreshed);
      }
      lastSync = DateTime.now();
      if (changedHere) {
        applied.value++;
        Settings.instance.reload();
      }
      _set(CloudStatus.synced);
    } on CloudError catch (e) {
      if (const {'INVALID_REFRESH_TOKEN', 'TOKEN_EXPIRED', 'USER_NOT_FOUND', 'USER_DISABLED'}.contains(e.code)) {
        await _reset();
        _set(CloudStatus.signedOut, 'Please sign in again.');
      } else {
        _set(CloudStatus.error, e.message);
      }
    } catch (e) {
      _set(CloudStatus.error, 'Sync failed: $e');
    }
  }

  (String?, SyncBase, String?) _state() {
    final s = _m('sync_state');
    if (s == null) return (null, SyncBase.empty(), null);
    final m = Map<String, dynamic>.from(jsonDecode(s) as Map);
    return (m['uid'] as String?, SyncBase.fromJson(Map<String, dynamic>.from(m['base'] as Map)), m['gen'] as String?);
  }

  Map<String, int> get _sizes =>
      {for (final e in (jsonDecode(_m('sync_sizes') ?? '{}') as Map).entries) e.key as String: (e.value as num).toInt()};

  Future<Snapshot> _readLocal() async {
    final sizes = _sizes;
    var sizesChanged = false;
    final files = <String, int>{};
    skippedFiles = 0;
    for (final k in LocalDb.files.keys.cast<String>()) {
      var size = sizes[k];
      if (size == null) {
        size = (await LocalDb.files.get(k))?.length ?? 0;
        sizes[k] = size;
        sizesChanged = true;
      }
      if (size > maxFileBytes) {
        skippedFiles++;
      } else {
        files[k] = size;
      }
    }
    if (sizesChanged) await LocalDb.meta.put('sync_sizes', jsonEncode(sizes));
    return Snapshot(
      tables: {
        for (final t in LocalDb.tables.entries) t.key: {for (final r in LocalDb.rows(t.value)) r['id'] as String: r},
      },
      settings: {
        for (final k in syncedSettings)
          if (_m(k) != null) k: _m(k)!,
      },
      files: files,
    );
  }

  /// A new device makes its own empty "me" profile; when the account already
  /// has one, keep that and drop the empty one.
  void _dropSpareMe(Snapshot local, Snapshot merged) {
    final mine = local.settings['me_profile_id'], theirs = merged.settings['me_profile_id'];
    if (mine == null || theirs == null || mine == theirs) return;
    final used = ['records', 'notes', 'cards', 'attachments'].any(
      (t) => (merged.tables[t] ?? const {}).values.any((r) => r['profile_id'] == mine),
    );
    if (!used) merged.tables['profiles']?.remove(mine);
  }

  Future<bool> _apply(Snapshot local, Snapshot merged, Map<String, int> remoteFiles) async {
    var changed = false;
    _applying = true;
    try {
      for (final t in LocalDb.tables.entries) {
        final want = merged.tables[t.key] ?? const <String, Map<String, dynamic>>{};
        final have = local.tables[t.key] ?? const <String, Map<String, dynamic>>{};
        for (final r in want.entries) {
          final h = have[r.key];
          if (h == null || rowHash(h) != rowHash(r.value)) {
            await LocalDb.put(t.value, r.value);
            changed = true;
          }
        }
        for (final id in have.keys) {
          if (!want.containsKey(id)) {
            await t.value.delete(id);
            changed = true;
          }
        }
      }
      for (final k in syncedSettings) {
        final v = merged.settings[k];
        if (v == _m(k)) continue;
        changed = true;
        v == null ? await LocalDb.meta.delete(k) : await LocalDb.meta.put(k, v);
      }
      final sizes = _sizes;
      for (final f in merged.files.entries) {
        if (local.files.containsKey(f.key)) continue;
        final bytes = await _downloadFile(f.key, remoteFiles[f.key] ?? f.value);
        await LocalDb.files.put(f.key, bytes);
        sizes[f.key] = bytes.length;
        changed = true;
      }
      await LocalDb.meta.put('sync_sizes', jsonEncode(sizes));
      for (final k in local.files.keys) {
        if (!merged.files.containsKey(k)) {
          await LocalDb.files.delete(k);
          changed = true;
        }
      }
    } finally {
      // Let Hive's change events (delivered asynchronously) pass first.
      await Future<void>.delayed(Duration.zero);
      _applying = false;
    }
    return changed;
  }

  // ------------------------------------------------------------ cloud I/O
  static List<String> _split(String s) =>
      [for (var i = 0; i < s.length || i == 0; i += _chunk) s.substring(i, i + _chunk > s.length ? s.length : i + _chunk)];

  static int _pieces(int size) {
    final sealedLen = 4 * ((size + 28 + 2) ~/ 3);
    return sealedLen == 0 ? 1 : (sealedLen + _chunk - 1) ~/ _chunk;
  }

  static String _fileId(String key) => sha256.convert(utf8.encode(key)).toString().substring(0, 32);

  Future<Snapshot> _download(Map<String, dynamic> head) async {
    final buf = StringBuffer();
    for (var i = 0; i < (head['chunks'] as int); i++) {
      final d = await api.getDoc('$_root/chunks/${head['gen']}-$i');
      if (d == null) throw CloudError('The cloud copy changed while reading it. Trying again shortly.');
      buf.write(d['s']);
    }
    final json = utf8.decode(await CloudCrypto.open(_key!, buf.toString()));
    return Snapshot.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map));
  }

  Future<Uint8List> _downloadFile(String key, int size) async {
    final id = _fileId(key);
    final buf = StringBuffer();
    for (var i = 0; i < _pieces(size); i++) {
      final d = await api.getDoc('$_root/files/$id-$i');
      if (d == null) throw CloudError('A file is missing in the cloud copy. Trying again shortly.');
      buf.write(d['s']);
    }
    return CloudCrypto.open(_key!, buf.toString());
  }

  Future<void> _deleteFile(String key, int size) async {
    final id = _fileId(key);
    for (var i = 0; i < _pieces(size); i++) {
      await api.deleteDoc('$_root/files/$id-$i');
    }
  }

  Future<String> _upload(Snapshot merged, Map<String, dynamic>? head, Map<String, int> remoteFiles) async {
    // 1. files the cloud doesn't have yet
    for (final f in merged.files.entries) {
      if (remoteFiles.containsKey(f.key)) continue;
      final bytes = await LocalDb.files.get(f.key);
      if (bytes == null) continue;
      final pieces = _split(await CloudCrypto.seal(_key!, bytes));
      final id = _fileId(f.key);
      for (var i = 0; i < pieces.length; i++) {
        await api.setDoc('$_root/files/$id-$i', {'s': pieces[i]});
      }
    }
    // 2. the snapshot, under a new generation so readers never see half of it
    final gen = base64Url.encode(CloudCrypto.randomBytes(6));
    final pieces = _split(await CloudCrypto.seal(_key!, utf8.encode(jsonEncode(merged.toJson()))));
    for (var i = 0; i < pieces.length; i++) {
      await api.setDoc('$_root/chunks/$gen-$i', {'s': pieces[i]});
    }
    // 3. point the account at it (keeping the account's current PIN wrap)
    await api.setDoc(_root, {
      'v': 1,
      'gen': gen,
      'chunks': pieces.length,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'device': _deviceId(),
      'salt': head?['salt'] ?? _m('cloud_salt'),
      'wrapped': head?['wrapped'] ?? _m('cloud_wrapped'),
      'pinLength': head?['pinLength'] ?? Settings.instance.pinLength,
    });
    // 4. tidy up the old generation and files no longer used
    if (head != null) {
      for (var i = 0; i < (head['chunks'] as int? ?? 0); i++) {
        await api.deleteDoc('$_root/chunks/${head['gen']}-$i');
      }
    }
    for (final f in remoteFiles.entries) {
      if (!merged.files.containsKey(f.key)) await _deleteFile(f.key, f.value);
    }
    return gen;
  }

  String _deviceId() {
    var id = _m('device_id');
    if (id == null) {
      id = base64Url.encode(CloudCrypto.randomBytes(9));
      LocalDb.meta.put('device_id', id);
    }
    return id;
  }

  /// Tests: forget the in-memory session (as if the app closed), keeping
  /// what is saved on the device.
  void forgetInMemory() {
    _stop();
    user = null;
    _key = null;
    _resumed = false;
    remoteExists = false;
    pinChangedElsewhere = false;
    _chain = Future.value();
    status = CloudStatus.signedOut;
  }

  // ------------------------------------------------------------ Drive helpers
  /// The data key and its PIN wrap, for encrypting Google Drive backups.
  (SecretKey, String, String)? get backupKey {
    final salt = _m('cloud_salt'), wrapped = _m('cloud_wrapped');
    if (_key == null || salt == null || wrapped == null) return null;
    return (_key!, salt, wrapped);
  }
}
