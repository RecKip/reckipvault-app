import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'firebase_rest.dart';
import 'google_auth.dart';

/// Where synced data lives: files in a private app folder.
/// [DriveStore] is the real one (the user's own Google Drive); tests use an
/// in-memory stand-in.
abstract class BlobStore {
  /// Asks to connect (may show Google's sign-in). Returns the Google account email.
  Future<String> connect();

  /// Returns the connected Google account email without showing anything;
  /// throws `drive-reconnect` when the user needs to connect again.
  Future<String> account();

  /// Stores a new file; returns its id.
  Future<String> put(String name, Uint8List bytes);
  Future<Uint8List> get(String id);
  Future<String?> find(String name);
  Future<void> delete(String id);
}

/// Google Drive REST calls with the app-folder permission.
class DriveApi {
  static const scope = GoogleAuth.driveScope;
  static String? _token;
  static DateTime _until = DateTime(0);

  static Future<String> token({bool interactive = false}) async {
    if (_token != null && DateTime.now().isBefore(_until)) return _token!;
    _token = await GoogleAuth.accessToken(scopes: const [scope], interactive: interactive);
    _until = DateTime.now().add(const Duration(minutes: 50));
    return _token!;
  }

  static void forget() => _token = null;

  static Future<http.Response> call(String method, String url,
      {Map<String, String>? headers, List<int>? body, bool interactive = false, bool retried = false}) async {
    final t = await token(interactive: interactive);
    final req = http.Request(method, Uri.parse(url.startsWith('http') ? url : 'https://www.googleapis.com$url'))
      ..headers.addAll({'Authorization': 'Bearer $t', ...?headers});
    if (body != null) req.bodyBytes = body;
    final http.Response r;
    // Big uploads get longer; nothing waits forever.
    final limit = Duration(seconds: 60 + (body?.length ?? 0) ~/ (50 * 1024));
    try {
      r = await http.Response.fromStream(await req.send().timeout(limit)).timeout(limit);
    } on TimeoutException {
      throw CloudError('Google Drive is not responding. RecKip Vault will try again shortly.', code: 'offline');
    } catch (_) {
      throw CloudError("Can't reach Google Drive. Check your internet connection.", code: 'offline');
    }
    if (r.statusCode == 401) {
      _token = null;
      await GoogleAuth.clearCache();
      if (!retried) return call(method, url, headers: headers, body: body, interactive: interactive, retried: true);
      throw CloudError('Reconnect Google Drive to keep syncing.', code: 'drive-reconnect');
    }
    if (r.statusCode == 404) throw CloudError('A file is missing in Google Drive.', code: 'drive-missing');
    if (r.statusCode >= 400) {
      final b = r.body;
      var reason = '';
      try {
        reason = '${((jsonDecode(b) as Map)['error'] as Map)['message']}';
      } catch (_) {}
      if (b.contains('accessNotConfigured') || b.contains('SERVICE_DISABLED') || b.contains('has not been used in project')) {
        throw CloudError('Google Drive is not turned on for RecKip Vault yet. Please try again in a few minutes.', code: 'drive-disabled');
      }
      if (b.contains('storageQuotaExceeded')) throw CloudError('Your Google Drive is full.', code: 'drive-full');
      // The token is missing the Drive permission (e.g. cached from before it was allowed).
      final scopeProblem = b.contains('insufficient') || b.contains('SCOPE_INSUFFICIENT') || reason.contains('scopes') || reason.contains('spaces');
      if (scopeProblem) {
        _token = null;
        await GoogleAuth.clearCache();
        if (!retried) return call(method, url, headers: headers, body: body, interactive: interactive, retried: true);
        throw CloudError('Allow RecKip Vault to use its Google Drive folder to keep syncing.', code: 'drive-reconnect');
      }
      throw CloudError(reason.isEmpty ? 'Google Drive error (${r.statusCode}).' : 'Google Drive: $reason');
    }
    return r;
  }

  /// Uploads a file to the app folder; returns its id.
  static Future<String> upload(String name, List<int> bytes, {String mime = 'application/octet-stream', bool interactive = false}) async {
    final meta = jsonEncode({'name': name, 'parents': ['appDataFolder'], 'mimeType': mime});
    if (bytes.length <= 4 * 1024 * 1024) {
      const boundary = 'reckip-vault-boundary-7a1f';
      final body = <int>[
        ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n--$boundary\r\nContent-Type: $mime\r\n\r\n'),
        ...bytes,
        ...utf8.encode('\r\n--$boundary--'),
      ];
      final r = await call('POST', '/upload/drive/v3/files?uploadType=multipart&fields=id',
          headers: {'Content-Type': 'multipart/related; boundary=$boundary'}, body: body, interactive: interactive);
      return '${(jsonDecode(r.body) as Map)['id']}';
    }
    // Larger files: resumable upload in one go.
    final start = await call('POST', '/upload/drive/v3/files?uploadType=resumable&fields=id',
        headers: {'Content-Type': 'application/json; charset=UTF-8', 'X-Upload-Content-Type': mime}, body: utf8.encode(meta),
        interactive: interactive);
    final location = start.headers['location'];
    if (location == null) throw CloudError('Google Drive did not accept the upload.');
    final r = await call('PUT', location, headers: {'Content-Type': mime}, body: bytes, interactive: interactive);
    return '${(jsonDecode(r.body) as Map)['id']}';
  }
}

class DriveStore implements BlobStore {
  Future<String> _email({bool interactive = false}) async {
    final r = await DriveApi.call('GET', '/drive/v3/about?fields=user(emailAddress)', interactive: interactive);
    return '${((jsonDecode(r.body) as Map)['user'] as Map)['emailAddress']}';
  }

  @override
  Future<String> connect() async {
    DriveApi.forget();
    await DriveApi.token(interactive: true);
    return _email(interactive: true);
  }

  @override
  Future<String> account() => _email();

  @override
  Future<String> put(String name, Uint8List bytes) => DriveApi.upload(name, bytes);

  @override
  Future<Uint8List> get(String id) async => (await DriveApi.call('GET', '/drive/v3/files/$id?alt=media')).bodyBytes;

  @override
  Future<String?> find(String name) async {
    final q = Uri.encodeQueryComponent("name = '$name' and trashed = false");
    final r = await DriveApi.call('GET', '/drive/v3/files?spaces=appDataFolder&q=$q&pageSize=1&fields=files(id)');
    final files = ((jsonDecode(r.body) as Map)['files'] as List? ?? const []);
    return files.isEmpty ? null : '${(files.first as Map)['id']}';
  }

  @override
  Future<void> delete(String id) async {
    try {
      await DriveApi.call('DELETE', '/drive/v3/files/$id');
    } on CloudError catch (e) {
      if (e.code != 'drive-missing') rethrow;
    }
  }
}
