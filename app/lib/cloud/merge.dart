import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Everything that syncs: rows per table, a few settings, and file keys.
class Snapshot {
  Snapshot({required this.tables, required this.settings, required this.files});

  /// table → id → row
  final Map<String, Map<String, Map<String, dynamic>>> tables;
  final Map<String, String> settings;

  /// file key → size in bytes
  final Map<String, int> files;

  static Snapshot empty() => Snapshot(tables: {}, settings: {}, files: {});

  Map<String, dynamic> toJson() => {
        'v': 1,
        'tables': {for (final t in tables.entries) t.key: t.value.values.toList()},
        'settings': settings,
        'files': files,
      };

  factory Snapshot.fromJson(Map<String, dynamic> m) => Snapshot(
        tables: {
          for (final t in ((m['tables'] as Map?) ?? const {}).entries)
            t.key as String: {
              for (final r in (t.value as List).cast<Map>()) r['id'] as String: Map<String, dynamic>.from(r),
            },
        },
        settings: Map<String, String>.from((m['settings'] as Map?) ?? const {}),
        files: {for (final f in ((m['files'] as Map?) ?? const {}).entries) f.key as String: (f.value as num).toInt()},
      );

  SyncBase fingerprint() => SyncBase(
        rows: {for (final t in tables.entries) t.key: {for (final r in t.value.entries) r.key: rowHash(r.value)}},
        settings: Map.of(settings),
        files: files.keys.toSet(),
      );
}

/// What this device last agreed with the cloud: row fingerprints, settings
/// and file keys. Used to tell "changed here" from "changed elsewhere".
class SyncBase {
  SyncBase({required this.rows, required this.settings, required this.files});
  final Map<String, Map<String, String>> rows;
  final Map<String, String> settings;
  final Set<String> files;

  static SyncBase empty() => SyncBase(rows: {}, settings: {}, files: {});
  bool get isEmpty => rows.isEmpty && settings.isEmpty && files.isEmpty;

  Map<String, dynamic> toJson() => {'rows': rows, 'settings': settings, 'files': files.toList()};
  factory SyncBase.fromJson(Map<String, dynamic> m) => SyncBase(
        rows: {
          for (final t in ((m['rows'] as Map?) ?? const {}).entries) t.key as String: Map<String, String>.from(t.value as Map),
        },
        settings: Map<String, String>.from((m['settings'] as Map?) ?? const {}),
        files: ((m['files'] as List?) ?? const []).cast<String>().toSet(),
      );

  bool sameAs(SyncBase o) =>
      jsonEncode(_canon(toJson()..['files'] = (files.toList()..sort()))) ==
      jsonEncode(_canon(o.toJson()..['files'] = (o.files.toList()..sort())));
}

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return v.map(_canon).toList();
  return v;
}

String rowHash(Map<String, dynamic> row) => sha256.convert(utf8.encode(jsonEncode(_canon(row)))).toString().substring(0, 24);

/// Three-way merge. For each row: if only one side changed since [base],
/// that side wins (including deletions). If both changed, the newer
/// `updated_at` wins, and an edit beats a delete.
Snapshot mergeSnapshots(Snapshot local, Snapshot remote, SyncBase base) {
  final tables = <String, Map<String, Map<String, dynamic>>>{};
  for (final name in {...local.tables.keys, ...remote.tables.keys, ...base.rows.keys}) {
    final l = local.tables[name] ?? const {};
    final r = remote.tables[name] ?? const {};
    final b = base.rows[name] ?? const {};
    final out = <String, Map<String, dynamic>>{};
    for (final id in {...l.keys, ...r.keys, ...b.keys}) {
      final lr = l[id], rr = r[id];
      final lh = lr == null ? null : rowHash(lr);
      final rh = rr == null ? null : rowHash(rr);
      final bh = b[id];
      Map<String, dynamic>? pick;
      if (lh == rh) {
        pick = lr;
      } else if (lh == bh) {
        pick = rr;
      } else if (rh == bh) {
        pick = lr;
      } else if (lr == null) {
        pick = rr;
      } else if (rr == null) {
        pick = lr;
      } else {
        final lt = '${lr['updated_at'] ?? ''}', rt = '${rr['updated_at'] ?? ''}';
        pick = lt.compareTo(rt) > 0 ? lr : rr;
      }
      if (pick != null) out[id] = pick;
    }
    tables[name] = out;
  }

  final settings = <String, String>{};
  for (final k in {...local.settings.keys, ...remote.settings.keys, ...base.settings.keys}) {
    final lv = local.settings[k], rv = remote.settings[k], bv = base.settings[k];
    final v = lv == rv ? lv : (lv == bv ? rv : (rv == bv ? lv : (rv ?? lv)));
    if (v != null) settings[k] = v;
  }

  final files = <String, int>{};
  for (final k in {...local.files.keys, ...remote.files.keys}) {
    final inL = local.files.containsKey(k), inR = remote.files.containsKey(k), inB = base.files.contains(k);
    if ((inL && inR) || (inL && !inB) || (inR && !inB)) files[k] = local.files[k] ?? remote.files[k]!;
  }
  return Snapshot(tables: tables, settings: settings, files: files);
}
