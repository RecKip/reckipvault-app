import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:reckip_vault/cloud/cloud_sync.dart';
import 'package:reckip_vault/cloud/firebase_rest.dart';
import 'package:reckip_vault/cloud/share_sync.dart';
import 'package:reckip_vault/core/settings.dart';
import 'package:reckip_vault/data/local_db.dart';
import 'package:reckip_vault/data/repositories.dart';
import 'package:reckip_vault/models/models.dart';

import 'cloud_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory a, b;
  final cloud = CloudSync.instance;
  final fake = FakeCloud();
  final drive = FakeDrive();

  Future<void> useDevice(Directory d, String googleEmail) async {
    cloud.forgetInMemory();
    drive.connected = false;
    drive.email = googleEmail;
    await Hive.close();
    await LocalDb.openAt(d.path);
    Settings.instance.reload();
  }

  Future<void> join(String email, String pin, String username) async {
    await Settings.instance.setPin(pin);
    await ProfilesRepository.ensureMe(email.split('@').first);
    await cloud.start();
    await cloud.signInWithEmail(email, 'secret1', create: true);
    expect(await cloud.connect(pin), isTrue);
    await cloud.connectDrive();
    expect(cloud.status, CloudStatus.synced, reason: cloud.error);
    await cloud.claimUsername(username);
    expect(cloud.username, username);
  }

  Future<void> resume(Directory d, String googleEmail) async {
    await useDevice(d, googleEmail);
    drive.connected = true;
    await cloud.start();
    await cloud.syncNow();
    expect(cloud.status, CloudStatus.synced, reason: cloud.error);
    expect(cloud.shareError, isNull);
  }

  setUpAll(() async {
    a = await Directory.systemTemp.createTemp('reckip_vault_share_a');
    b = await Directory.systemTemp.createTemp('reckip_vault_share_b');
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

  test('share a profile live by username: view only, then can edit, then stop', () async {
    // ---- Alex: has Mia's profile
    await useDevice(a, 'alex@gmail.com');
    await join('alex@example.com', '123456', 'alex');
    final mia = await ProfilesRepository().create(Profile.editable(fullName: 'Mia Morgan'));
    final passport = await RecordsRepository().create(VaultRecord.editable(
        profileId: mia.id, categoryId: 'identity', title: 'Passport', fields: const {'document_type': 'Passport', 'number': 'MM7654321'}));
    await AttachmentsRepository().upload(record: passport, fileName: 'p.jpg', bytes: Uint8List.fromList([1, 2, 3]));
    await cloud.syncNow();

    // ---- Sam joins with his own account
    await useDevice(b, 'sam@gmail.com');
    await join('sam@example.com', '567800', 'sam');

    // ---- Alex shares Mia with @sam, view only, without sensitive details
    await resume(a, 'alex@gmail.com');
    await expectLater(cloud.shareProfile(mia.id, 'nobody', canEdit: false), throwsA(isA<CloudError>()));
    await cloud.shareProfile(mia.id, '@Sam', canEdit: false, hideSensitive: true);
    final out = cloud.shares.single;
    expect(out.mine, isTrue);
    expect(out.recipientName, 'sam');
    expect(out.title, 'Mia Morgan');
    final everything = jsonEncode(fake.docs);
    expect(everything.contains('Mia Morgan'), isFalse, reason: 'shares are end-to-end encrypted');
    expect(everything.contains('MM7654321'), isFalse);

    // ---- Sam sees Mia, read-only, without the passport number
    await resume(b, 'sam@gmail.com');
    final inc = cloud.shares.single;
    expect(inc.mine, isFalse);
    expect(inc.ownerName, 'alex');
    expect(ShareSync.isViewOnly(mia.id), isTrue);
    expect((await ProfilesRepository().get(mia.id)).fullName, 'Mia Morgan');
    final copy = await RecordsRepository().get(passport.id);
    expect(copy.fields['document_type'], 'Passport');
    expect(copy.fields.containsKey('number'), isFalse, reason: 'sensitive details hidden');
    final att = (await AttachmentsRepository().forRecord(passport.id)).single;
    expect(await AttachmentsRepository().bytes(att.storagePath), [1, 2, 3], reason: 'files come too');

    // ---- Alex changes the record; Sam gets it
    await resume(a, 'alex@gmail.com');
    await RecordsRepository().update(passport.id, {'title': 'Passport (renewed)'});
    await cloud.syncNow();
    expect((await RecordsRepository().get(passport.id)).fields['number'], 'MM7654321', reason: "the owner's copy keeps everything");
    await resume(b, 'sam@gmail.com');
    expect((await RecordsRepository().get(passport.id)).title, 'Passport (renewed)');

    // ---- Alex lets Sam edit; Sam adds a record; Alex gets it
    await resume(a, 'alex@gmail.com');
    await cloud.setShareRole(cloud.shares.single, canEdit: true);
    await resume(b, 'sam@gmail.com');
    expect(ShareSync.roleFor(mia.id), 'edit');
    expect((await RecordsRepository().get(passport.id)).fields['number'], 'MM7654321', reason: 'editors get full details');
    await RecordsRepository().create(VaultRecord.editable(profileId: mia.id, categoryId: 'medical', title: 'Vaccination card', fields: const {}));
    await cloud.syncNow();
    expect(cloud.shareError, isNull);
    await resume(a, 'alex@gmail.com');
    expect((await RecordsRepository().forProfile(mia.id)).map((r) => r.title).toSet(), {'Passport (renewed)', 'Vaccination card'});

    // ---- Alex stops sharing; Sam's copy disappears
    await cloud.stopSharing(cloud.shares.single);
    expect(cloud.shares, isEmpty);
    await resume(b, 'sam@gmail.com');
    expect(cloud.shares, isEmpty);
    expect(LocalDb.profiles.containsKey(mia.id), isFalse);
    expect(LocalDb.records.containsKey(passport.id), isFalse);
    expect(ShareSync.roleFor(mia.id), isNull);
  });

  test('a profile made for someone can be claimed as their own, and stays theirs', () async {
    // Alex made a profile for Sam, with a record
    await resume(a, 'alex@gmail.com');
    final samP = await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan', relationship: 'Spouse'));
    final lic = await RecordsRepository().create(VaultRecord.editable(profileId: samP.id, categoryId: 'driving', title: 'Driving licence', fields: const {}));
    await cloud.shareProfile(samP.id, 'sam', canEdit: true, claimable: true);
    expect(cloud.shares.single.claimable, isTrue);

    // Sam is offered it and claims it
    await resume(b, 'sam@gmail.com');
    final oldMe = ProfilesRepository.meId;
    expect(cloud.claimOffers.map((s) => s.profileId), [samP.id]);
    expect(ShareSync.canClaim(samP.id), isTrue);
    await cloud.claimProfile(samP.id);
    expect(cloud.status, CloudStatus.synced, reason: cloud.error);
    expect(ProfilesRepository.meId, samP.id, reason: 'it is Sam\'s Home profile now');
    expect(LocalDb.profiles.containsKey(oldMe), isFalse, reason: 'the empty starter profile is replaced');
    expect(cloud.claimOffers, isEmpty);
    expect(ShareSync.isClaimed(samP.id), isTrue);
    expect(ShareSync.isViewOnly(samP.id), isFalse);
    expect(ShareSync.sharedInRows().profiles.contains(samP.id), isFalse, reason: 'now kept in Sam\'s own Drive too');

    // Sam edits; Alex sees the change and that it was claimed
    await RecordsRepository().update(lic.id, {'title': 'Driving licence (UK)'});
    await cloud.syncNow();
    await resume(a, 'alex@gmail.com');
    expect((await RecordsRepository().get(lic.id)).title, 'Driving licence (UK)');
    expect(cloud.shares.single.claimed, isTrue);

    // Alex stops sharing: Sam keeps it
    await cloud.stopSharing(cloud.shares.single);
    await resume(b, 'sam@gmail.com');
    expect(LocalDb.profiles.containsKey(samP.id), isTrue, reason: 'a claimed profile stays');
    expect((await RecordsRepository().get(lic.id)).title, 'Driving licence (UK)');
    expect(ShareSync.roleFor(samP.id), isNull);
    expect(ProfilesRepository.meId, samP.id);
  });
}
