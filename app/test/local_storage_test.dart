import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:reckip/data/backup.dart';
import 'package:reckip/data/local_db.dart';
import 'package:reckip/data/repositories.dart';
import 'package:reckip/models/models.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('reckip_test');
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
}
