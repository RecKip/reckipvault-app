import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../cloud/share_sync.dart';
import '../../core/scan.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../files/file_viewer.dart';

class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({super.key, required this.recordId});
  final String recordId;

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  bool _revealed = false;
  bool _uploading = false;

  Future<void> _upload(VaultRecord r, List<(String, Uint8List)> files) async {
    if (files.isEmpty) return;
    setState(() => _uploading = true);
    try {
      for (final (name, bytes) in files) {
        if (bytes.length > 50 * 1024 * 1024) {
          if (mounted) showError(context, '$name is over 50 MB and was skipped.');
          continue;
        }
        await ref.read(attachmentsRepoProvider).upload(record: r, fileName: name, bytes: bytes);
      }
      ref.invalidate(attachmentsProvider(r.id));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickFiles(VaultRecord r) async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    await _upload(r, [
      for (final f in res?.files ?? const <PlatformFile>[])
        if (f.bytes != null) (f.name, f.bytes!),
    ]);
  }

  Future<void> _takePhoto(VaultRecord r) async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2400);
    if (x == null) return;
    await _upload(r, [(x.name.contains('.') ? x.name : '${x.name}.jpg', await x.readAsBytes())]);
  }

  Future<void> _scan(VaultRecord r) async {
    try {
      final doc = await scanDocument();
      if (doc != null) await _upload(r, [doc]);
    } catch (e) {
      if (mounted) showError(context, 'Couldn\'t scan: $e');
    }
  }

  Future<void> _deleteAttachment(Attachment a) async {
    if (!await confirm(context, title: 'Delete this file?', message: a.fileName)) return;
    try {
      await ref.read(attachmentsRepoProvider).delete(a);
      ref.invalidate(attachmentsProvider(a.recordId));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteRecord(VaultRecord r) async {
    if (!await confirm(context, title: 'Delete "${r.title}"?', message: 'The record and its files will be permanently deleted.')) {
      return;
    }
    try {
      await ref.read(recordsRepoProvider).delete(r.id);
      refreshAll(ref);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = ref.watch(recordProvider(widget.recordId));
    final viewOnly = record.hasValue && ShareSync.isViewOnly(record.value!.profileId);
    return Scaffold(
      appBar: AppBar(
        actions: [
          if (record.hasValue && !viewOnly)
            IconButton(
              tooltip: record.value!.pinned ? 'Unpin' : 'Pin to top',
              icon: Icon(record.value!.pinned ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: record.value!.pinned ? const Color(0xFFE0A100) : null),
              onPressed: () async {
                await ref.read(recordsRepoProvider).setPinned(widget.recordId, !record.value!.pinned);
                ref.invalidate(recordProvider(widget.recordId));
                refreshAll(ref);
              },
            ),
          if (!viewOnly)
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () => context.push('/records/${widget.recordId}/edit'),
          ),
          if (record.hasValue && !viewOnly)
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _deleteRecord(record.value!)),
          const SizedBox(width: 6),
        ],
      ),
      body: AsyncView<VaultRecord>(
        value: record,
        onRetry: () => ref.invalidate(recordProvider(widget.recordId)),
        builder: (r) => _body(context, r),
      ),
    );
  }

  Widget _body(BuildContext context, VaultRecord r) {
    final c = context.c;
    final cat = ref.watch(categoryByIdProvider)[r.categoryId];
    final attachments = ref.watch(attachmentsProvider(r.id)).valueOrNull ?? const <Attachment>[];
    final atts = ref.read(attachmentsRepoProvider);
    final hidden = r.isSensitive && !_revealed;
    final defs = cat?.fields ?? const <FieldDef>[];
    final rows = <(String, String, FieldDef?)>[
      for (final f in defs)
        if (r.fields[f.key] != null && '${r.fields[f.key]}'.isNotEmpty) (f.label, '${r.fields[f.key]}', f),
      for (final e in r.fields.entries)
        if (!defs.any((f) => f.key == e.key)) (e.key, '${e.value}', null),
    ];
    final files = [
      for (final a in attachments)
        ViewerFile(name: a.fileName, mime: a.mimeType ?? 'application/octet-stream', load: () => atts.bytes(a.storagePath)),
    ];

    return PageBody(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
      children: [
        Row(children: [
          CategoryIcon(category: cat, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title, style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 2),
              Text([cat?.name, r.profileName].whereType<String>().join('  ·  '), style: TextStyle(color: c.muted)),
            ]),
          ),
        ]),
        if (r.expiryDate != null) ...[
          const SizedBox(height: 16),
          _ExpiryCard(record: r, category: cat),
        ],
        LayoutBuilder(builder: (context, box) {
          final detailsCol = <Widget>[
        SectionLabel(
          'Details',
          trailing: r.isSensitive
              ? TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30)),
                  onPressed: () => setState(() => _revealed = !_revealed),
                  icon: Icon(hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 18),
                  label: Text(hidden ? 'Reveal' : 'Hide'),
                )
              : null,
        ),
        Group(children: [
          if (r.issueDate != null) _FieldRow(label: 'Issued', value: fmtDate(r.issueDate), masked: false),
          for (final (label, value, def) in rows)
            _FieldRow(label: label, value: value, masked: hidden && (def?.isSecret ?? false), phone: def?.type == 'phone'),
          if (rows.isEmpty && r.issueDate == null)
            Padding(padding: const EdgeInsets.all(16), child: Text('No details yet. Tap edit to add them.', style: TextStyle(color: c.muted))),
        ]),
        if (r.notes != null) ...[
          const SectionLabel('Notes'),
          Group(padding: const EdgeInsets.all(16), children: [
            hidden ? Text('••••••••', style: TextStyle(color: c.muted)) : SelectableText(r.notes!, style: const TextStyle(height: 1.5)),
          ]),
        ],
          ];
          final filesCol = <Widget>[
        SectionLabel('Files', trailing: _uploading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : null),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (files.isNotEmpty) ...[
              Wrap(spacing: 12, runSpacing: 12, children: [
                for (var i = 0; i < files.length; i++)
                  FileThumb(
                    file: files[i],
                    onTap: () => openViewer(context, files, i),
                    onRemove: ShareSync.isViewOnly(r.profileId) ? null : () => _deleteAttachment(attachments[i]),
                  ),
              ]),
              const SizedBox(height: 14),
            ],
            if (!ShareSync.isViewOnly(r.profileId))
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (canScanDocuments)
                FilledButton.tonalIcon(
                  onPressed: _uploading ? null : () => _scan(r),
                  icon: const Icon(Icons.document_scanner_rounded),
                  label: const Text('Scan document'),
                ),
              OutlinedButton.icon(
                onPressed: _uploading ? null : () => _pickFiles(r),
                icon: const Icon(Icons.attach_file_rounded),
                label: const Text('Add files'),
              ),
              if (!kIsWeb)
                OutlinedButton.icon(
                  onPressed: _uploading ? null : () => _takePhoto(r),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: const Text('Take photo'),
                ),
            ]),
          ]),
        ),
          ];
          if (box.maxWidth < 860) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...detailsCol, ...filesCol]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: detailsCol)),
            const SizedBox(width: 24),
            Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filesCol)),
          ]);
        }),
        const SizedBox(height: 16),
        Text('Updated ${fmtDate(r.updatedAt.toLocal())}', textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 12)),
      ],
    );
  }
}

class _ExpiryCard extends StatelessWidget {
  const _ExpiryCard({required this.record, this.category});
  final VaultRecord record;
  final Category? category;

  @override
  Widget build(BuildContext context) {
    final d = record.daysLeft!;
    final verb = category?.dateVerb ?? 'Expires';
    final due = verb == 'Due';
    final (tone, icon, title) = d < 0
        ? (Tone.bad, Icons.error_rounded, due ? 'Overdue by ${-d} ${-d == 1 ? 'day' : 'days'}' : 'Expired ${-d} ${-d == 1 ? 'day' : 'days'} ago')
        : d == 0
            ? (Tone.bad, Icons.error_rounded, '$verb today')
            : d <= 30
                ? (Tone.warn, Icons.schedule_rounded, '$verb in $d ${d == 1 ? 'day' : 'days'}')
                : (Tone.good, Icons.verified_rounded, due ? 'Next due ${fmtDate(record.expiryDate)}' : 'Valid');
    final reminders = record.remindDays.isEmpty ? 'No reminders' : 'Reminders ${record.remindDays.map((x) => '${x}d').join(', ')} before';
    return NoticeBanner(icon: icon, tone: tone, title: title, subtitle: '${category?.expiryLabel ?? 'Expiry date'} ${fmtDate(record.expiryDate)}  ·  $reminders');
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.label, required this.value, required this.masked, this.phone = false});
  final String label;
  final String value;
  final bool masked;
  final bool phone;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shown = masked ? '•' * value.length.clamp(6, 12) : value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 12, color: c.muted)),
            const SizedBox(height: 2),
            Text(shown, style: TextStyle(fontSize: 15.5, color: c.ink, letterSpacing: masked ? 2 : null)),
          ]),
        ),
        if (!masked)
          IconButton(
            tooltip: 'Copy',
            icon: Icon(Icons.copy_rounded, size: 19, color: c.muted),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label copied')));
            },
          ),
      ]),
    );
  }
}
