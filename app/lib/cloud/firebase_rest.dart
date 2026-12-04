import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cloud_config.dart';

class CloudUser {
  const CloudUser({required this.uid, required this.email, this.name, this.provider = 'password', required this.refreshToken});
  final String uid;
  final String email;
  final String? name;
  final String provider; // 'password' | 'google.com'
  final String refreshToken;
}

class CloudError implements Exception {
  CloudError(this.message, {this.code = ''});
  final String message;
  final String code;
  @override
  String toString() => message;
}

/// What the sync engine needs from the cloud. [FirebaseRest] is the real one;
/// tests use an in-memory stand-in.
abstract class CloudApi {
  Future<CloudUser> signUp(String email, String password);
  Future<CloudUser> signIn(String email, String password);
  Future<CloudUser> signInWithGoogle(String accessToken);
  Future<void> resetPassword(String email);

  /// Deletes the signed-in sign-in account itself.
  Future<void> deleteAccount();

  /// Signs back in from a saved refresh token.
  Future<CloudUser> resume(CloudUser saved);
  void signOut();

  /// Documents are flat maps of String / int / bool values.
  Future<Map<String, dynamic>?> getDoc(String path);
  Future<void> setDoc(String path, Map<String, dynamic> fields);
  Future<void> deleteDoc(String path);

  /// Creates `collection/id` only if it doesn't exist yet. False if taken.
  Future<bool> createDoc(String collection, String id, Map<String, dynamic> fields);

  /// All documents directly in [collection] (e.g. users/{uid}/devices): (id, fields).
  Future<List<(String, Map<String, dynamic>)>> listDocs(String collection);

  /// Documents in [collection] whose array [field] contains [value]: (id, fields).
  Future<List<(String, Map<String, dynamic>)>> whereArrayContains(String collection, String field, String value);
}

/// Firebase Authentication and Firestore over their REST APIs, so the same
/// code runs on Android, iPhone and the web with no native setup files.
class FirebaseRest implements CloudApi {
  FirebaseRest({http.Client? client}) : _http = client ?? TimeoutClient(http.Client());
  final http.Client _http;

  String? _idToken;
  DateTime _expires = DateTime(0);
  CloudUser? _user;

  static const _auth = 'https://identitytoolkit.googleapis.com/v1/accounts';
  String get _key => CloudConfig.apiKey;
  String get _docs =>
      'https://firestore.googleapis.com/v1/projects/${CloudConfig.projectId}/databases/(default)/documents';

  // ------------------------------------------------------------------ auth
  Future<Map<String, dynamic>> _post(String url, Map<String, dynamic> body) async {
    final http.Response r;
    try {
      r = await _http.post(Uri.parse(url), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body));
    } catch (_) {
      throw CloudError("Can't reach the server. Check your internet connection.", code: 'offline');
    }
    final m = r.body.isEmpty ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    if (r.statusCode >= 400) throw _authError('${(m['error'] as Map?)?['message'] ?? r.statusCode}');
    return m;
  }

  static CloudError _authError(String code) {
    final c = code.split(' ').first.split(':').first;
    const map = {
      'EMAIL_EXISTS': 'An account with this email already exists. Sign in instead.',
      'INVALID_LOGIN_CREDENTIALS': 'Email or password is not right.',
      'INVALID_PASSWORD': 'Email or password is not right.',
      'EMAIL_NOT_FOUND': 'No account with that email. Create one instead.',
      'INVALID_EMAIL': "That email doesn't look right.",
      'MISSING_PASSWORD': 'Enter your password.',
      'WEAK_PASSWORD': 'Password must be at least 6 characters.',
      'TOO_MANY_ATTEMPTS_TRY_LATER': 'Too many attempts. Wait a minute and try again.',
      'OPERATION_NOT_ALLOWED': 'This sign-in method is not turned on in Firebase yet.',
      'USER_DISABLED': 'This account has been turned off.',
      'TOKEN_EXPIRED': 'Please sign in again.',
      'INVALID_REFRESH_TOKEN': 'Please sign in again.',
      'USER_NOT_FOUND': 'Please sign in again.',
      'API_KEY_INVALID': 'The cloud settings in this build are not right (API key).',
      'CREDENTIAL_TOO_OLD_LOGIN_AGAIN': 'For your safety, sign out, sign in again, then try once more.',
    };
    return CloudError(map[c] ?? 'Sign-in failed ($c).', code: c);
  }

  CloudUser _session(Map<String, dynamic> m, {String provider = 'password'}) {
    _idToken = m['idToken'] as String;
    _expires = DateTime.now().add(Duration(seconds: int.tryParse('${m['expiresIn']}') ?? 3600) - const Duration(minutes: 2));
    return _user = CloudUser(
      uid: m['localId'] as String,
      email: (m['email'] as String?) ?? '',
      name: m['displayName'] as String?,
      provider: provider,
      refreshToken: m['refreshToken'] as String,
    );
  }

  @override
  Future<CloudUser> signUp(String email, String password) async =>
      _session(await _post('$_auth:signUp?key=$_key', {'email': email, 'password': password, 'returnSecureToken': true}));

  @override
  Future<CloudUser> signIn(String email, String password) async => _session(
      await _post('$_auth:signInWithPassword?key=$_key', {'email': email, 'password': password, 'returnSecureToken': true}));

  @override
  Future<CloudUser> signInWithGoogle(String accessToken) async => _session(
        await _post('$_auth:signInWithIdp?key=$_key', {
          'postBody': 'access_token=$accessToken&providerId=google.com',
          'requestUri': 'http://localhost',
          'returnSecureToken': true,
          'returnIdpCredential': true,
        }),
        provider: 'google.com',
      );

  @override
  Future<void> resetPassword(String email) => _post('$_auth:sendOobCode?key=$_key', {'requestType': 'PASSWORD_RESET', 'email': email});

  @override
  Future<void> deleteAccount() async {
    final t = await _token();
    await _post('$_auth:delete?key=$_key', {'idToken': t});
  }

  @override
  Future<CloudUser> resume(CloudUser saved) async {
    _user = saved;
    _expires = DateTime(0);
    await _token();
    return _user!;
  }

  Future<String> _token() async {
    final u = _user;
    if (u == null) throw CloudError('Not signed in.', code: 'signed-out');
    if (_idToken != null && DateTime.now().isBefore(_expires)) return _idToken!;
    final http.Response r;
    try {
      r = await _http.post(
        Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_key'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(u.refreshToken)}',
      );
    } catch (_) {
      throw CloudError("Can't reach the server. Check your internet connection.", code: 'offline');
    }
    final m = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    if (r.statusCode >= 400) throw _authError('${(m['error'] as Map?)?['message'] ?? r.statusCode}');
    _idToken = m['id_token'] as String;
    _expires = DateTime.now().add(Duration(seconds: int.tryParse('${m['expires_in']}') ?? 3600) - const Duration(minutes: 2));
    _user = CloudUser(uid: u.uid, email: u.email, name: u.name, provider: u.provider, refreshToken: m['refresh_token'] as String);
    return _idToken!;
  }

  /// The current refresh token (it can change when refreshed).
  CloudUser? get user => _user;

  @override
  void signOut() {
    _user = null;
    _idToken = null;
  }

  // ------------------------------------------------------------- firestore
  Future<http.Response> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final t = await _token();
    final uri = Uri.parse('$_docs/$path');
    final headers = {'Authorization': 'Bearer $t', 'Content-Type': 'application/json'};
    try {
      return switch (method) {
        'GET' => await _http.get(uri, headers: headers),
        'DELETE' => await _http.delete(uri, headers: headers),
        'POST' => await _http.post(uri, headers: headers, body: jsonEncode(body)),
        _ => await _http.patch(uri, headers: headers, body: jsonEncode(body)),
      };
    } catch (_) {
      throw CloudError("Can't reach the cloud. Check your internet connection.", code: 'offline');
    }
  }

  static bool _noDatabase(String text) => text.contains('does not exist for project') || text.contains('database (default) does not exist');

  static CloudError _dbError(http.Response r) {
    var status = '', message = '';
    try {
      final e = (jsonDecode(r.body) as Map)['error'] as Map;
      status = '${e['status']}';
      message = '${e['message']}';
    } catch (_) {}
    if (_noDatabase(message)) {
      return CloudError('The cloud database is not created yet (Firebase → Firestore Database → Create database).', code: 'no-database');
    }
    if (status == 'PERMISSION_DENIED') {
      return CloudError('The cloud refused access. Check the Firestore rules (see README).', code: 'permission-denied');
    }
    return CloudError('Cloud error (${r.statusCode}${status.isEmpty ? '' : ' $status'}).', code: status);
  }

  @override
  Future<Map<String, dynamic>?> getDoc(String path) async {
    final r = await _send('GET', path);
    // A missing document is normal (e.g. a new account). Only "the database
    // (default) does not exist" means Firestore isn't set up.
    if (r.statusCode == 404 && !_noDatabase(r.body)) return null;
    if (r.statusCode >= 400) throw _dbError(r);
    final fields = Map<String, dynamic>.from(((jsonDecode(r.body) as Map)['fields'] as Map?) ?? const {});
    return {for (final f in fields.entries) f.key: _decode(f.value as Map)};
  }

  @override
  Future<void> setDoc(String path, Map<String, dynamic> fields) async {
    final r = await _send('PATCH', path, {
      'fields': {for (final f in fields.entries) f.key: _encode(f.value)},
    });
    if (r.statusCode >= 400) throw _dbError(r);
  }

  @override
  Future<void> deleteDoc(String path) async {
    final r = await _send('DELETE', path);
    if (r.statusCode >= 400 && r.statusCode != 404) throw _dbError(r);
  }

  @override
  Future<bool> createDoc(String collection, String id, Map<String, dynamic> fields) async {
    final r = await _send('POST', '$collection?documentId=${Uri.encodeQueryComponent(id)}', {
      'fields': {for (final f in fields.entries) f.key: _encode(f.value)},
    });
    if (r.statusCode == 409) return false;
    if (r.statusCode >= 400) throw _dbError(r);
    return true;
  }

  @override
  Future<List<(String, Map<String, dynamic>)>> listDocs(String collection) async {
    final r = await _send('GET', '$collection?pageSize=300');
    if (r.statusCode >= 400) throw _dbError(r);
    final docs = ((jsonDecode(r.body) as Map)['documents'] as List?) ?? const [];
    return [
      for (final d in docs.cast<Map>())
        (
          '${d['name']}'.split('/').last,
          {for (final f in Map<String, dynamic>.from((d['fields'] as Map?) ?? const {}).entries) f.key: _decode(f.value as Map)},
        ),
    ];
  }

  @override
  Future<List<(String, Map<String, dynamic>)>> whereArrayContains(String collection, String field, String value) async {
    final t = await _token();
    final http.Response r;
    try {
      r = await _http.post(Uri.parse('$_docs:runQuery'),
          headers: {'Authorization': 'Bearer $t', 'Content-Type': 'application/json'},
          body: jsonEncode({
            'structuredQuery': {
              'from': [
                {'collectionId': collection}
              ],
              'where': {
                'fieldFilter': {
                  'field': {'fieldPath': field},
                  'op': 'ARRAY_CONTAINS',
                  'value': {'stringValue': value},
                },
              },
            },
          }));
    } catch (_) {
      throw CloudError("Can't reach the cloud. Check your internet connection.", code: 'offline');
    }
    if (r.statusCode >= 400) throw _dbError(r);
    final out = <(String, Map<String, dynamic>)>[];
    for (final item in (jsonDecode(r.body) as List).cast<Map>()) {
      final doc = item['document'] as Map?;
      if (doc == null) continue;
      final name = '${doc['name']}';
      final fields = Map<String, dynamic>.from((doc['fields'] as Map?) ?? const {});
      out.add((name.split('/').last, {for (final f in fields.entries) f.key: _decode(f.value as Map)}));
    }
    return out;
  }

  static Map<String, dynamic> _encode(Object? v) => switch (v) {
        null => {'nullValue': null},
        List l => {
            'arrayValue': {'values': [for (final x in l) _encode(x)]}
          },
        Map m => {
            'mapValue': {
              'fields': {for (final e in m.entries) '${e.key}': _encode(e.value)}
            }
          },
        bool b => {'booleanValue': b},
        int i => {'integerValue': '$i'},
        double d => {'doubleValue': d},
        _ => {'stringValue': '$v'},
      };

  static Object? _decode(Map v) {
    if (v.containsKey('stringValue')) return v['stringValue'];
    if (v.containsKey('integerValue')) return int.parse('${v['integerValue']}');
    if (v.containsKey('booleanValue')) return v['booleanValue'];
    if (v.containsKey('doubleValue')) return (v['doubleValue'] as num).toDouble();
    if (v.containsKey('arrayValue')) {
      return [for (final x in (((v['arrayValue'] as Map)['values'] as List?) ?? const [])) _decode(x as Map)];
    }
    if (v.containsKey('mapValue')) {
      final f = Map<String, dynamic>.from(((v['mapValue'] as Map)['fields'] as Map?) ?? const {});
      return {for (final e in f.entries) e.key: _decode(e.value as Map)};
    }
    return null;
  }
}

/// Never wait forever on the network: a request with no answer fails after [limit].
class TimeoutClient extends http.BaseClient {
  TimeoutClient(this._inner, {this.limit = const Duration(seconds: 45)});
  final http.Client _inner;
  final Duration limit;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(request).timeout(limit);

  @override
  void close() => _inner.close();
}
