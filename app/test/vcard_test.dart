import 'package:flutter_test/flutter_test.dart';
import 'package:reckip/core/vcard.dart';
import 'package:reckip/models/models.dart';

void main() {
  test('vCard escapes commas and skips empty fields', () {
    const c = BusinessCard(
      id: 'c',
      profileId: 'p',
      label: 'Work',
      fullName: 'Fahad Raza',
      jobTitle: 'VP, Salesforce Center of Excellence',
      company: 'Integrow',
      mobile: '+92 300 1234567',
      email: 'fahad@integrow.com',
      phone: '  ',
      themeColor: '#1F2A44',
      textColor: '#FFFFFF',
    );
    final v = buildVCard(c).split('\r\n');
    expect(v.first, 'BEGIN:VCARD');
    expect(v, contains('N:Raza;Fahad;;;'));
    expect(v, contains(r'TITLE:VP\, Salesforce Center of Excellence'));
    expect(v.where((l) => l.startsWith('TEL;TYPE=WORK')), isEmpty);
    expect(v.last, 'END:VCARD');
  });
}
