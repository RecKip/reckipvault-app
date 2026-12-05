import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:reckip_vault/cloud/firebase_rest.dart';

/// Firestore's real replies, so the app reads them the right way.
void main() {
  const user = CloudUser(uid: 'u1', email: 'a@example.com', refreshToken: 'r');

  FirebaseRest withReply(int status, String body) => FirebaseRest(
        client: MockClient((req) async {
          if (req.url.host == 'securetoken.googleapis.com') {
            return http.Response(jsonEncode({'id_token': 't', 'refresh_token': 'r', 'expires_in': '3600'}), 200);
          }
          return http.Response(body, status);
        }),
      );

  test('a missing document (new account) is "nothing yet", not an error', () async {
    final api = withReply(404, jsonEncode({
      'error': {
        'code': 404,
        'message': 'Document "projects/reckip-vault-prod/databases/(default)/documents/users/u1" not found.',
        'status': 'NOT_FOUND',
      }
    }));
    await api.resume(user);
    expect(await api.getDoc('users/u1'), isNull);
  });

  test('a project without a database says so', () async {
    final api = withReply(404, jsonEncode({
      'error': {'code': 404, 'message': 'The database (default) does not exist for project reckip-vault-prod', 'status': 'NOT_FOUND'}
    }));
    await api.resume(user);
    await expectLater(api.getDoc('users/u1'), throwsA(isA<CloudError>().having((e) => e.code, 'code', 'no-database')));
  });

  test('reads lists and maps back', () async {
    final api = withReply(200, jsonEncode({
      'name': 'projects/p/databases/(default)/documents/shares/s1',
      'fields': {
        'readers': {
          'arrayValue': {
            'values': [
              {'stringValue': 'a'},
              {'stringValue': 'b'}
            ]
          }
        },
        'editors': {'arrayValue': {}},
        'chunks': {'integerValue': '2'},
        'meta': {
          'mapValue': {
            'fields': {'x': {'booleanValue': true}}
          }
        },
      }
    }));
    await api.resume(user);
    final d = await api.getDoc('shares/s1');
    expect(d!['readers'], ['a', 'b']);
    expect(d['editors'], isEmpty);
    expect(d['chunks'], 2);
    expect(d['meta'], {'x': true});
  });
}
