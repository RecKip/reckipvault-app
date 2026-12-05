import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:reckip_vault/cloud/cloud_crypto.dart';
import 'package:reckip_vault/data/backup.dart';
import 'package:reckip_vault/data/local_db.dart';
import 'package:reckip_vault/data/profile_share.dart';
import 'package:reckip_vault/data/repositories.dart';
import 'package:reckip_vault/models/models.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('reckip_vault_test');
    await LocalDb.openAt(dir.path);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('people, records, attachments, notes and cards round-trip', () async {
    final people = ProfilesRepository();
    final records = RecordsRepository();
    final atts = AttachmentsRepository();
    final notes = NotesRepository();

    final p = await people.create(Profile.editable(fullName: 'Alex Morgan', relationship: 'Self'));
    final soon = DateTime.now().add(const Duration(days: 10));
    final r = await records.create(VaultRecord.editable(
      profileId: p.id,
      categoryId: 'identity',
      title: 'Passport',
      fields: {'document_type': 'Passport', 'number': 'AB1234567'},
      expiryDate: DateTime(soon.year, soon.month, soon.day),
    ));
    expect(r.profileName, 'Alex Morgan');
    expect((await records.expiring()).map((e) => e.title), ['Passport']);
    expect((await records.search('ab1234')).length, 1, reason: 'search matches field values');

    final a = await atts.upload(record: r, fileName: 'scan.pdf', bytes: Uint8List.fromList([1, 2, 3]));
    expect(await atts.bytes(a.storagePath), [1, 2, 3]);

    final n = await notes.create(Note.editable(title: 'Renewal', body: 'Bring photos', recordId: r.id));
    expect((await notes.get(n.id)).profileId, p.id, reason: 'note on a record belongs to its person');

    await people.delete(p.id);
    expect(await records.all(), isEmpty);
    expect(LocalDb.attachments.length, 0);
    expect(LocalDb.files.length, 0);
    expect(await notes.all(), isEmpty);
  });

  test('backup and restore keep everything, including files', () async {
    final p = await ProfilesRepository().create(Profile.editable(fullName: 'Rose Morgan'));
    final r = await RecordsRepository().create(VaultRecord.editable(
      profileId: p.id, categoryId: 'medical', title: 'Lab report', fields: const {}));
    await AttachmentsRepository().upload(record: r, fileName: 'lab.jpg', bytes: Uint8List.fromList([9, 8, 7]));

    final bytes = await Backup.export();
    final doc = Backup.read(bytes);
    expect(Backup.summarize(doc).describe, '1 person, 1 records, 0 notes, 0 cards, 1 files');

    await ProfilesRepository().delete(p.id);
    expect(LocalDb.profiles.length, 0);

    await Backup.restore(doc, replace: true);
    final back = await RecordsRepository().forProfile(p.id);
    expect(back.single.title, 'Lab report');
    final att = (await AttachmentsRepository().forRecord(r.id)).single;
    expect(await AttachmentsRepository().bytes(att.storagePath), [9, 8, 7]);
  });

  test('a file that is not a backup is rejected', () {
    expect(() => Backup.read(Uint8List.fromList('hello'.codeUnits)), throwsFormatException);
  });

  test('sharing a profile: sensitive details left out unless chosen, password, re-import replaces', () async {
    final p = await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan', bloodGroup: 'O+'));
    final r = await RecordsRepository().create(VaultRecord.editable(
      profileId: p.id,
      categoryId: 'identity',
      title: 'Passport',
      fields: {'document_type': 'Passport', 'number': 'X1234567'},
    ));
    await AttachmentsRepository().upload(record: r, fileName: 'scan.pdf', bytes: Uint8List.fromList([1, 2]));

    // Without sensitive details: the passport number is removed.
    final plain = await ProfileShare.export(p.id, ShareOptions(recordIds: {r.id}), sharedBy: 'Sam');
    final doc = await ProfileShare.read(plain);
    expect(((doc['records'] as List).single as Map)['fields'], {'document_type': 'Passport'});
    expect(ProfileShare.summarize(doc).files, 1);

    // With sensitive details and a password: needs the password, wrong one fails.
    final locked = await ProfileShare.export(p.id, ShareOptions(recordIds: {r.id}, sensitive: true, password: 'secret-pw'), sharedBy: 'Sam');
    expect(ProfileShare.isLocked(locked), isTrue);
    expect(() => ProfileShare.read(locked), throwsA(isA<NeedsPassword>()));
    expect(() => ProfileShare.read(locked, password: 'nope'), throwsA(isA<WrongPassword>()));
    final opened = await ProfileShare.read(locked, password: 'secret-pw');
    expect((((opened['records'] as List).single as Map)['fields'] as Map)['number'], 'X1234567');

    // Import twice: still one shared copy, with the file.
    final id1 = await ProfileShare.import(opened);
    final id2 = await ProfileShare.import(opened);
    expect(id1, id2);
    final shared = await ProfilesRepository().get(id1);
    expect(shared.isShared, isTrue);
    expect(shared.sharedBy, 'Sam');
    final recs = await RecordsRepository().forProfile(id1);
    expect(recs.length, 1);
    final att = (await AttachmentsRepository().forRecord(recs.single.id)).single;
    expect(await AttachmentsRepository().bytes(att.storagePath), [1, 2]);
  });

  test('record types: built-ins seeded, create, edit, reorder, delete', () async {
    final cats = CategoriesRepository();
    final first = await cats.list();
    expect(first.length, greaterThan(20));
    expect(first.every((c) => c.builtIn), isTrue);

    final gym = await cats.create({
      'name': 'Gym',
      'icon': 'fitness_center',
      'color': '#0F6E56',
      'expiry_label': 'Renewal date',
      'field_schema': [
        {'key': 'member_no', 'label': 'Member number', 'type': 'secret'},
        {'key': 'plan', 'label': 'Plan', 'type': 'select', 'options': ['Monthly', 'Yearly']},
      ],
    });
    expect(gym.builtIn, isFalse);
    expect((await cats.list()).last.id, gym.id, reason: 'new types go to the end');
    expect(gym.fields.map((f) => f.type), ['secret', 'select']);

    await cats.update(gym.id, {'name': 'Gym & fitness'});
    expect((await cats.get(gym.id)).name, 'Gym & fitness');

    // Move the new type to the top.
    final ids = [gym.id, ...first.map((c) => c.id)];
    await cats.reorder(ids);
    expect((await cats.list()).map((c) => c.id), ids);

    // Deleting a type keeps its records under "Other".
    final p = await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan'));
    final r = await RecordsRepository().create(VaultRecord.editable(
        profileId: p.id, categoryId: gym.id, title: 'City gym', fields: const {'member_no': '991'}));
    expect(cats.usage(gym.id), 1);
    expect(await cats.delete(gym.id), 1);
    expect((await RecordsRepository().get(r.id)).categoryId, CategoriesRepository.otherId);
    expect(() => cats.delete(CategoriesRepository.otherId), throwsStateError);

    // A deleted built-in stays deleted after the app reopens, until restored.
    await cats.delete('pet');
    await LocalDb.seedBuiltInCategories();
    expect((await cats.list()).any((c) => c.id == 'pet'), isFalse);
    await cats.restoreBuiltIns();
    expect((await cats.list()).any((c) => c.id == 'pet'), isTrue);
  });

  test('custom record types travel in backups', () async {
    final gym = await CategoriesRepository().create({'name': 'Gym', 'icon': 'fitness_center', 'color': '#0F6E56', 'field_schema': []});
    final doc = Backup.read(await Backup.export());
    await CategoriesRepository().delete(gym.id);
    await Backup.restore(doc, replace: true);
    expect((await CategoriesRepository().get(gym.id)).name, 'Gym');
  });

  test('password-protected backup files', () async {
    await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan'));
    final locked = await Backup.export(password: 'correct horse');
    expect(Backup.isLocked(locked), isTrue);
    expect(utf8.decode(locked).contains('Sam Morgan'), isFalse, reason: 'the file is encrypted');
    await expectLater(Backup.open(locked), throwsA(isA<BackupLocked>()));
    await expectLater(Backup.open(locked, password: 'wrong horse'), throwsA(isA<BackupWrongPassword>()));
    final doc = await Backup.open(locked, password: 'correct horse');
    expect(Backup.summarize(doc).people, greaterThanOrEqualTo(1));
    final plain = await Backup.export();
    expect(Backup.isLocked(plain), isFalse);
    expect((await Backup.open(plain))['format'], Backup.format);
  });

  test('backups and share files made before the rename to RecKip Vault still open', () async {
    final p = await ProfilesRepository().create(Profile.editable(fullName: 'Sam Morgan'));
    Uint8List relabel(Uint8List b, String from, String to) =>
        Uint8List.fromList(utf8.encode(utf8.decode(b).replaceFirst('"format":"$from"', '"format":"$to"')));

    final plain = await Backup.export();
    expect(utf8.decode(plain), contains('"format":"reckip-vault-backup"'));
    final old = relabel(plain, 'reckip-vault-backup', 'reckip-backup');
    expect(Backup.summarize(Backup.read(old)).people, greaterThanOrEqualTo(1));

    final locked = await Backup.export(password: 'correct horse');
    final oldLocked = relabel(locked, 'reckip-vault-backup-locked', 'reckip-backup-locked');
    expect(Backup.isLocked(oldLocked), isTrue);
    expect(Backup.summarize(await Backup.open(oldLocked, password: 'correct horse')).people, greaterThanOrEqualTo(1));

    final share = await ProfileShare.export(p.id, ShareOptions(recordIds: <String>{}), sharedBy: 'Sam');
    final oldShare = relabel(share, 'reckip-vault-share', 'reckip-share');
    expect((await ProfileShare.read(oldShare))['format'], 'reckip-share');
  });

  test('PIN keys: Argon2id now, older PBKDF2 keys still open', () async {
    final key = CloudCrypto.newDataKey();
    final (salt, wrapped) = await CloudCrypto.wrap(key, '246810');
    expect(CloudCrypto.isLegacy(salt), isFalse);
    expect(await CloudCrypto.unwrap(salt, wrapped, '000000'), isNull);
    expect(await (await CloudCrypto.unwrap(salt, wrapped, '246810'))!.extractBytes(), await key.extractBytes());
    // A key locked by an earlier version (PBKDF2, plain base64 salt)
    final oldSalt = base64Encode(CloudCrypto.randomBytes(16));
    final oldWrapped = await CloudCrypto.seal(await CloudCrypto.pinKey('1234', base64Decode(oldSalt)), await key.extractBytes());
    expect(CloudCrypto.isLegacy(oldSalt), isTrue);
    expect(await (await CloudCrypto.unwrap(oldSalt, oldWrapped, '1234'))!.extractBytes(), await key.extractBytes());
  });

  test('new built-in fields reach types already on the device, once', () async {
    // A device from before: Wi-Fi type without the router username.
    final raw = Map<String, dynamic>.from(jsonDecode(LocalDb.categories.get('wifi')!) as Map);
    raw['field_schema'] = [for (final f in raw['field_schema'] as List) if ((f as Map)['key'] != 'router_username') f];
    await LocalDb.categories.put('wifi', jsonEncode(raw));
    await LocalDb.meta.delete('seed_fields_added');
    await LocalDb.seedBuiltInCategories();
    final keys = (await CategoriesRepository().get('wifi')).fields.map((f) => f.key).toList();
    expect(keys.indexOf('router_username'), keys.indexOf('router') + 1, reason: 'added right after the router address');
    // Removed by the user: not added back.
    final cat = await CategoriesRepository().get('wifi');
    await CategoriesRepository().update('wifi', {
      'field_schema': [for (final f in cat.fields) if (f.key != 'router_username') f.toMap()],
    });
    await LocalDb.seedBuiltInCategories();
    expect((await CategoriesRepository().get('wifi')).fields.any((f) => f.key == 'router_username'), isFalse);
  });
}
