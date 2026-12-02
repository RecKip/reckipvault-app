import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

import '../core/settings.dart';
import '../data/backup.dart';
import 'cloud_crypto.dart';
import 'cloud_sync.dart';
import 'firebase_rest.dart';
import 'google_auth.dart';

class DriveFile {
  DriveFile(this.id, this.name, this.created, this.size);
  final String id;
  final String name;
  final DateTime created;
  final int size;
}

/// Encrypted backups in the hidden RecKip folder of your Google Drive.
/// Each file holds the backup encrypted with your account's key, plus that
/// key wrapped with your PIN, so it can be restored on any device.
class DriveBackups {
  static const scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const prefix = 'reckip-backup-';
  static const keep = 10;
  static String? _token;
  static DateTime _tokenUntil = DateTime(0);

  static Future<String> _auth() async {
    if (_token != null && DateTime.now().isBefore(_tokenUntil)) return _token!;
    _token = await GoogleAuth.accessToken(scopes: const [scope]);
    _tokenUntil = DateTime.now().add(const Duration(minutes: 50));
    return _token!;
  }

  static Future<http.Response> _call(String method, String path, {Map<String, String>? headers, List<int>? body}) async {
    final req = http.Request(method, Uri.parse('https://www.googleapis.com$path'))
      ..headers.addAll({'Authorization': 'Bearer ${await _auth()}', ...?headers});
    if (body != null) req.bodyBytes = body;
    final http.Response r;
    try {
      r = await http.Response.fromStream(await req.send());
    } catch (_) {
      throw CloudError("Can't reach Google Drive. Check your internet connection.");
    }
    if (r.statusCode == 401) _token = null;
    if (r.statusCode >= 400) {
      throw CloudError(r.statusCode == 403
          ? 'Google Drive refused access. Make sure the Google Drive API is turned on for the RecKip project.'
          : 'Google Drive error (${r.statusCode}).');
    }
    return r;
  }

  static Future<List<DriveFile>> list() async {
    final q = Uri.encodeQueryComponent("name contains '$prefix' and trashed = false");
    final r = await _call('GET',
        '/drive/v3/files?spaces=appDataFolder&q=$q&orderBy=createdTime%20desc&pageSize=50&fields=files(id,name,createdTime,size)');
    final files = ((jsonDecode(r.body) as Map)['files'] as List? ?? const []).cast<Map>();
    return [
      for (final f in files)
        if ('${f['name']}'.startsWith(prefix))
          DriveFile('${f['id']}', '${f['name']}', DateTime.parse('${f['createdTime']}').toLocal(), int.tryParse('${f['size']}') ?? 0),
    ];
  }

  static Future<DriveFile> backUp() async {
    final k = CloudSync.instance.backupKey;
    if (k == null) throw CloudError('Turn on sync first: backups are encrypted with your account key.');
    final (key, salt, wrapped) = k;
    final plain = await Backup.export();
    final body = utf8.encode(jsonEncode({
      'format': 'reckip-drive-backup',
      'v': 1,
      'salt': salt,
      'wrapped': wrapped,
      'pinLength': Settings.instance.pinLength,
      'data': await CloudCrypto.seal(key, plain),
    }));
    final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '').replaceAll('T', '-');
    final meta = jsonEncode({'name': '$prefix$stamp.json', 'parents': ['appDataFolder'], 'mimeType': 'application/json'});
    const boundary = 'reckip-boundary-7a1f';
    final multipart = <int>[
      ...utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n--$boundary\r\nContent-Type: application/json\r\n\r\n'),
      ...body,
      ...utf8.encode('\r\n--$boundary--'),
    ];
    final r = await _call('POST', '/upload/drive/v3/files?uploadType=multipart&fields=id,name,createdTime,size',
        headers: {'Content-Type': 'multipart/related; boundary=$boundary'}, body: multipart);
    final f = jsonDecode(r.body) as Map;
    // keep the newest few
    final all = await list();
    for (final old in all.skip(keep)) {
      try {
        await _call('DELETE', '/drive/v3/files/${old.id}');
      } catch (_) {}
    }
    return DriveFile('${f['id']}', '${f['name']}', DateTime.now(), int.tryParse('${f['size']}') ?? body.length);
  }

  /// Downloads and decrypts a backup. [pin] is needed only when the backup was
  /// made with another account key (e.g. before the cloud copy was reset).
  /// Throws [WrongBackupPin] when a PIN is needed or wrong.
  static Future<Map<String, dynamic>> download(String id, {String? pin}) async {
    final r = await _call('GET', '/drive/v3/files/$id?alt=media');
    final doc = Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)) as Map);
    if (doc['format'] != 'reckip-drive-backup') throw CloudError('This is not a RecKip backup.');
    Uint8List? plain;
    final k = CloudSync.instance.backupKey;
    if (k != null) {
      try {
        plain = await CloudCrypto.open(k.$1, '${doc['data']}');
      } on SecretBoxAuthenticationError {
        plain = null;
      }
    }
    if (plain == null) {
      final len = (doc['pinLength'] as num?)?.toInt() ?? 4;
      if (pin == null) throw WrongBackupPin(needed: true, length: len);
      final key = await CloudCrypto.unwrap('${doc['salt']}', '${doc['wrapped']}', pin);
      if (key == null) throw WrongBackupPin(needed: false, length: len);
      plain = await CloudCrypto.open(key, '${doc['data']}');
    }
    return Backup.read(plain);
  }
}

class WrongBackupPin implements Exception {
  WrongBackupPin({required this.needed, required this.length});
  final bool needed;
  final int length;
}
