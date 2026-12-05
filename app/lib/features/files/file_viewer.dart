import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../core/file_actions.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import 'office_viewer.dart';

/// A file that can be shown in the viewer: saved attachments load their bytes
/// on demand; files picked on the form but not saved yet already have them.
class ViewerFile {
  ViewerFile({required this.name, required this.mime, required this.load});
  final String name;
  final String mime;
  final Future<Uint8List> Function() load;

  bool get isImage => mime.startsWith('image/');
  bool get isPdf => mime == 'application/pdf' || _ext == 'pdf';
  bool get isWord => _ext == 'docx' || mime.contains('wordprocessingml');
  bool get isExcel => _ext == 'xlsx' || mime.contains('spreadsheetml');
  bool get isCsv => _ext == 'csv' || mime == 'text/csv';
  bool get isText => !isCsv && (mime.startsWith('text/') || const ['txt', 'md', 'json', 'log', 'vcf'].contains(_ext));

  /// Whether RecKip Vault can show this file itself.
  bool get viewable => isImage || isPdf || isWord || isExcel || isCsv || isText;

  String get _ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  String get ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? 'FILE' : name.substring(i + 1).toUpperCase();
  }
}

Future<void> openViewer(BuildContext context, List<ViewerFile> files, int index) =>
    Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => FileViewer(files: files, index: index)));

/// Full-screen viewer: photos zoom, PDFs scroll page by page, swipe between files.
class FileViewer extends StatefulWidget {
  const FileViewer({super.key, required this.files, this.index = 0});
  final List<ViewerFile> files;
  final int index;

  @override
  State<FileViewer> createState() => _FileViewerState();
}

class _FileViewerState extends State<FileViewer> {
  late final _pages = PageController(initialPage: widget.index);
  late int _i = widget.index;
  final _cache = <int, Future<Uint8List>>{};

  Future<Uint8List> _bytes(int i) => _cache[i] ??= widget.files[i].load();

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _share(BuildContext btn) async {
    final f = widget.files[_i];
    final box = btn.findRenderObject() as RenderBox?;
    try {
      await shareFile(await _bytes(_i), f.name, f.mime, origin: box == null ? null : box.localToGlobal(Offset.zero) & box.size);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _download() async {
    final f = widget.files[_i];
    try {
      final saved = await downloadFile(await _bytes(_i), f.name, f.mime);
      if (saved && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${f.name} saved')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.files[_i];
    final many = widget.files.length > 1;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (many)
            Text('${_i + 1} of ${widget.files.length}', style: TextStyle(fontSize: 12, color: context.c.muted, fontWeight: FontWeight.w500)),
        ]),
        actions: [
          Builder(
            builder: (b) => IconButton(tooltip: 'Share', icon: const Icon(Icons.ios_share_rounded), onPressed: () => _share(b)),
          ),
          IconButton(tooltip: 'Download', icon: const Icon(Icons.download_rounded), onPressed: _download),
          const SizedBox(width: 6),
        ],
      ),
      body: PageView.builder(
        controller: _pages,
        itemCount: widget.files.length,
        onPageChanged: (i) => setState(() => _i = i),
        // PDFs and zoomed photos need horizontal drags, so only swipe when there's more than one file.
        physics: many ? const PageScrollPhysics() : const NeverScrollableScrollPhysics(),
        itemBuilder: (_, i) => FutureBuilder<Uint8List>(
          future: _bytes(i),
          builder: (context, snap) {
            if (snap.hasError) return _Message(icon: Icons.error_outline_rounded, text: 'This file couldn\'t be opened.');
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final file = widget.files[i];
            final bytes = snap.data!;
            if (file.isImage) {
              return InteractiveViewer(
                maxScale: 8,
                child: Center(child: Image.memory(bytes, fit: BoxFit.contain, errorBuilder: (_, __, ___) => _unsupported(file))),
              );
            }
            if (file.isPdf) return PdfViewer.data(bytes, sourceName: '${file.name}#$i');
            if (file.isWord) return DocxView(bytes: bytes);
            if (file.isExcel) return XlsxView(bytes: bytes);
            if (file.isCsv) return CsvView(bytes: bytes);
            if (file.isText) return TextView(bytes: bytes);
            return _unsupported(file);
          },
        ),
      ),
    );
  }

  Widget _unsupported(ViewerFile f) => Builder(
        builder: (b) => _Message(
          icon: Icons.description_rounded,
          text: '${f.ext} files can\'t be shown inside RecKip Vault. Open them in another app or save a copy.',
          action: Column(mainAxisSize: MainAxisSize.min, children: [
            FilledButton.icon(
              onPressed: () => _share(b),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open in another app'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: _download, icon: const Icon(Icons.download_rounded), label: const Text('Download')),
          ]),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            IconTile(icon: icon, size: 64),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: context.c.muted, fontSize: 15)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}

/// Square preview used in attachment grids.
class FileThumb extends StatelessWidget {
  const FileThumb({super.key, required this.file, required this.onTap, this.onRemove, this.size = 104, this.pending = false});
  final ViewerFile file;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final double size;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget body;
    if (file.isImage) {
      body = FutureBuilder<Uint8List>(
        future: file.load(),
        builder: (_, s) => s.hasData
            ? Image.memory(s.data!, fit: BoxFit.cover, width: size, height: size, cacheWidth: (size * 3).round())
            : Container(color: c.surface2),
      );
    } else {
      final pdf = file.isPdf;
      body = Container(
        color: pdf ? c.badSoft : c.accentSoft,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(pdf ? Icons.picture_as_pdf_rounded : Icons.description_rounded, color: pdf ? c.bad : c.accent, size: 34),
          const SizedBox(height: 6),
          Text(file.ext, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pdf ? c.bad : c.accentInk)),
        ]),
      );
    }
    return SizedBox(
      width: size,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          Material(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: SizedBox(width: size, height: size, child: body)),
          ),
          if (pending)
            Positioned(left: 6, top: 6, child: AppBadge('New', tone: Tone.accent)),
          if (onRemove != null)
            Positioned(
              right: 4,
              top: 4,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onRemove,
                  child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 16, color: Colors.white)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.muted)),
      ]),
    );
  }
}
