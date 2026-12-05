import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:reckip_vault/core/settings.dart';
import 'package:reckip_vault/data/local_db.dart';
import 'package:reckip_vault/data/repositories.dart';
import 'package:reckip_vault/models/models.dart';

void main() {
  test('data on disk is encrypted', () async {
    final dir = await Directory.systemTemp.createTemp('reckip_vault_enc');
    await LocalDb.openAt(dir.path);
    final p = await ProfilesRepository().create(Profile.editable(fullName: 'Mia Morgan'));
    await RecordsRepository().create(VaultRecord.editable(
        profileId: p.id, categoryId: 'identity', title: 'Passport', fields: const {'number': 'ZX9988776'}));
    await Settings.instance.setPin('246810');
    await Hive.close();

    final everything = StringBuffer();
    for (final f in dir.listSync().whereType<File>()) {
      everything.write(latin1.decode(f.readAsBytesSync()));
    }
    final raw = everything.toString();
    expect(raw.contains('Mia Morgan'), isFalse);
    expect(raw.contains('ZX9988776'), isFalse);
    expect(raw.contains('Passport'), isFalse);

    // Opens again with the same key.
    await LocalDb.openAt(dir.path);
    expect((await RecordsRepository().all()).single.fields['number'], 'ZX9988776');
    expect(Settings.instance.checkPin('246810'), isTrue);
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('data from before encryption is moved over and the old copy removed', () async {
    final dir = await Directory.systemTemp.createTemp('reckip_vault_mig');
    Hive.init(dir.path);
    final oldRecords = await Hive.openBox<String>('records');
    await oldRecords.put('r1', jsonEncode({'id': 'r1', 'profile_id': 'p1', 'category_id': 'other', 'title': 'Old record', 'fields': {}}));
    final oldMeta = await Hive.openBox<String>('meta');
    await oldMeta.put('user_name', 'Sam Morgan');
    await oldMeta.put('pin_len', '6');
    await oldMeta.put('pin_hash', 'h');
    await Hive.close();

    await LocalDb.openAt(dir.path);
    expect(LocalDb.records.get('r1'), isNotNull);
    expect(LocalDb.meta.get('user_name'), 'Sam Morgan');
    expect(LocalDb.meta.get('pin_hash'), isNull, reason: 'lock settings move to prefs');
    expect(LocalDb.prefs.get('pin_hash'), 'h');
    expect(await Hive.boxExists('records'), isFalse, reason: 'the unencrypted copy is gone');
    expect(await Hive.boxExists('meta'), isFalse);
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
