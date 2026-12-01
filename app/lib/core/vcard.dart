import '../models/models.dart';

String _esc(String v) => v
    .replaceAll(r'\', r'\\')
    .replaceAll('\n', r'\n')
    .replaceAll(',', r'\,')
    .replaceAll(';', r'\;');

bool _has(String? v) => v != null && v.trim().isNotEmpty;

/// vCard 3.0 — same format the server puts in the Wallet pass QR code,
/// so scanning the app QR or the pass gives the same contact.
String buildVCard(BusinessCard c) {
  final parts = c.fullName.trim().split(RegExp(r'\s+'));
  final last = parts.length > 1 ? parts.last : '';
  final first = parts.length > 1 ? parts.sublist(0, parts.length - 1).join(' ') : parts.first;
  final lines = <String>[
    'BEGIN:VCARD',
    'VERSION:3.0',
    'N:${_esc(last)};${_esc(first)};;;',
    'FN:${_esc(c.fullName.trim())}',
    if (_has(c.company)) 'ORG:${_esc(c.company!)}${_has(c.department) ? ';${_esc(c.department!)}' : ''}',
    if (_has(c.jobTitle)) 'TITLE:${_esc(c.jobTitle!)}',
    if (_has(c.mobile)) 'TEL;TYPE=CELL:${c.mobile!.trim()}',
    if (_has(c.phone)) 'TEL;TYPE=WORK,VOICE:${c.phone!.trim()}',
    if (_has(c.email)) 'EMAIL;TYPE=INTERNET,WORK:${c.email!.trim()}',
    if (_has(c.website)) 'URL:${c.website!.trim()}',
    if (_has(c.linkedin)) 'X-SOCIALPROFILE;TYPE=linkedin:${c.linkedin!.trim()}',
    if (_has(c.address)) 'ADR;TYPE=WORK:;;${_esc(c.address!.trim())};;;;',
    'END:VCARD',
  ];
  return lines.join('\r\n');
}
