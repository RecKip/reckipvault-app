// Renders the main screens to PNGs (run with --update-goldens) so the design
// can be reviewed without a device. CI pushes them to the `screenshots` branch.
@Tags(['screenshots'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:reckip_vault/cloud/cloud_sync.dart';
import 'package:reckip_vault/core/router.dart';
import 'package:reckip_vault/core/settings.dart';
import 'package:reckip_vault/core/theme.dart';
import 'package:reckip_vault/data/local_db.dart';
import 'package:reckip_vault/data/repositories.dart';
import 'package:reckip_vault/features/lock/lock_gate.dart';
import 'package:reckip_vault/models/models.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

String? _firstExisting(List<String> paths) {
  for (final p in paths) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

late String recordId;
late String profileId;
late String groupId;

Future<void> _seed() async {
  final dir = await Directory.systemTemp.createTemp('reckip_vault_shots');
  await LocalDb.openAt(dir.path);
  await Settings.instance.setUser(name: 'Alex Morgan', email: 'alex@example.com');
  final people = ProfilesRepository();
  final records = RecordsRepository();
  final notes = NotesRepository();
  final atts = AttachmentsRepository();
  DateTime inDays(int d) {
    final t = DateTime.now().add(Duration(days: d));
    return DateTime(t.year, t.month, t.day);
  }

  final alex = await people.create(Profile.editable(fullName: 'Alex Morgan', relationship: 'Self', bloodGroup: 'B+', dateOfBirth: DateTime(1988, 4, 12), emergencyContact: 'Sam Morgan, +1 555 010 0199'));
  final sam = await people.create(Profile.editable(fullName: 'Sam Morgan', relationship: 'Spouse', bloodGroup: 'O+'));
  final mia = await people.create(Profile.editable(fullName: 'Mia Morgan', relationship: 'Child'));
  profileId = alex.id;

  final passport = await records.create(VaultRecord.editable(
    profileId: alex.id,
    categoryId: 'identity',
    title: 'Passport',
    fields: {'document_type': 'Passport', 'number': 'X12345678', 'issuing_authority': 'Passport Office', 'place_of_issue': 'London'},
    issueDate: inDays(-3600),
    expiryDate: inDays(24),
    isSensitive: true,
    notes: 'Renewal needs two photos and the old passport.',
  ));
  recordId = passport.id;
  await atts.upload(record: passport, fileName: 'passport-scan.pdf', bytes: Uint8List.fromList('%PDF-1.4'.codeUnits));
  await atts.upload(record: passport, fileName: 'renewal-form.docx', bytes: Uint8List.fromList([80, 75, 3, 4]));
  await records.create(VaultRecord.editable(profileId: alex.id, categoryId: 'identity', title: 'National ID card', fields: {'document_type': 'National ID card'}, expiryDate: inDays(1600)));
  await records.create(VaultRecord.editable(profileId: alex.id, categoryId: 'driving', title: 'Driving licence', fields: const {}, expiryDate: inDays(700)));
  await records.create(VaultRecord.editable(profileId: alex.id, categoryId: 'vehicle', title: 'Car registration', fields: {'record_type': 'Road tax'}, expiryDate: inDays(-5)));
  await records.create(VaultRecord.editable(profileId: alex.id, categoryId: 'bank', title: 'Main current account', fields: {'bank_name': 'Northwind Bank', 'account_number': '12345678'}));
  await records.create(VaultRecord.editable(profileId: sam.id, categoryId: 'identity', title: 'Passport', fields: {'document_type': 'Passport'}, expiryDate: inDays(1200)));
  await records.create(VaultRecord.editable(profileId: sam.id, categoryId: 'driving', title: 'Driving licence', fields: const {}, expiryDate: inDays(80)));
  await records.create(VaultRecord.editable(profileId: mia.id, categoryId: 'medical', title: 'Vaccination card', fields: {'record_type': 'Vaccination'}));
  await records.create(VaultRecord.editable(profileId: sam.id, categoryId: 'insurance', title: 'Health insurance', fields: {'insurance_type': 'Health'}, expiryDate: inDays(75)));
  await notes.create(Note.editable(title: 'Book flu vaccine', body: 'Clinic opens at 9.', profileId: mia.id, remindAt: DateTime.now().add(const Duration(days: 6)), color: '#0F6E56'));
  await notes.create(Note.editable(title: 'Renew car insurance', body: 'Compare quotes first.', remindAt: DateTime.now().add(const Duration(days: 12)), isPinned: true));
  await notes.create(Note.editable(title: 'Dentist advice', body: 'Floss daily. Next check-up in six months.', profileId: alex.id));
  await ProfilesRepository.ensureMe('Alex Morgan');
  final home = await people.create(Profile.editable(fullName: 'Our home', kind: 'group', groupType: 'Home', memberIds: [alex.id, sam.id]));
  groupId = home.id;
  await records.create(VaultRecord.editable(profileId: home.id, categoryId: 'utility', title: 'Electricity bill', fields: {'utility_type': 'Electricity', 'provider': 'City Power'}, expiryDate: inDays(9)));
  await records.create(VaultRecord.editable(profileId: home.id, categoryId: 'property', title: 'House deed', fields: {'record_type': 'Registry / title deed'}));
  await records.create(VaultRecord.editable(profileId: home.id, categoryId: 'insurance', title: 'Home insurance', fields: {'insurance_type': 'Home'}, expiryDate: inDays(200)));
  await records.create(VaultRecord.editable(profileId: alex.id, categoryId: 'card', title: 'Visa debit card', fields: {'card_type': 'Debit', 'network': 'Visa', 'last4': '4417'}, expiryDate: inDays(400)));
  await Settings.instance.setPin('1234');
}

void main() {
  setUpAll(() async {
    await _loadFont('Inter', ['assets/fonts/Inter-400.ttf', 'assets/fonts/Inter-500.ttf', 'assets/fonts/Inter-600.ttf', 'assets/fonts/Inter-700.ttf']);
    await _loadFont('SpaceGrotesk', ['assets/fonts/SpaceGrotesk-600.ttf', 'assets/fonts/SpaceGrotesk-700.ttf']);
    final root = Platform.environment['FLUTTER_ROOT'] ?? '';
    final icons = _firstExisting(['$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    if (icons != null) await _loadFont('MaterialIcons', [icons]);
    await _seed();
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  void phone(WidgetTester t, {bool wide = false}) {
    t.view.physicalSize = wide ? const Size(1440, 900) * 2 : const Size(390, 844) * 3;
    t.view.devicePixelRatio = wide ? 2 : 3;
  }

  Future<void> shoot(WidgetTester t, String route, String name, {bool dark = false, bool wide = false}) async {
    phone(t, wide: wide);
    late GoRouter router;
    await t.pumpWidget(ProviderScope(
      child: Consumer(builder: (context, ref, _) {
        router = ref.watch(routerProvider);
        return MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          routerConfig: router,
        );
      }),
    ));
    await settle(t);
    router.go(route);
    await settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screens/$name.png'));
    await t.pumpWidget(const SizedBox());
  }

  testWidgets('home', (t) => shoot(t, '/', 'home'));
  testWidgets('home dark', (t) => shoot(t, '/', 'home-dark', dark: true));
  testWidgets('home wide', (t) => shoot(t, '/', 'home-wide', wide: true));
  testWidgets('reminders', (t) => shoot(t, '/reminders', 'reminders'));
  testWidgets('notes', (t) => shoot(t, '/notes', 'notes'));
  testWidgets('settings', (t) => shoot(t, '/settings', 'settings'));
  testWidgets('person', (t) => shoot(t, '/profiles/$profileId', 'person'));
  testWidgets('record', (t) => shoot(t, '/records/$recordId', 'record'));
  testWidgets('record form', (t) => shoot(t, '/records/$recordId/edit', 'record-form'));
  testWidgets('new record', (t) => shoot(t, '/records/new?profile=$profileId&category=bank', 'record-new-bank'));
  testWidgets('profiles tab', (t) => shoot(t, '/people', 'profiles'));
  testWidgets('profiles wide', (t) => shoot(t, '/people', 'profiles-wide', wide: true));
  testWidgets('group page', (t) => shoot(t, '/profiles/$groupId', 'group'));
  testWidgets('group form', (t) => shoot(t, '/profiles/$groupId/edit', 'group-form'));
  testWidgets('record wide', (t) => shoot(t, '/records/$recordId', 'record-wide', wide: true));
  testWidgets('account sign in', (t) async {
    CloudSync.instance
      ..forceConfigured = true
      ..status = CloudStatus.signedOut;
    await shoot(t, '/settings/account', 'account');
  });
  testWidgets('account sign in wide', (t) async {
    CloudSync.instance
      ..forceConfigured = true
      ..status = CloudStatus.signedOut;
    await shoot(t, '/settings/account', 'account-wide', wide: true);
  });
  testWidgets('record types', (t) => shoot(t, '/settings/categories', 'categories'));
  testWidgets('edit record type', (t) => shoot(t, '/settings/categories/bank', 'category-edit'));
  testWidgets('edit record type wide', (t) => shoot(t, '/settings/categories/bank', 'category-edit-wide', wide: true));

  testWidgets('lock screen', (t) async {
    phone(t);
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const LockGate(child: SizedBox()),
    ));
    await settle(t);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('screens/lock.png'));
    await t.pumpWidget(const SizedBox()); // stops the lock screen's timer
  });
}
