import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/file_actions.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({super.key, required this.recordId});
  final String recordId;

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  bool _revealed = false;
  bool _uploading = false;

  Future<void> _pickFiles(VaultRecord r) async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    if (res == null) return;
    await _uploadAll(r, [
      for (final f in res.files)
        if (f.bytes != null) (f.name, f.bytes!),
    ]);
  }

  Future<void> _takePhoto(VaultRecord r) async {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 85, maxWidth: 2400);
    if (x == null) return;
    await _uploadAll(r, [(x.name, await x.readAsBytes())]);
  }

  Future<void> _uploadAll(VaultRecord r, List<(String, Uint8List)> files) async {
    if (files.isEmpty) return;
    setState(() => _uploading = true);
    final repo = ref.read(attachmentsRepoProvider);
    try {
      for (final (name, bytes) in files) {
        if (bytes.length > 50 * 1024 * 1024) {
          if (mounted) showError(context, '$name is over 50 MB and was skipped.');
          continue;
        }
        await repo.upload(record: r, fileName: name, bytes: bytes);
      }
      ref.invalidate(attachmentsProvider(r.id));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _open(Attachment a) async {
    try {
      final bytes = await ref.read(attachmentsRepoProvider).bytes(a.storagePath);
      if (!mounted) return;
      if (a.isImage) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: Text(a.fileName, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: 'Save or share',
                    icon: const Icon(Icons.ios_share),
                    onPressed: () => saveOrShareFile(bytes, a.fileName, a.mimeType ?? 'image/jpeg'),
                  ),
                ],
              ),
              body: InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(bytes))),
            ),
          ),
        );
      } else {
        await saveOrShareFile(bytes, a.fileName, a.mimeType ?? 'application/octet-stream');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _deleteAttachment(Attachment a) async {
    if (!await confirm(context, title: 'Delete file?', message: a.fileName)) return;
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
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/records/${widget.recordId}/edit'),
          ),
          if (record.hasValue)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteRecord(record.value!),
            ),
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
    final theme = Theme.of(context);
    final cat = ref.watch(categoryByIdProvider)[r.categoryId];
    final attachments = ref.watch(attachmentsProvider(r.id));
    final hidden = r.isSensitive && !_revealed;
    final fieldDefs = cat?.fields ?? const <FieldDef>[];
    final rows = <(String, String, bool)>[
      for (final f in fieldDefs)
        if (r.fields[f.key] != null && '${r.fields[f.key]}'.isNotEmpty) (f.label, '${r.fields[f.key]}', f.isSecret),
      // values for fields no longer in the template
      for (final e in r.fields.entries)
        if (!fieldDefs.any((f) => f.key == e.key)) (e.key, '${e.value}', false),
      if (r.issueDate != null) ('Issued', fmtDate(r.issueDate), false),
      if (r.expiryDate != null) ('Expires', fmtDate(r.expiryDate), false),
      if (r.expiryDate != null && r.remindDays.isNotEmpty)
        ('Reminders', r.remindDays.map((d) => '$d d').join(', '), false),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Row(children: [
          CategoryIcon(category: cat, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title, style: theme.textTheme.titleLarge),
              Text([cat?.name, r.profileName].whereType<String>().join(' · '),
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ]),
        if (r.expiryDate != null) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: ExpiryBadge(record: r)),
        ],
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              if (r.isSensitive)
                ListTile(
                  dense: true,
                  leading: Icon(hidden ? Icons.lock_outline : Icons.lock_open_outlined),
                  title: Text(hidden ? 'Sensitive details hidden' : 'Showing sensitive details'),
                  trailing: TextButton(
                    onPressed: () => setState(() => _revealed = !_revealed),
                    child: Text(hidden ? 'Reveal' : 'Hide'),
                  ),
                ),
              for (final (label, value, secret) in rows)
                _FieldRow(label: label, value: value, masked: secret && hidden),
              if (rows.isEmpty) const ListTile(title: Text('No details yet')),
            ]),
          ),
        ),
        if (r.notes != null) ...[
          const SizedBox(height: 16),
          Text('Notes', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          hidden ? const Text('•••••••') : SelectableText(r.notes!),
        ],
        const SizedBox(height: 24),
        Row(children: [
          Expanded(child: Text('Attachments', style: theme.textTheme.titleSmall)),
          if (_uploading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 8),
        AsyncView<List<Attachment>>(
          value: attachments,
          onRetry: () => ref.invalidate(attachmentsProvider(r.id)),
          builder: (list) => Column(children: [
            for (final a in list)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(a.isImage
                      ? Icons.image_outlined
                      : a.isPdf
                          ? Icons.picture_as_pdf_outlined
                          : Icons.insert_drive_file_outlined),
                  title: Text(a.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${a.sizeLabel} · ${fmtDate(a.createdAt)}'),
                  onTap: () => _open(a),
                  trailing: IconButton(
                    tooltip: 'Delete file',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteAttachment(a),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: _uploading ? null : () => _pickFiles(r),
            icon: const Icon(Icons.upload_file),
            label: const Text('Upload files'),
          ),
          if (!kIsWeb)
            OutlinedButton.icon(
              onPressed: _uploading ? null : () => _takePhoto(r),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Take photo'),
            ),
        ]),
      ],
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.label, required this.value, required this.masked});
  final String label;
  final String value;
  final bool masked;

  @override
  Widget build(BuildContext context) {
    final shown = masked ? '•' * (value.length.clamp(4, 10)) : value;
    return ListTile(
      dense: true,
      title: Text(label, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      subtitle: Text(shown, style: Theme.of(context).textTheme.bodyLarge),
      trailing: masked
          ? null
          : IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label copied')));
              },
            ),
    );
  }
}
