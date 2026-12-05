import 'package:flutter_test/flutter_test.dart';
import 'package:reckip_vault/core/notifications.dart';
import 'package:reckip_vault/models/models.dart';

VaultRecord _rec(String title, DateTime? expiry, List<int> days, {bool remind = true}) => VaultRecord(
      id: title,
      profileId: 'p',
      categoryId: 'c',
      title: title,
      fields: const {},
      tags: const [],
      remindDays: days,
      isSensitive: false,
      updatedAt: DateTime(2026),
      expiryDate: expiry,
      profileName: 'Alex',
      remind: remind,
    );

Note _note(String title, DateTime? at, {bool done = false}) => Note(
      id: title,
      ownerId: 'u',
      title: title,
      body: '',
      isPinned: false,
      isDone: done,
      updatedAt: DateTime(2026),
      remindAt: at,
    );

void main() {
  final now = DateTime(2026, 12, 1, 12);

  test('expiry alerts fire N days before at 9:00 plus on the day, past ones skipped', () {
    final alerts = upcomingAlerts(
      records: [_rec('Passport', DateTime(2026, 12, 31), [30, 7, 1])],
      notes: const [],
      now: now,
    );
    // 30 days before = Dec 1 09:00 (already past at 12:00) → skipped
    expect(alerts.map((a) => a.at).toList(), [
      DateTime(2026, 12, 24, 9),
      DateTime(2026, 12, 30, 9),
      DateTime(2026, 12, 31, 9),
    ]);
    expect(alerts.first.title, 'Passport (Alex) expires in 7 days');
    expect(alerts[1].title, 'Passport (Alex) expires tomorrow');
    expect(alerts.first.route, '/records/Passport');
  });

  test('note reminders: future and not done only, sorted with expiries', () {
    final alerts = upcomingAlerts(
      records: [_rec('ID card', DateTime(2026, 12, 10), [7])],
      notes: [
        _note('Road tax', DateTime(2026, 12, 2, 10)),
        _note('Old', DateTime(2026, 11, 30, 10)),
        _note('Handled', DateTime(2026, 12, 5, 10), done: true),
      ],
      now: now,
    );
    expect(alerts.map((a) => a.title).toList(), [
      'Road tax',
      'ID card (Alex) expires in 7 days',
      'ID card (Alex) expires today',
    ]);
    expect(alerts.first.route, '/notes/Road tax');
  });

  test('records with reminders off never alert', () {
    final now = DateTime(2026, 1, 1, 8);
    final alerts = upcomingAlerts(
      records: [_rec('Old passport', DateTime(2026, 3, 1), [30, 7, 1], remind: false), _rec('Licence', DateTime(2026, 3, 1), [7])],
      notes: const [],
      now: now,
    );
    expect(alerts.every((a) => a.title.startsWith('Licence')), isTrue);
    expect(alerts, hasLength(2));
    expect(VaultRecord.fromMap({'id': 'x', 'profile_id': 'p', 'category_id': 'c', 'title': 't', 'updated_at': '2026-01-01T00:00:00Z'}).remind, isTrue,
        reason: 'older records keep their reminders');
  });
}
