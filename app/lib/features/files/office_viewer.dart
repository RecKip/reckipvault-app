import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:xml/xml.dart';

import '../../core/theme.dart';

/// Lightweight in-app readers for Word (.docx), Excel (.xlsx), CSV and text.
/// They show the content (text, headings, lists, tables, sheet cells), not
/// the exact page layout; "Open in another app" is there for that.

XmlDocument? _zipXml(Archive zip, String path) {
  final f = zip.findFile(path);
  if (f == null) return null;
  return XmlDocument.parse(utf8.decode(f.content as List<int>, allowMalformed: true));
}

Iterable<XmlElement> _kids(XmlElement e, String name) => e.childElements.where((c) => c.name.qualified == name);
XmlElement? _kid(XmlElement e, String name) => _kids(e, name).firstOrNull;

// ===================================================================== Word
sealed class DocBlock {}

class DocPara extends DocBlock {
  DocPara(this.spans, {this.level = 0, this.bullet = false});
  final List<TextSpan> spans;
  final int level; // 1–3 headings, 0 body
  final bool bullet;
}

class DocTable extends DocBlock {
  DocTable(this.rows);
  final List<List<String>> rows;
}

List<DocBlock> parseDocx(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final doc = _zipXml(zip, 'word/document.xml');
  if (doc == null) throw const FormatException('Not a Word document');
  final body = doc.findAllElements('w:body').firstOrNull;
  if (body == null) return [];

  bool on(XmlElement? rPr, String tag) {
    final e = rPr == null ? null : _kid(rPr, tag);
    if (e == null) return false;
    final v = e.getAttribute('w:val');
    return v == null || (v != '0' && v != 'false' && v != 'none');
  }

  DocPara para(XmlElement p) {
    final pPr = _kid(p, 'w:pPr');
    final style = pPr == null ? '' : (_kid(pPr, 'w:pStyle')?.getAttribute('w:val') ?? '').toLowerCase();
    final level = style == 'title'
        ? 1
        : style.startsWith('heading')
            ? (int.tryParse(style.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1).clamp(1, 3)
            : 0;
    final bullet = pPr != null && (_kid(pPr, 'w:numPr') != null || style.contains('list'));
    final spans = <TextSpan>[];
    for (final r in p.findAllElements('w:r')) {
      final rPr = _kid(r, 'w:rPr');
      final buf = StringBuffer();
      for (final c in r.childElements) {
        switch (c.name.qualified) {
          case 'w:t':
            buf.write(c.innerText);
          case 'w:tab':
            buf.write('\t');
          case 'w:br':
          case 'w:cr':
            buf.write('\n');
        }
      }
      if (buf.isEmpty) continue;
      spans.add(TextSpan(
        text: buf.toString(),
        style: TextStyle(
          fontWeight: on(rPr, 'w:b') ? FontWeight.w700 : null,
          fontStyle: on(rPr, 'w:i') ? FontStyle.italic : null,
          decoration: on(rPr, 'w:u') ? TextDecoration.underline : null,
        ),
      ));
    }
    return DocPara(spans, level: level, bullet: bullet);
  }

  final out = <DocBlock>[];
  for (final e in body.childElements) {
    if (e.name.qualified == 'w:p') {
      out.add(para(e));
    } else if (e.name.qualified == 'w:tbl') {
      final rows = <List<String>>[];
      for (final tr in _kids(e, 'w:tr')) {
        rows.add([
          for (final tc in _kids(tr, 'w:tc'))
            _kids(tc, 'w:p').map((p) => p.findAllElements('w:t').map((t) => t.innerText).join()).join('\n'),
        ]);
      }
      if (rows.isNotEmpty) out.add(DocTable(rows));
    }
  }
  return out;
}

class DocxView extends StatelessWidget {
  const DocxView({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    final List<DocBlock> blocks;
    try {
      blocks = parseDocx(bytes);
    } catch (_) {
      return const _Fail();
    }
    final c = context.c;
    final t = Theme.of(context).textTheme;
    return _Paper(
      child: SelectionArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final b in blocks)
            switch (b) {
              DocPara(:final spans, :final level, :final bullet) => spans.isEmpty
                  ? const SizedBox(height: 10)
                  : Padding(
                      padding: EdgeInsets.only(top: level > 0 ? 14 : 3, bottom: level > 0 ? 6 : 3, left: bullet ? 6 : 0),
                      child: Text.rich(
                        TextSpan(
                          style: level == 1
                              ? t.headlineSmall
                              : level == 2
                                  ? t.titleLarge
                                  : level == 3
                                      ? t.titleMedium
                                      : TextStyle(fontSize: 15, height: 1.55, color: c.ink),
                          children: [if (bullet) const TextSpan(text: '•  '), ...spans],
                        ),
                      ),
                    ),
              DocTable(:final rows) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _Grid(rows: rows, header: true),
                  ),
                ),
            },
          if (blocks.isEmpty) Text('This document is empty.', style: TextStyle(color: c.muted)),
        ]),
      ),
    );
  }
}

// ===================================================================== Excel
class Sheet {
  Sheet(this.name, this.rows);
  final String name;
  final List<List<String>> rows;
}

/// Column letters (A, B … Z, AA …) → zero-based index.
int _col(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch < 65 || ch > 90) break;
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

String colName(int i) {
  var s = '';
  var n = i + 1;
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

List<Sheet> parseXlsx(Uint8List bytes, {int maxRows = 3000}) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final wb = _zipXml(zip, 'xl/workbook.xml');
  if (wb == null) throw const FormatException('Not an Excel workbook');

  final shared = <String>[];
  final sst = _zipXml(zip, 'xl/sharedStrings.xml');
  if (sst != null) {
    for (final si in sst.findAllElements('si')) {
      shared.add(si.findAllElements('t').map((t) => t.innerText).join());
    }
  }

  final rels = <String, String>{};
  final relDoc = _zipXml(zip, 'xl/_rels/workbook.xml.rels');
  for (final r in relDoc?.findAllElements('Relationship') ?? const <XmlElement>[]) {
    final id = r.getAttribute('Id');
    final target = r.getAttribute('Target');
    if (id != null && target != null) {
      rels[id] = target.startsWith('/') ? target.substring(1) : 'xl/$target';
    }
  }

  final sheets = <Sheet>[];
  var i = 0;
  for (final s in wb.findAllElements('sheet')) {
    i++;
    final name = s.getAttribute('name') ?? 'Sheet $i';
    final rid = s.attributes.where((a) => a.name.local == 'id').firstOrNull?.value;
    final path = rels[rid] ?? 'xl/worksheets/sheet$i.xml';
    final xml = _zipXml(zip, path);
    if (xml == null) continue;

    final rows = <List<String>>[];
    for (final row in xml.findAllElements('row')) {
      if (rows.length >= maxRows) break;
      final rIndex = (int.tryParse(row.getAttribute('r') ?? '') ?? rows.length + 1) - 1;
      while (rows.length < rIndex) {
        rows.add([]);
      }
      final cells = <String>[];
      for (final c in row.findElements('c')) {
        final ref = c.getAttribute('r') ?? '';
        final ci = ref.isEmpty ? cells.length : _col(ref);
        while (cells.length < ci) {
          cells.add('');
        }
        final type = c.getAttribute('t');
        final v = c.findElements('v').firstOrNull?.innerText ?? '';
        String text;
        if (type == 's') {
          text = shared.elementAtOrNull(int.tryParse(v) ?? -1) ?? '';
        } else if (type == 'inlineStr') {
          text = c.findAllElements('t').map((t) => t.innerText).join();
        } else if (type == 'b') {
          text = v == '1' ? 'TRUE' : 'FALSE';
        } else {
          text = v;
          final n = double.tryParse(v);
          if (n != null && v.contains('.') && v.length > 12) text = _trim(n);
        }
        cells.add(text);
      }
      rows.add(cells);
    }
    sheets.add(Sheet(name, rows));
  }
  return sheets;
}

String _trim(double n) {
  final s = n.toStringAsFixed(6);
  return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
}

class XlsxView extends StatefulWidget {
  const XlsxView({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  State<XlsxView> createState() => _XlsxViewState();
}

class _XlsxViewState extends State<XlsxView> {
  List<Sheet>? _sheets;
  bool _failed = false;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    try {
      _sheets = parseXlsx(widget.bytes);
    } catch (_) {
      _failed = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed || _sheets == null) return const _Fail();
    final sheets = _sheets!;
    if (sheets.isEmpty) return const _Fail(text: 'This workbook has no sheets.');
    final s = sheets[_i];
    return Column(children: [
      if (sheets.length > 1)
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              for (var j = 0; j < sheets.length; j++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(sheets[j].name), selected: j == _i, onSelected: (_) => setState(() => _i = j)),
                ),
            ],
          ),
        ),
      Expanded(child: _SheetGrid(rows: s.rows)),
    ]);
  }
}

class _SheetGrid extends StatelessWidget {
  const _SheetGrid({required this.rows});
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final cols = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    if (cols == 0) return const _Fail(text: 'This sheet is empty.');
    final withHeaders = [
      ['', for (var i = 0; i < cols; i++) colName(i)],
      for (var r = 0; r < rows.length; r++) ['${r + 1}', ...rows[r]],
    ];
    return InteractiveViewer(
      constrained: false,
      minScale: 0.4,
      maxScale: 3,
      boundaryMargin: const EdgeInsets.all(24),
      child: Padding(padding: const EdgeInsets.all(12), child: _Grid(rows: withHeaders, spreadsheet: true)),
    );
  }
}

// ===================================================================== CSV / text
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  final sep = text.split('\n').first.split(';').length > text.split('\n').first.split(',').length ? ';' : ',';
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (ch == '\n') {
      row.add(cell.toString().replaceAll('\r', ''));
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

class CsvView extends StatelessWidget {
  const CsvView({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => _SheetGrid(rows: parseCsv(utf8.decode(bytes, allowMalformed: true)).take(3000).toList());
}

class TextView extends StatelessWidget {
  const TextView({super.key, required this.bytes});
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => _Paper(
        child: SelectableText(
          utf8.decode(bytes, allowMalformed: true),
          style: TextStyle(fontSize: 14, height: 1.5, color: context.c.ink, fontFamily: 'monospace'),
        ),
      );
}

// ===================================================================== shared
class _Paper extends StatelessWidget {
  const _Paper({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 22, 24, 30),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.rows, this.header = false, this.spreadsheet = false});
  final List<List<String>> rows;
  final bool header;
  final bool spreadsheet;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cols = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
    return Container(
      decoration: BoxDecoration(color: c.surface, border: Border.all(color: c.line), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder(horizontalInside: BorderSide(color: c.line), verticalInside: BorderSide(color: c.line)),
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: BoxDecoration(color: (spreadsheet || header) && r == 0 ? c.surface2 : null),
              children: [
                for (var i = 0; i < cols; i++)
                  Container(
                    color: spreadsheet && i == 0 ? c.surface2 : null,
                    constraints: BoxConstraints(minWidth: spreadsheet && i == 0 ? 40 : 64, maxWidth: 320),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    child: Text(
                      i < rows[r].length ? rows[r][i] : '',
                      style: TextStyle(
                        fontSize: 13,
                        color: (spreadsheet && (r == 0 || i == 0)) ? c.muted : c.ink,
                        fontWeight: (header && r == 0) || (spreadsheet && (r == 0 || i == 0)) ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Fail extends StatelessWidget {
  const _Fail({this.text = 'This file couldn\'t be read. Try opening it in another app.'});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.c.muted)),
        ),
      );
}
