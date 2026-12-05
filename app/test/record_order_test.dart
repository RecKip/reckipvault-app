import 'package:flutter_test/flutter_test.dart';
import 'package:reckip_vault/features/records/record_order.dart';
import 'package:reckip_vault/models/models.dart';

VaultRecord rec(String id, {String? date, int? order, DateTime? expiry}) => VaultRecord(
      id: id,
      profileId: 'p',
      categoryId: 'medical',
      title: id,
      fields: {if (date != null) 'record_date': date},
      tags: const [],
      remindDays: const [],
      isSensitive: false,
      updatedAt: DateTime(2026),
      sortIndex: order,
      expiryDate: expiry,
    );

void main() {
  test('date sort puts the newest record first, undated last', () {
    final out = sortRecords([rec('old', date: '2024-02-01'), rec('none'), rec('new', date: '2026-11-20'), rec('mid', date: '2025-06-10')], RecordSort.date);
    expect(out.map((r) => r.id), ['new', 'mid', 'old', 'none']);
  });

  test('my order uses the saved order, then newest date', () {
    final out = sortRecords([rec('a', date: '2024-01-01'), rec('b', order: 1), rec('c', order: 0), rec('d', date: '2026-01-01')], RecordSort.custom);
    expect(out.map((r) => r.id), ['c', 'b', 'd', 'a']);
  });

  test('name sort ignores case', () {
    final out = sortRecords([rec('beta'), rec('Alpha'), rec('gamma')], RecordSort.name);
    expect(out.map((r) => r.id), ['Alpha', 'beta', 'gamma']);
  });
}
