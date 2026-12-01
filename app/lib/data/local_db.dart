import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

/// Everything RecKip keeps lives on this device:
///  • Android / iOS: Hive files in the app's private support folder
///  • Web: the browser's IndexedDB for this site
/// Rows are stored as JSON strings keyed by id; attachment and logo bytes
/// live in a lazy box so they're only loaded when opened.
class LocalDb {
  LocalDb._();

  static late Box<String> profiles;
  static late Box<String> records;
  static late Box<String> attachments;
  static late Box<String> notes;
  static late Box<String> cards;
  static late Box<String> meta;
  static late LazyBox<Uint8List> files;

  static Future<void> open() async {
    if (!kIsWeb) {
      final dir = await getApplicationSupportDirectory();
      Hive.init('${dir.path}/reckip');
    }
    await _openBoxes();
  }

  /// For tests: store in [path] instead of the app folder.
  static Future<void> openAt(String path) async {
    Hive.init(path);
    await _openBoxes();
  }

  static Future<void> _openBoxes() async {
    profiles = await Hive.openBox<String>('profiles');
    records = await Hive.openBox<String>('records');
    attachments = await Hive.openBox<String>('attachments');
    notes = await Hive.openBox<String>('notes');
    cards = await Hive.openBox<String>('cards');
    meta = await Hive.openBox<String>('meta');
    files = await Hive.openLazyBox<Uint8List>('files');
  }

  /// Boxes that hold rows (everything except file bytes and meta).
  static Map<String, Box<String>> get tables => {
        'profiles': profiles,
        'records': records,
        'attachments': attachments,
        'notes': notes,
        'cards': cards,
      };

  static Map<String, dynamic> decode(String s) => Map<String, dynamic>.from(jsonDecode(s) as Map);
  static String encode(Map<String, dynamic> m) => jsonEncode(m);

  static List<Map<String, dynamic>> rows(Box<String> box) => box.values.map(decode).toList();

  static Map<String, dynamic>? row(Box<String> box, String id) {
    final s = box.get(id);
    return s == null ? null : decode(s);
  }

  static Future<void> put(Box<String> box, Map<String, dynamic> m) => box.put(m['id'] as String, encode(m));

  static String now() => DateTime.now().toUtc().toIso8601String();
}
