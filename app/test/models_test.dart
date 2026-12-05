import 'package:flutter_test/flutter_test.dart';
import 'package:reckip_vault/models/models.dart';

void main() {
  test('Profile initials', () {
    final p = Profile.fromMap({'id': '1', 'owner_id': 'u', 'full_name': 'Alex  Morgan'});
    expect(p.initials, 'AM');
  });

  test('VaultRecord parses joined profile name and days left', () {
    final expiry = DateTime.now().add(const Duration(days: 10));
    final r = VaultRecord.fromMap({
      'id': 'r1',
      'profile_id': 'p1',
      'category_id': 'c1',
      'title': 'Passport',
      'fields': {'number': 'AB123'},
      'tags': <String>[],
      'expiry_date': expiry.toIso8601String().substring(0, 10),
      'remind_days': [30, 7, 1],
      'is_sensitive': true,
      'updated_at': DateTime.now().toIso8601String(),
      'profiles': {'full_name': 'Alex Morgan'},
    });
    expect(r.profileName, 'Alex Morgan');
    expect(r.daysLeft, 10);
    expect(r.remindDays, [30, 7, 1]);
  });

  test('Category parses field schema', () {
    final c = Category.fromMap({
      'id': 'c1',
      'key': 'identity',
      'name': 'Identity',
      'icon': 'badge',
      'color': '#534AB7',
      'sort_order': 10,
      'field_schema': [
        {'key': 'number', 'label': 'Number', 'type': 'secret'},
        {'key': 'kind', 'label': 'Kind', 'type': 'select', 'options': ['A', 'B']},
      ],
    });
    expect(c.fields.first.isSecret, isTrue);
    expect(c.fields.last.options, ['A', 'B']);
  });
}
