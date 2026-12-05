import 'dart:typed_data';

import 'package:reckip_vault/cloud/drive_api.dart';
import 'package:reckip_vault/cloud/firebase_rest.dart';

/// In-memory stand-in for Firebase, shared by the two "devices".
class FakeCloud implements CloudApi {
  final docs = <String, Map<String, dynamic>>{};
  final _accounts = <String, (String, String)>{};

  CloudUser _user(String email) => CloudUser(uid: _accounts[email]!.$2, email: email, refreshToken: 'r-$email');

  @override
  Future<CloudUser> signUp(String email, String password) async {
    if (_accounts.containsKey(email)) throw CloudError('exists', code: 'EMAIL_EXISTS');
    _accounts[email] = (password, 'uid-${_accounts.length + 1}');
    return _user(email);
  }

  @override
  Future<CloudUser> signIn(String email, String password) async {
    if (_accounts[email]?.$1 != password) throw CloudError('Email or password is not right.', code: 'INVALID_LOGIN_CREDENTIALS');
    return _user(email);
  }

  @override
  Future<CloudUser> signInWithGoogle(String accessToken) => throw UnimplementedError();
  @override
  Future<void> resetPassword(String email) async {}
  @override
  Future<void> deleteAccount() async {}
  @override
  Future<CloudUser> resume(CloudUser saved) async => saved;
  @override
  void signOut() {}
  @override
  Future<Map<String, dynamic>?> getDoc(String path) async => docs[path] == null ? null : Map.of(docs[path]!);
  @override
  Future<void> setDoc(String path, Map<String, dynamic> fields) async => docs[path] = Map.of(fields);
  @override
  Future<void> deleteDoc(String path) async => docs.remove(path);

  @override
  Future<bool> createDoc(String collection, String id, Map<String, dynamic> fields) async {
    if (docs.containsKey('$collection/$id')) return false;
    docs['$collection/$id'] = Map.of(fields);
    return true;
  }

  @override
  Future<List<(String, Map<String, dynamic>)>> listDocs(String collection) async => [
        for (final e in docs.entries)
          if (e.key.startsWith('$collection/') && e.key.split('/').length == collection.split('/').length + 1)
            (e.key.split('/').last, Map.of(e.value)),
      ];

  @override
  Future<List<(String, Map<String, dynamic>)>> whereArrayContains(String collection, String field, String value) async => [
        for (final e in docs.entries)
          if (e.key.startsWith('$collection/') && e.key.split('/').length == 2 && ((e.value[field] as List?) ?? const []).contains(value))
            (e.key.split('/').last, Map.of(e.value)),
      ];
}

/// In-memory stand-in for the user's Google Drive app folder.
class FakeDrive implements BlobStore {
  final files = <String, (String, Uint8List)>{}; // id -> (name, bytes)
  String email = 'alex@gmail.com';
  bool connected = false;
  var _n = 0;

  @override
  Future<String> connect() async {
    connected = true;
    return email;
  }

  @override
  Future<String> account() async {
    if (!connected) throw CloudError('Reconnect Google Drive to keep syncing.', code: 'drive-reconnect');
    return email;
  }

  /// Simulates attachment uploads failing (e.g. a flaky connection).
  bool failFilePuts = false;

  @override
  Future<String> put(String name, Uint8List bytes) async {
    if (failFilePuts && name.startsWith('reckip-vault-file-')) throw CloudError("Can't reach Google Drive.", code: 'offline');
    final id = 'd${++_n}';
    files[id] = (name, Uint8List.fromList(bytes));
    return id;
  }

  @override
  Future<Uint8List> get(String id) async {
    final f = files[id];
    if (f == null) throw CloudError('A file is missing in Google Drive.', code: 'drive-missing');
    return f.$2;
  }

  @override
  Future<String?> find(String name) async => files.entries.where((e) => e.value.$1 == name).map((e) => e.key).firstOrNull;

  @override
  Future<void> delete(String id) async => files.remove(id);

  Iterable<String> named(String prefix) => files.values.map((f) => f.$1).where((n) => n.startsWith(prefix));
}

