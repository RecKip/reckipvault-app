import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:reckip/cloud/cloud_sync.dart';
import 'package:reckip/cloud/drive_api.dart';
import 'package:reckip/cloud/firebase_rest.dart';
import 'package:reckip/cloud/merge.dart';
import 'package:reckip/core/settings.dart';
import 'package:reckip/data/local_db.dart';
import 'package:reckip/data/repositories.dart';
import 'package:reckip/models/models.dart';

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
  Future<CloudUser> resume(CloudUser saved) async => saved;
  @override
  void signOut() {}
  @override
  Future<Map<String, dynamic>?> getDoc(String path) async => docs[path] == null ? null : Map.of(docs[path]!);
  @override
  Future<void> setDoc(String path, Map<String, dynamic> fields) async => docs[path] = Map.of(fields);
  @override
  Future<void> deleteDoc(String path) async => docs.remove(path);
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

  @override
  Future<String> put(String name, Uint8List bytes) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('merge', () {
    Map<String, dynamic> row(String id, String title, String at) => {'id': id, 'title': title, 'updated_at': at};
    Snapshot snap(List<Map<String, dynamic>> rows, {Map<String, int> files = const {}}) =>
        Snapshot(tables: {'records': {for (final r in rows) r['id'] as String: r}}, settings: {}, files: Map.of(files));

    test('one-sided edits and deletions win; newer edit wins a conflict; edit beats delete', () {
      final base = snap([row('a', 'A', '1'), row('b', 'B', '1'), row('c', 'C', '1'), row('d', 'D', '1')], files: {'f1': 3}).fingerprint();
      final local = snap([row('a', 'A local', '2'), row('c', 'C old edit', '2'), row('d', 'D', '1'), row('n', 'New here', '2')],
          files: {'f1': 3, 'f2': 4});
      final remote = snap([row('a', 'A', '1'), row('b', 'B remote', '3'), row('c', 'C newer edit', '3')], files: {'f3': 5});
      final m = mergeSnapshots(local, remote, base);
      final t = m.tables['records']!;
      expect(t['a']!['title'], 'A local', reason: 'changed only here');
      expect(t['b']!['title'], 'B remote', reason: 'deleted here, edited there: the edit wins');
      expect(t['c']!['title'], 'C newer edit', reason: 'both edited: newer wins');
      expect(t.containsKey('d'), isFalse, reason: 'deleted there, untouched here');
      expect(t['n']!['title'], 'New here');
      expect(m.files.keys.toSet(), {'f2', 'f3'}, reason: 'f1 deleted there; f2 and f3 new on each side');
    });
  });

  group('two devices, one account', () {
    late Directory a, b;
    final cloud = CloudSync.instance;
    final fake = FakeCloud();
    final drive = FakeDrive();

    Future<void> useDevice(Directory d) async {
      cloud.forgetInMemory();
      drive.connected = false; // a new device hasn't connected Drive yet
      await Hive.close();
      await LocalDb.openAt(d.path);
      Settings.instance.reload();
    }

    setUpAll(() async {
      a = await Directory.systemTemp.createTemp('reckip_a');
      b = await Directory.systemTemp.createTemp('reckip_b');
      cloud
        ..api = fake
        ..store = drive
        ..forceConfigured = true
        ..autoSync = false;
    });

    tearDownAll(() async {
      cloud.forgetInMemory();
      await Hive.close();
      await a.delete(recursive: true);
      await b.delete(recursive: true);
    });

    test('sign up, sync, second device, deletions, PIN change', () async {
      // ---- device A: has data, turns on sync
      await useDevice(a);
      await Settings.instance.setPin('1234');
      await Settings.instance.setUser(name: 'Alex Morgan');
      final meA = await ProfilesRepository.ensureMe('Alex Morgan');
      final passport = await RecordsRepository().create(VaultRecord.editable(
          profileId: meA, categoryId: 'identity', title: 'Passport', fields: const {'number': 'AB1234567'}));
      await AttachmentsRepository().upload(record: passport, fileName: 'scan.pdf', bytes: Uint8List.fromList([7, 7, 7]));

      await cloud.start();
      expect(cloud.status, CloudStatus.signedOut);
      await cloud.signInWithEmail('alex@example.com', 'secret1', create: true);
      expect(cloud.status, CloudStatus.needsPin);
      expect(cloud.remoteExists, isFalse);
      expect(await cloud.connect('9999'), isFalse, reason: 'must be this device\'s PIN');
      expect(await cloud.connect('1234'), isTrue);
      expect(cloud.status, CloudStatus.needsDrive, reason: 'data lives in the user\'s Google Drive');
      await cloud.connectDrive();
      expect(cloud.status, CloudStatus.synced, reason: cloud.error);

      expect(fake.docs.keys.toList(), ['users/uid-1'], reason: 'Firestore only keeps a pointer');
      expect(fake.docs['users/uid-1']!['driveAccount'], 'alex@gmail.com');
      expect(drive.named('reckip-sync-').length, 1);
      expect(drive.named('reckip-file-').length, 1);
      final everything = jsonEncode(fake.docs) + drive.files.values.map((f) => latin1.decode(f.$2)).join();
      expect(everything.contains('Passport'), isFalse, reason: 'only encrypted data leaves the device');
      expect(everything.contains('AB1234567'), isFalse);

      // ---- device B: its own PIN and a person, then signs in to the same account
      await useDevice(b);
      await Settings.instance.setPin('5555');
      await ProfilesRepository.ensureMe('Me');
      final sam = await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan'));
      await RecordsRepository().create(VaultRecord.editable(profileId: sam.id, categoryId: 'education', title: 'Library card', fields: const {}));

      await cloud.start();
      await cloud.signInWithEmail('alex@example.com', 'secret1');
      expect(cloud.remoteExists, isTrue);
      expect(await cloud.connect('5555'), isFalse, reason: 'needs the account\'s PIN');
      expect(await cloud.connect('1234'), isTrue);
      expect(cloud.status, CloudStatus.needsDrive);
      expect(cloud.driveAccountHint, 'alex@gmail.com');
      drive.email = 'someone-else@gmail.com';
      await expectLater(cloud.connectDrive(), throwsA(isA<CloudError>()), reason: 'must be the same Google account');
      drive.email = 'alex@gmail.com';
      await cloud.connectDrive();
      expect(Settings.instance.checkPin('1234'), isTrue, reason: 'the account PIN becomes this device\'s PIN');

      final titles = (await RecordsRepository().all()).map((r) => r.title).toSet();
      expect(titles, {'Passport', 'Library card'});
      final people = (await ProfilesRepository().list()).map((p) => p.fullName).toSet();
      expect(people, {'Alex Morgan', 'Sam Morgan'}, reason: 'the empty "Me" from this device is dropped');
      expect(ProfilesRepository.meId, meA);
      expect(Settings.instance.userName, 'Alex Morgan');
      final att = (await AttachmentsRepository().forRecord(passport.id)).single;
      expect(await AttachmentsRepository().bytes(att.storagePath), [7, 7, 7], reason: 'files come down too');

      // B deletes the passport (and its file)
      await RecordsRepository().delete(passport.id);
      await cloud.syncNow();
      expect(cloud.status, CloudStatus.synced, reason: cloud.error);

      // ---- back on A: picks up B's changes
      await useDevice(a);
      await cloud.start();
      await cloud.syncNow();
      expect(cloud.status, CloudStatus.synced, reason: cloud.error);
      expect((await RecordsRepository().all()).map((r) => r.title).toSet(), {'Library card'});
      expect(LocalDb.files.length, 0, reason: 'the deleted record\'s file is gone here too');
      expect(drive.named('reckip-file-'), isEmpty, reason: 'and from Google Drive');
      expect(drive.named('reckip-sync-').length, 1, reason: 'old snapshots are tidied up');

      // A changes the PIN; B is asked once and adopts it
      await Settings.instance.setPin('2468');
      await cloud.pinChanged('2468');
      await useDevice(b);
      await cloud.start();
      await cloud.syncNow();
      expect(cloud.pinChangedElsewhere, isTrue);
      expect(await cloud.adoptAccountPin('1111'), isFalse);
      expect(await cloud.adoptAccountPin('2468'), isTrue);
      expect(Settings.instance.checkPin('2468'), isTrue);

      // sign out keeps data; deleting the cloud copy empties the cloud
      await cloud.deleteCloudCopy();
      expect(cloud.status, CloudStatus.signedOut);
      expect(fake.docs, isEmpty);
      expect(drive.files, isEmpty);
      expect((await RecordsRepository().all()).length, 1);
    });
  });
}
