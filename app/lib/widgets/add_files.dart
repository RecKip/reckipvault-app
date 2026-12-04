import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/scan.dart';
import '../core/theme.dart';
import 'common.dart';

typedef PickedFile = (String name, Uint8List bytes);

/// One place to add files: drop them here (web and desktop), or tap to browse.
/// On phones, tapping offers Scan document, Take photo, Photo library and Files.
class AddFilesArea extends StatefulWidget {
  const AddFilesArea({super.key, required this.onFiles, this.busy = false, this.compact = false});
  final Future<void> Function(List<PickedFile> files) onFiles;
  final bool busy;

  /// Smaller once there are already files above it.
  final bool compact;

  @override
  State<AddFilesArea> createState() => _AddFilesAreaState();
}

class _AddFilesAreaState extends State<AddFilesArea> {
  bool _over = false;

  bool get _phone => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _browse() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    final files = [for (final f in res?.files ?? const <PlatformFile>[]) if (f.bytes != null) (f.name, f.bytes!)];
    if (files.isNotEmpty) await widget.onFiles(files);
  }

  Future<void> _photo(ImageSource source) async {
    if (source == ImageSource.gallery) {
      final xs = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400);
      final files = [for (final x in xs) (x.name.contains('.') ? x.name : '${x.name}.jpg', await x.readAsBytes())];
      if (files.isNotEmpty) await widget.onFiles(files);
      return;
    }
    final x = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2400);
    if (x == null) return;
    await widget.onFiles([(x.name.contains('.') ? x.name : '${x.name}.jpg', await x.readAsBytes())]);
  }

  Future<void> _scan() async {
    try {
      final doc = await scanDocument();
      if (doc != null) await widget.onFiles([doc]);
    } catch (e) {
      if (mounted) showError(context, 'Couldn\'t scan: $e');
    }
  }

  Future<void> _tap() async {
    if (!_phone) return _browse();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final c = context.c;
        Widget option(String value, IconData icon, Color color, String title, String subtitle) => ListTile(
              leading: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: color),
              ),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(subtitle, style: TextStyle(color: c.muted, fontSize: 13)),
              onTap: () => Navigator.pop(context, value),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (canScanDocuments)
                option('scan', Icons.document_scanner_rounded, const Color(0xFF534AB7), 'Scan document', 'Paper to PDF, several pages at once'),
              option('camera', Icons.photo_camera_rounded, const Color(0xFF0F6E56), 'Take photo', 'Use the camera'),
              option('gallery', Icons.photo_library_rounded, const Color(0xFF993556), 'Photo library', 'Pick one or more photos'),
              option('files', Icons.folder_open_rounded, const Color(0xFF185FA5), 'Files', 'PDF, Word, Excel and more'),
            ]),
          ),
        );
      },
    );
    switch (choice) {
      case 'scan':
        await _scan();
      case 'camera':
        await _photo(ImageSource.camera);
      case 'gallery':
        await _photo(ImageSource.gallery);
      case 'files':
        await _browse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final title = widget.busy
        ? 'Adding…'
        : _over
            ? 'Drop to add'
            : _phone
                ? 'Add files'
                : 'Drop files here, or click to browse';
    final subtitle = _phone ? 'Scan a document, take a photo, or choose files' : 'Photos, PDF, Word, Excel and more. Up to 50 MB each';
    final area = Material(
      color: _over ? c.accent.withValues(alpha: 0.10) : c.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: _over ? c.accent : c.line, width: _over ? 2 : 1.2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.busy ? null : _tap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: widget.compact ? 12 : 22),
          child: widget.compact
              ? Row(children: [
                  Icon(_phone ? Icons.add_circle_outline_rounded : Icons.upload_file_rounded, color: c.accent),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_phone ? 'Add more files' : title, style: TextStyle(fontWeight: FontWeight.w600, color: c.ink))),
                  if (widget.busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                ])
              : Column(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.12), shape: BoxShape.circle),
                    child: widget.busy
                        ? Padding(padding: const EdgeInsets.all(13), child: CircularProgressIndicator(strokeWidth: 2.4, color: c.accent))
                        : Icon(_phone ? Icons.add_rounded : Icons.cloud_upload_rounded, color: c.accent, size: 26),
                  ),
                  const SizedBox(height: 10),
                  Text(title, textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: c.ink)),
                  const SizedBox(height: 2),
                  Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12.5)),
                ]),
        ),
      ),
    );
    if (_phone) return area;
    return DropTarget(
      acceptedKinds: const {DropItemKind.file},
      onEnter: (_) => setState(() => _over = true),
      onLeave: () => setState(() => _over = false),
      onDrop: (details) async {
        setState(() => _over = false);
        final files = <PickedFile>[];
        for (final item in details.items.whereType<DropFileItem>()) {
          files.add((item.name, await item.file.readAsBytes()));
        }
        if (files.isNotEmpty) await widget.onFiles(files);
      },
      child: area,
    );
  }
}
