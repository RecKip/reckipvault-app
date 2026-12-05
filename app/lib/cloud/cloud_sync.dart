import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:hive_ce/hive.dart';

import '../core/settings.dart';
import '../data/local_db.dart';
import 'cloud_config.dart';
import '../core/notifications.dart';
import 'cloud_crypto.dart';
import 'devices.dart';
import 'drive_api.dart';
import 'firebase_rest.dart';
import 'google_auth.dart';
import 'merge.dart';
import 'share_sync.dart';

enum CloudStatus { notConfigured, signedOut, needsPin, needsApproval, needsDrive, syncing, synced, error }

/// Keeps this device and the account's encrypted cloud copy in step.
///
/// Where things live:
///   Firestore users/{uid} (RecKip Vault's project): only a pointer — gen, snapshot
///     (Drive file id), driveAccount, updatedAt, device, salt, wrapped, pinLength
///   The user's own Google Drive, RecKip Vault's hidden app folder:
///     reckip-vault-sync-{gen}.bin   the encrypted snapshot (records, notes, settings…)
///     reckip-vault-file-{id}.bin    each encrypted attachment or photo
///
///  - after every local change: merge with the cloud and upload (debounced)
///  - every 2 minutes and when the app comes back: download changes from other devices
class CloudSync extends ChangeNotifier with WidgetsBindingObserver {
  CloudSync._();
  static final instance = CloudSync._();

  BlobStore? _store;
  BlobStore get store => _store ??= DriveStore();
  set store(BlobStore s) => _store = s;

  /// The Google account whose Drive holds this account's data (from another device).
  String? driveAccountHint;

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

  /// Shortest PIN allowed with sync (the PIN protects the cloud copy's key).
  static const minSyncPin = 6;

  /// Signed in with a PIN shorter than [minSyncPin] (from an earlier version).
  bool get pinTooShort => user != null && Settings.instance.pinLength < minSyncPin;

  /// The PIN was changed on another device (sync still works; we ask once).
  bool pinChangedElsewhere = false;

  /// Files over [maxFileBytes] stay on this device (and in backup files).
  int skippedFiles = 0;

  /// Devices signed in to this account (after the last sync).
  List<DeviceEntry> devices = const [];

  /// This device's entry (pending while it waits for approval).
  DeviceEntry? thisDevice;

  /// Other devices waiting for you to approve them.
  List<DeviceEntry> get waitingDevices => [for (final d in devices) if (d.pending && d.id != _deviceId()) d];

  Timer? _approvalPoll;

  /// Live shares you own or that were shared with you (after the last sync).
  List<ShareInfo> shares = const [];
  String? shareError;

  /// Your RecKip Vault username (people share profiles with you by it).
  String? get username => _m('username');

  /// Bumped after changes from the cloud are applied here, so screens reload.
  final applied = ValueNotifier<int>(0);

  static const maxFileBytes = 50 * 1024 * 1024;
  static const syncedSettings = ['user_name', 'user_email', 'user_phone', 'user_avatar', 'me_profile_id', 'deleted_categories', 'shares_claimed'];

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
    if (s != CloudStatus.syncing) step = null;
    _log(err == null ? s.name : '${s.name}: $err');
    notifyListeners();
  }

  /// What sync is doing right now (shown while syncing), and a short history
  /// of recent steps for "Sync details".
  String? step;
  final List<String> syncLog = [];

  void _log(String text) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    syncLog.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)}  $text');
    if (syncLog.length > 80) syncLog.removeAt(0);
  }

  void _step(String text) {
    step = text;
    _log(text);
    notifyListeners();
  }

  /// Files that couldn't be fetched this time (tried again on the next sync).
  final Set<String> _failedDownloads = {};
  int failedUploads = 0;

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
    // Ask for the Drive folder at the same time, so there's one Google prompt.
    final token = await GoogleAuth.accessToken(scopes: const [DriveApi.scope]);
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
    driveAccountHint = head?['driveAccount'] as String?;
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
      if (pin.length < minSyncPin) {
        throw CloudError('Sync needs a 6-digit PIN. Change it in Settings → Change PIN, then turn on sync.', code: 'pin-short');
      }
      key = CloudCrypto.newDataKey();
      final (salt, wrapped) = await CloudCrypto.wrap(key, pin);
      await LocalDb.meta.put('cloud_salt', salt);
      await LocalDb.meta.put('cloud_wrapped', wrapped);
    } else {
      final k = await CloudCrypto.unwrap('${head['salt']}', '${head['wrapped']}', pin);
      if (k == null) return false;
      key = k;
      var salt = '${head['salt']}', wrapped = '${head['wrapped']}';
      if (CloudCrypto.isLegacy(salt)) {
        // Made by an earlier version: lock the key again with Argon2id.
        (salt, wrapped) = await CloudCrypto.wrap(key, pin);
        await api.setDoc(_root, {...head, 'salt': salt, 'wrapped': wrapped});
      }
      await LocalDb.meta.put('cloud_salt', salt);
      await LocalDb.meta.put('cloud_wrapped', wrapped);
      if (!Settings.instance.checkPin(pin)) await Settings.instance.setPin(pin);
    }
    await LocalDb.meta.put('cloud_key', base64Encode(await key.extractBytes()));
    await LocalDb.meta.delete('sync_state');
    _key = key;
    pinChangedElsewhere = false;
    driveAccountHint = head?['driveAccount'] as String?;
    if (!await _registerDevice(firstSetup: head == null)) {
      _waitForApproval();
      return true;
    }
    return _afterApproved();
  }

  Future<bool> _afterApproved() async {
    _approvalPoll?.cancel();
    _begin();
    try {
      await _checkDrive(await store.account());
    } on CloudError catch (e) {
      _set(CloudStatus.needsDrive, e.code == 'drive-reconnect' ? null : e.message);
      return true;
    }
    await syncNow();
    return true;
  }

  /// Connects the user's Google Drive, where the encrypted data is kept.
  Future<void> connectDrive() async {
    final email = await store.connect();
    await _checkDrive(email);
    await syncNow();
  }

  Future<void> _checkDrive(String email) async {
    final want = driveAccountHint ?? _m('drive_account');
    if (want != null && want.isNotEmpty && want.toLowerCase() != email.toLowerCase()) {
      throw CloudError('Your RecKip Vault data is in the Google Drive of $want. Connect that Google account.', code: 'drive-account');
    }
    await LocalDb.meta.put('drive_account', email);
  }

  String? get driveAccount => _m('drive_account');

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
    for (final k in [
      'cloud_user', 'cloud_key', 'cloud_salt', 'cloud_wrapped', 'sync_state', 'drive_account', 'drive_ids', //
      'username', 'share_pub', 'share_priv', 'shares_hidden',
    ]) {
      await LocalDb.meta.delete(k);
    }
  }

  /// Signs out. Everything stays on this device.
  Future<void> signOut() async {
    _stop();
    await _chain.catchError((_) {});
    if (user != null) {
      try {
        await api.deleteDoc('$_devicesPath/${_deviceId()}');
      } catch (_) {}
    }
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
    driveAccountHint = null;
    shares = const [];
    shareError = null;
    devices = const [];
    thisDevice = null;
    _approvalPoll?.cancel();
    lastSync = null;
    _set(configured ? CloudStatus.signedOut : CloudStatus.notConfigured);
  }

  /// Deletes the account's cloud copy (this device keeps everything), then signs out.
  Future<void> deleteCloudCopy() async {
    await _queue(_deleteCloudData);
    await signOut();
  }

  /// Deletes the account completely: your shares, your username, the synced
  /// copy in your Drive and the sign-in itself. This device keeps everything.
  Future<void> deleteAccount() async {
    await _queue(() async {
      if (!_resumed) {
        user = await api.resume(user!);
        _resumed = true;
      }
      final ss = _shareSync;
      if (ss != null) {
        for (final s in await ss.list()) {
          if (s.mine) await ss.stop(s);
        }
      }
      if (username != null) await api.deleteDoc('usernames/$username');
      await _deleteCloudData();
      await api.deleteAccount();
    });
    await signOut();
  }

  Future<void> _deleteCloudData() async {
    {
      final head = await api.getDoc(_root);
      if (head != null) {
        if (head['storage'] == 'drive') {
          try {
            final remote = await _download(head);
            for (final k in remote.files.keys) {
              await _deleteFile(k);
            }
          } catch (_) {}
          if (head['snapshot'] != null) await store.delete('${head['snapshot']}');
        }
        await _deleteLegacyChunks(head);
        await api.deleteDoc(_root);
      }
      try {
        for (final (id, _) in await api.listDocs(_devicesPath)) {
          await api.deleteDoc('$_devicesPath/$id');
        }
      } catch (_) {}
    }
  }

  // ------------------------------------------------------------ sync
  Future<void> syncNow() => _queue(_sync);

  Future<void> _queue(Future<void> Function() job) {
    // A job that never finishes must not block every later sync.
    final f = _chain.then((_) => job().timeout(const Duration(minutes: 10), onTimeout: () {
          _set(CloudStatus.error, 'Sync took too long${step == null ? '' : ' ($step)'}. It will try again.');
        }));
    _chain = f.catchError((_) {});
    return f;
  }

  Future<void> _sync() async {
    if (!connected) return;
    _set(CloudStatus.syncing);
    try {
      _failedDownloads.clear();
      if (!_resumed) {
        _step('Signing in');
        user = await api.resume(user!);
        _resumed = true;
      }
      _step('Checking this device');
      if (!await _checkThisDevice()) return;
      final st = _state();
      final base = st.$1 == user!.uid ? st.$2 : SyncBase.empty();
      _step('Reading this device');
      final local = await _readLocal();
      _step('Checking the cloud');
      final head = await api.getDoc(_root);
      if (head != null && '${head['salt']}' != _m('cloud_salt')) {
        pinChangedElsewhere = true;
        remotePinLength = (head['pinLength'] as int?) ?? remotePinLength;
      }

      final keysMissing = await _ensureShareKeys(head);

      Snapshot merged;
      Map<String, int> remoteFiles;
      Snapshot? remote;
      // A copy made before data moved to Google Drive is replaced by this device's.
      final legacy = head != null && head['storage'] != 'drive';
      if (head == null || legacy) {
        merged = local;
        remoteFiles = {};
      } else if (head['gen'] == st.$3 && !base.isEmpty) {
        merged = local; // nothing new in the cloud since our last sync
        remoteFiles = {for (final k in base.files) k: _sizes[k] ?? 0};
      } else {
        try {
          _step('Downloading the latest copy');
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

      _step('Saving changes on this device');
      final changedHere = await _apply(local, merged, remoteFiles);
      final fp = merged.fingerprint();
      final push = head == null || legacy || keysMissing || (remote != null ? !remote.fingerprint().sameAs(fp) : !base.sameAs(fp));
      var gen = '${head?['gen'] ?? ''}';
      var saved = merged;
      if (push) (gen, saved) = await _upload(merged, head, remoteFiles);
      // Files that didn't download or upload this time stay out of the base,
      // so the next sync fetches or sends them instead of treating them as deleted.
      if (_failedDownloads.isNotEmpty) {
        saved = Snapshot(
            tables: saved.tables,
            settings: saved.settings,
            files: {...saved.files}..removeWhere((k, _) => _failedDownloads.contains(k)));
      }

      await LocalDb.meta.put('sync_state', jsonEncode({'uid': user!.uid, 'gen': gen, 'base': saved.fingerprint().toJson()}));
      final refreshed = (api is FirebaseRest) ? (api as FirebaseRest).user : null;
      if (refreshed != null) {
        user = refreshed;
        await _saveUser(refreshed);
      }
      lastSync = DateTime.now();
      _step('Shared profiles');
      await _syncShares();
      _step('Your devices');
      await _checkOtherDevices();
      if (changedHere) {
        applied.value++;
        Settings.instance.reload();
      }
      _set(CloudStatus.synced);
    } on CloudError catch (e) {
      if (e.code == 'drive-reconnect' || e.code == 'drive-account') {
        _set(CloudStatus.needsDrive, e.code == 'drive-account' ? e.message : null);
        return;
      }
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
    // Profiles shared with you sync through the share, not your Drive.
    final shared = ShareSync.sharedInRows();
    files.removeWhere((k, _) => shared.files.contains(k));
    return Snapshot(
      tables: {
        for (final t in LocalDb.tables.entries)
          t.key: {
            for (final r in LocalDb.rows(t.value))
              if (!shared.rowIds.contains(r['id'])) r['id'] as String: r,
          },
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
      final todo = [for (final f in merged.files.keys) if (!local.files.containsKey(f)) f];
      for (var i = 0; i < todo.length; i++) {
        _step('Downloading files ${i + 1} of ${todo.length}');
        final Uint8List bytes;
        try {
          bytes = await _downloadFile(todo[i]);
        } on CloudError catch (e) {
          if (e.code == 'drive-reconnect' || e.code == 'drive-account') rethrow;
          _log('File skipped for now: ${e.message}');
          _failedDownloads.add(todo[i]);
          continue;
        }
        await LocalDb.files.put(todo[i], bytes);
        sizes[todo[i]] = bytes.length;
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

  // ------------------------------------------------------------ devices
  String get _devicesPath => '$_root/devices';

  Future<void> _putDevice(String id, Map<String, dynamic> fields) => api.setDoc('$_devicesPath/$id', fields);

  /// Adds this device to the account. Approved straight away when it's the
  /// account's first device (or was already syncing before approvals existed);
  /// otherwise it waits for approval from another device.
  Future<bool> _registerDevice({required bool firstSetup}) async {
    final id = _deviceId();
    final list = [for (final (k, d) in await api.listDocs(_devicesPath)) DeviceEntry(k, d)];
    devices = list;
    final mine = list.where((d) => d.id == id).firstOrNull;
    if (mine != null && mine.status != 'denied' && mine.status != 'revoked') {
      thisDevice = mine;
      return mine.approved;
    }
    final (name, platform) = await thisDeviceName();
    final now = DateTime.now().millisecondsSinceEpoch;
    final auto = firstSetup || !list.any((d) => d.approved);
    final doc = {
      'name': name,
      'platform': platform,
      'status': auto ? 'approved' : 'pending',
      'createdAt': now,
      'lastSeen': now,
      if (auto) 'approvedBy': firstSetup ? 'first device' : 'only device',
    };
    await _putDevice(id, doc);
    thisDevice = DeviceEntry(id, doc);
    devices = [...list.where((d) => d.id != id), thisDevice!];
    return auto;
  }

  void _waitForApproval() {
    _set(CloudStatus.needsApproval);
    _approvalPoll?.cancel();
    if (autoSync) _approvalPoll = Timer.periodic(const Duration(seconds: 15), (_) => checkApproval());
  }

  /// Pending device: checks whether another device approved it yet.
  Future<void> checkApproval() async {
    if (user == null || _key == null) return;
    final d = await api.getDoc('$_devicesPath/${_deviceId()}');
    if (d == null) return;
    thisDevice = DeviceEntry(_deviceId(), d);
    if (thisDevice!.approved) {
      await _afterApproved();
    } else if (thisDevice!.status == 'denied') {
      await _reset();
      _set(CloudStatus.signedOut, 'This sign-in was declined on another device.');
    } else {
      notifyListeners();
    }
  }

  /// Pending for 24 hours with no other device to approve it: approve itself.
  Future<void> approveSelfAfterWait() async {
    final me = thisDevice;
    if (me == null || !me.canSelfApprove) return;
    await _putDevice(me.id, {...me.doc, 'status': 'approved', 'approvedBy': 'waited 24 hours'});
    await checkApproval();
  }

  /// Runs at the start of every sync. False when this device may not sync.
  Future<bool> _checkThisDevice() async {
    final id = _deviceId();
    final d = await api.getDoc('$_devicesPath/$id');
    if (d == null) {
      // Synced before device approvals existed: add it as approved.
      if (!await _registerDevice(firstSetup: false) && _m('sync_state') == null) {
        _waitForApproval();
        return false;
      }
      if (!(thisDevice?.approved ?? false)) {
        await _putDevice(id, {...thisDevice!.doc, 'status': 'approved', 'approvedBy': 'already syncing'});
      }
      return true;
    }
    thisDevice = DeviceEntry(id, d);
    switch (thisDevice!.status) {
      case 'approved':
        final seen = thisDevice!.lastSeen;
        if (seen == null || DateTime.now().difference(seen) > const Duration(hours: 1)) {
          await _putDevice(id, {...d, 'lastSeen': DateTime.now().millisecondsSinceEpoch});
        }
        return true;
      case 'pending':
        _waitForApproval();
        return false;
      case 'erase':
        await api.deleteDoc('$_devicesPath/$id');
        await _reset();
        await Settings.instance.eraseEverything();
        _set(CloudStatus.signedOut, 'This device was signed out and erased from another device.');
        return false;
      default: // revoked, denied
        await api.deleteDoc('$_devicesPath/$id');
        await _reset();
        _set(CloudStatus.signedOut, 'This device was signed out from another device.');
        return false;
    }
  }

  /// Alerts about devices that signed in since we last looked.
  Future<void> _checkOtherDevices() async {
    final list = [for (final (k, d) in await api.listDocs(_devicesPath)) DeviceEntry(k, d)];
    devices = list;
    final seenRaw = _m('devices_seen');
    final seen = ((jsonDecode(seenRaw ?? '[]') as List)).cast<String>().toSet();
    final me = _deviceId();
    final fresh = list.where((d) => d.id != me && !seen.contains('${d.id}:${d.status}') && (d.pending || d.approved)).toList();
    if (seenRaw != null) {
      for (final d in fresh) {
        await NotificationService.instance.showNow(
          d.id.hashCode,
          d.pending ? 'New sign-in waiting for approval' : 'New sign-in to RecKip Vault',
          d.pending
              ? '${d.name} wants to open your RecKip Vault. Approve it only if it was you.'
              : '${d.name} signed in to your account. If this wasn\'t you, sign it out in Settings.',
          route: '/settings/account',
        );
      }
    }
    await LocalDb.meta.put('devices_seen', jsonEncode([for (final d in list) '${d.id}:${d.status}']));
  }

  Future<void> _deviceAction(DeviceEntry d, String status) async {
    await _queue(() async {
      final cur = await api.getDoc('$_devicesPath/${d.id}');
      if (cur == null) return;
      await _putDevice(d.id, {...cur, 'status': status, if (status == 'approved') 'approvedBy': thisDevice?.name ?? 'another device'});
      devices = [for (final (k, x) in await api.listDocs(_devicesPath)) DeviceEntry(k, x)];
    });
    notifyListeners();
  }

  Future<void> approveDevice(DeviceEntry d) => _deviceAction(d, 'approved');
  Future<void> declineDevice(DeviceEntry d) => _deviceAction(d, 'denied');

  /// Signs another device out on its next sync; with [erase] it also erases
  /// everything stored on it (for a lost or stolen phone).
  Future<void> signOutDevice(DeviceEntry d, {bool erase = false}) => _deviceAction(d, erase ? 'erase' : 'revoked');

  Future<void> refreshDevices() async {
    if (!connected) return;
    await _queue(() async => devices = [for (final (k, x) in await api.listDocs(_devicesPath)) DeviceEntry(k, x)]);
    notifyListeners();
  }

  // ------------------------------------------------------------ sharing
  /// Makes sure this account has a key pair for sharing. Uses the one in the
  /// cloud if another device made it. True when the cloud doesn't have it yet.
  Future<bool> _ensureShareKeys(Map<String, dynamic>? head) async {
    if (head?['username'] != null && _m('username') == null) await LocalDb.meta.put('username', '${head!['username']}');
    if (head?['sharePub'] != null && head?['sharePriv'] != null) {
      if (_m('share_pub') != head!['sharePub']) {
        try {
          final priv = await CloudCrypto.open(_key!, '${head['sharePriv']}');
          await LocalDb.meta.put('share_pub', '${head['sharePub']}');
          await LocalDb.meta.put('share_priv', base64Encode(priv));
        } catch (_) {}
      }
      return false;
    }
    if (_m('share_pub') == null) {
      final (pub, priv) = await CloudCrypto.newShareKeys();
      await LocalDb.meta.put('share_pub', base64Encode(pub));
      await LocalDb.meta.put('share_priv', base64Encode(priv));
    }
    return true;
  }

  ShareSync? get _shareSync {
    final pub = _m('share_pub'), priv = _m('share_priv');
    if (!connected || pub == null || priv == null) return null;
    return ShareSync(
      api: api,
      uid: user!.uid,
      privateKey: base64Decode(priv),
      publicKey: base64Decode(pub),
      username: username,
      onApplied: () => applied.value++,
    );
  }

  Future<void> _syncShares() async {
    final ss = _shareSync;
    if (ss == null) return;
    _applying = true;
    try {
      shares = await ss.syncAll();
      shareError = null;
    } on CloudError catch (e) {
      shareError = e.message;
    } catch (e) {
      shareError = 'Sharing: $e';
    } finally {
      await Future<void>.delayed(Duration.zero);
      _applying = false;
    }
  }

  ShareSync _requireShares() {
    final ss = _shareSync;
    if (ss == null) throw CloudError('Turn on sync first (Settings → Account and sync).');
    return ss;
  }

  /// Claims a username so people can share profiles with you.
  Future<void> claimUsername(String name) async {
    final err = ShareSync.checkName(name);
    if (err != null) throw CloudError(err);
    final n = ShareSync.normalize(name);
    if (username != null) throw CloudError('You already have the username @$username.');
    await _queue(() async {
      final pub = _m('share_pub');
      if (pub == null) throw CloudError('Sync once first, then choose a username.');
      if (!await api.createDoc('usernames', n, {'uid': user!.uid, 'pub': pub})) {
        throw CloudError('@$n is taken. Try another.');
      }
      await LocalDb.meta.put('username', n);
      final head = await api.getDoc(_root);
      if (head != null) await api.setDoc(_root, {...head, 'username': n});
    });
    notifyListeners();
  }

  Future<void> shareProfile(String profileId, String toUsername, {required bool canEdit, bool hideSensitive = false, bool claimable = false}) =>
      _shareAction((ss) => ss.share(profileId, toUsername, canEdit: canEdit, hideSensitive: hideSensitive, claimable: claimable));

  Future<void> setShareClaimable(ShareInfo s, bool claimable) => _shareAction((ss) => ss.setClaimable(s, claimable));

  /// Profiles made for you that you haven't claimed yet.
  List<ShareInfo> get claimOffers => [for (final s in shares) if (!s.mine && s.claimable && !ShareSync.claimedIds.contains(s.id)) s];

  /// Makes a profile someone made for you your own profile: it becomes your
  /// Home ("me"), stays shared with them, and is kept in your Drive too.
  Future<void> claimProfile(String profileId) async {
    final s = shares.where((x) => !x.mine && x.profileId == profileId).firstOrNull;
    if (s == null) throw CloudError('This profile is no longer shared with you.');
    await _shareAction((ss) async {
      await ss.claim(s);
      final old = LocalDb.meta.get('me_profile_id');
      await LocalDb.meta.put('me_profile_id', profileId);
      // Drop the empty "Me" this account started with; keep it if it has anything.
      if (old != null && old != profileId) {
        bool usedBy(Box<String> box) => LocalDb.rows(box).any((r) => r['profile_id'] == old);
        if (!usedBy(LocalDb.records) && !usedBy(LocalDb.notes) && !usedBy(LocalDb.cards)) await LocalDb.profiles.delete(old);
      }
      final name = '${LocalDb.row(LocalDb.profiles, profileId)?['full_name'] ?? ''}';
      if ((_m('user_name') ?? '').trim().isEmpty || _m('user_name') == 'Me') {
        if (name.isNotEmpty) await LocalDb.meta.put('user_name', name);
      }
    });
    await syncNow();
  }

  Future<void> setShareRole(ShareInfo s, {required bool canEdit}) => _shareAction((ss) => ss.setRole(s, canEdit: canEdit));
  Future<void> stopSharing(ShareInfo s) => _shareAction((ss) => ss.stop(s));
  Future<void> leaveShare(ShareInfo s) => _shareAction((ss) => ss.leave(s));

  Future<void> _shareAction(Future<void> Function(ShareSync) job) async {
    final ss = _requireShares();
    await _queue(() async {
      await job(ss);
      await _syncShares();
    });
    notifyListeners();
  }

  /// Refreshes the share list (Sharing screen).
  Future<void> refreshShares() async {
    await _queue(_syncShares);
    notifyListeners();
  }

  // ------------------------------------------------------------ cloud I/O
  static String _fileId(String key) => sha256.convert(utf8.encode(key)).toString().substring(0, 32);
  static String _fileName(String key) => 'reckip-vault-file-${_fileId(key)}.bin';

  Map<String, String> get _driveIds => Map<String, String>.from(jsonDecode(_m('drive_ids') ?? '{}') as Map);
  Future<void> _saveDriveIds(Map<String, String> ids) => LocalDb.meta.put('drive_ids', jsonEncode(ids));

  Future<String?> _driveId(String key) async {
    final ids = _driveIds;
    final cached = ids[_fileId(key)];
    if (cached != null) return cached;
    final found = await store.find(_fileName(key));
    if (found != null) await _saveDriveIds(ids..[_fileId(key)] = found);
    return found;
  }

  Future<Snapshot> _download(Map<String, dynamic> head) async {
    final Uint8List sealed;
    try {
      sealed = await store.get('${head['snapshot']}');
    } on CloudError catch (e) {
      if (e.code == 'drive-missing') throw CloudError('The synced copy changed while reading it. Trying again shortly.');
      rethrow;
    }
    final json = utf8.decode(await CloudCrypto.openBytes(_key!, sealed));
    return Snapshot.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map));
  }

  Future<Uint8List> _downloadFile(String key) async {
    final id = await _driveId(key);
    if (id == null) throw CloudError('A file is missing in Google Drive. Trying again shortly.');
    return CloudCrypto.openBytes(_key!, await store.get(id));
  }

  Future<void> _deleteFile(String key) async {
    final id = await _driveId(key);
    if (id != null) await store.delete(id);
    await _saveDriveIds(_driveIds..remove(_fileId(key)));
  }

  Future<void> _deleteLegacyChunks(Map<String, dynamic> head) async {
    for (var i = 0; i < (head['chunks'] as int? ?? 0); i++) {
      await api.deleteDoc('$_root/chunks/${head['gen']}-$i');
    }
  }

  /// Sends what's new; returns the new generation and the copy actually saved
  /// (without files that failed to upload this time; they go next time).
  Future<(String, Snapshot)> _upload(Snapshot merged, Map<String, dynamic>? head, Map<String, int> remoteFiles) async {
    // 1. files the Drive copy doesn't have yet
    final ids = _driveIds;
    final files = {...merged.files};
    final todo = [for (final f in merged.files.keys) if (!remoteFiles.containsKey(f)) f];
    failedUploads = 0;
    for (var i = 0; i < todo.length; i++) {
      final f = todo[i];
      _step('Uploading files ${i + 1} of ${todo.length}');
      final bytes = await LocalDb.files.get(f);
      if (bytes == null) {
        files.remove(f);
        continue;
      }
      try {
        ids[_fileId(f)] = await store.put(_fileName(f), await CloudCrypto.sealBytes(_key!, bytes));
      } on CloudError catch (e) {
        if (e.code == 'drive-reconnect' || e.code == 'drive-account' || e.code == 'drive-full' || e.code == 'drive-disabled') rethrow;
        _log('File not sent yet: ${e.message}');
        files.remove(f);
        failedUploads++;
        continue;
      }
      await _saveDriveIds(ids);
    }
    merged = Snapshot(tables: merged.tables, settings: merged.settings, files: files);
    // 2. the snapshot, as a new file so readers never see half of it
    _step('Uploading your records');
    final gen = base64Url.encode(CloudCrypto.randomBytes(6)).replaceAll('=', '');
    final snapshotId = await store.put(
      'reckip-vault-sync-$gen.bin',
      await CloudCrypto.sealBytes(_key!, utf8.encode(jsonEncode(merged.toJson()))),
    );
    _step('Updating the account');
    // 3. point the account at it (keeping the account's current PIN wrap)
    final priv = _m('share_priv');
    await api.setDoc(_root, {
      ...?head,
      if (username != null) 'username': username,
      if (_m('share_pub') != null) 'sharePub': _m('share_pub'),
      if (priv != null) 'sharePriv': await CloudCrypto.seal(_key!, base64Decode(priv)),
      'v': 2,
      'storage': 'drive',
      'gen': gen,
      'snapshot': snapshotId,
      'driveAccount': _m('drive_account') ?? '',
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'device': _deviceId(),
      'salt': head?['salt'] ?? _m('cloud_salt'),
      'wrapped': head?['wrapped'] ?? _m('cloud_wrapped'),
      'pinLength': head?['pinLength'] ?? Settings.instance.pinLength,
    });
    // 4. tidy up the previous snapshot and files no longer used
    if (head != null) {
      if (head['storage'] == 'drive' && head['snapshot'] != null) {
        try {
          await store.delete('${head['snapshot']}');
        } catch (_) {}
      } else {
        await _deleteLegacyChunks(head);
      }
    }
    for (final f in remoteFiles.keys) {
      if (!merged.files.containsKey(f)) await _deleteFile(f);
    }
    return (gen, merged);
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
