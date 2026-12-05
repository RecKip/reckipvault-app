import 'package:flutter_test/flutter_test.dart';
import 'package:reckip_vault/core/vcard.dart';
import 'package:reckip_vault/models/models.dart';

void main() {
  test('vCard escapes commas and skips empty fields', () {
    const c = BusinessCard(
      id: 'c',
      profileId: 'p',
      label: 'Work',
      fullName: 'Alex Morgan',
      jobTitle: 'Head of Product, Mobile',
      company: 'Northwind',
      mobile: '+1 555 010 0100',
      email: 'alex@example.com',
      phone: '  ',
      themeColor: '#1F2A44',
      textColor: '#FFFFFF',
    );
    final v = buildVCard(c).split('\r\n');
    expect(v.first, 'BEGIN:VCARD');
    expect(v, contains('N:Morgan;Alex;;;'));
    expect(v, contains(r'TITLE:Head of Product\, Mobile'));
    expect(v.where((l) => l.startsWith('TEL;TYPE=WORK')), isEmpty);
    expect(v.last, 'END:VCARD');
  });
}
