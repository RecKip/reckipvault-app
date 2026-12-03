import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';

import '../../cloud/share_sync.dart';
import '../../core/scan.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/date_field.dart';
import '../../widgets/ui.dart';
import '../files/file_viewer.dart';

const _reminderChoices = [90, 60, 30, 14, 7, 1];

/// Create a record (profileId + categoryId) or edit one (recordId).
class RecordFormScreen extends ConsumerStatefulWidget {
  const RecordFormScreen({super.key, this.profileId, this.categoryId, this.recordId, this.presetType});

  final String? profileId;
  final String? categoryId;
  final String? recordId;

  /// Pre-selects the category's document/record type, e.g. 'Passport'.
  final String? presetType;

  @override
  ConsumerState<RecordFormScreen> createState() => _RecordFormScreenState();
}

class _RecordFormScreenState extends ConsumerState<RecordFormScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final Map<String, TextEditingController> _text = {};
  final Map<String, dynamic> _values = {};
  String? _categoryId;
  String? _profileId;
  DateTime? _issue;
  DateTime? _expiry;
  Set<int> _remind = {30, 7, 1};
  bool _sensitive = false;
  bool _loaded = false;
  bool _busy = false;

  /// Files picked on this screen, saved together with the record.
  final List<_Pending> _pending = [];

  bool get _isEdit => widget.recordId != null;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.categoryId;
    _profileId = (widget.profileId?.isEmpty ?? true) ? null : widget.profileId;
    if (widget.recordId == null) _values['record_date'] = DateTime.now().toIso8601String().substring(0, 10);
    final t = widget.presetType;
    if (t != null && t.isNotEmpty) {
      _values['document_type'] = t;
      _title.text = t;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrl(String key) =>
      _text.putIfAbsent(key, () => TextEditingController(text: _values[key]?.toString() ?? ''));

  void _fill(VaultRecord r) {
    if (_loaded) return;
    _loaded = true;
    _profileId = r.profileId;
    _categoryId = r.categoryId;
    _title.text = r.title;
    _notes.text = r.notes ?? '';
    _values.addAll(r.fields);
    _issue = r.issueDate;
    _expiry = r.expiryDate;
    _remind = r.remindDays.toSet();
    _sensitive = r.isSensitive;
  }

  Map<String, dynamic> _collectFields(Category cat) {
    final out = <String, dynamic>{};
    for (final f in cat.fields) {
      switch (f.type) {
        case 'select':
        case 'date':
          if (_values[f.key] != null) out[f.key] = _values[f.key];
        case 'number':
          final t = _ctrl(f.key).text.trim();
          if (t.isNotEmpty) out[f.key] = num.tryParse(t) ?? t;
        default:
          final t = _ctrl(f.key).text.trim();
          if (t.isNotEmpty) out[f.key] = t;
      }
    }
    return out;
  }

  Future<void> _uploadPending(VaultRecord r) async {
    final atts = ref.read(attachmentsRepoProvider);
    for (final f in _pending) {
      await atts.upload(record: r, fileName: f.name, bytes: f.bytes);
    }
    _pending.clear();
  }

  void _addPending(String name, Uint8List bytes) {
    if (bytes.length > 50 * 1024 * 1024) {
      showError(context, '$name is over 50 MB and was skipped.');
      return;
    }
    final header = bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
    setState(() => _pending.add(_Pending(name, bytes, lookupMimeType(name, headerBytes: header) ?? 'application/octet-stream')));
  }

  Future<void> _pickFiles() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    for (final f in res?.files ?? const <PlatformFile>[]) {
      if (f.bytes != null) _addPending(f.name, f.bytes!);
    }
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final x = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 2400);
    if (x == null) return;
    final name = x.name.contains('.') ? x.name : '${x.name}.jpg';
    _addPending(name, await x.readAsBytes());
  }

  Future<void> _scan() async {
    try {
      final doc = await scanDocument();
      if (doc != null) _addPending(doc.$1, doc.$2);
    } catch (e) {
      if (mounted) showError(context, 'Couldn\'t scan: $e');
    }
  }

  Future<void> _deleteExisting(Attachment a) async {
    if (!await confirm(context, title: 'Delete this file?', message: a.fileName)) return;
    await ref.read(attachmentsRepoProvider).delete(a);
    ref.invalidate(attachmentsProvider(a.recordId));
  }

  Future<void> _save(Category cat) async {
    if (_profileId == null) {
      showError(context, 'Choose who this record is for.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final values = VaultRecord.editable(
      profileId: _profileId!,
      categoryId: cat.id,
      title: _title.text,
      fields: _collectFields(cat),
      issueDate: _issue,
      expiryDate: _expiry,
      remindDays: _remind.toList()..sort((a, b) => b.compareTo(a)),
      isSensitive: _sensitive || cat.fields.any((f) => f.isSecret && _ctrl(f.key).text.trim().isNotEmpty),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    );
    final repo = ref.read(recordsRepoProvider);
    try {
      if (_isEdit) {
        await repo.update(widget.recordId!, values);
        await _uploadPending(await repo.get(widget.recordId!));
        refreshAll(ref);
        if (mounted) context.pop();
      } else {
        final r = await repo.create(values);
        await _uploadPending(r);
        refreshAll(ref);
        if (mounted) context.pushReplacement('/records/${r.id}');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final r = ref.watch(recordProvider(widget.recordId!));
      if (r.hasValue) _fill(r.value!);
      if (!r.hasValue) return Scaffold(appBar: AppBar(), body: AsyncView(value: r, builder: (_) => const SizedBox()));
    }

    final cats = ref.watch(categoriesProvider);
    return cats.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text(friendlyError(e)))),
      data: (list) {
        final cat = list.firstWhere((c) => c.id == _categoryId, orElse: () => list.last);
        _categoryId ??= cat.id;
        final existing = _isEdit ? (ref.watch(attachmentsProvider(widget.recordId!)).valueOrNull ?? const <Attachment>[]) : const <Attachment>[];
        final atts = ref.read(attachmentsRepoProvider);
        final viewFiles = <ViewerFile>[
          for (final a in existing)
            ViewerFile(name: a.fileName, mime: a.mimeType ?? 'application/octet-stream', load: () => atts.bytes(a.storagePath)),
          for (final p in _pending) ViewerFile(name: p.name, mime: p.mime, load: () async => p.bytes),
        ];
        final c = context.c;
        Widget card(List<Widget> children) => Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 14), children[i]],
              ]),
            );

        return Scaffold(
          appBar: AppBar(
            title: Text(_isEdit ? 'Edit record' : 'New record'),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 16)),
                  onPressed: _busy ? null : () => _save(cat),
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Save'),
                ),
              ),
            ],
          ),
          body: Form(
            key: _form,
            child: PageBody(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
              children: [
                // Who it belongs to: you, family members or a group
                _OwnerPicker(
                  selected: _profileId,
                  onChanged: (id) => setState(() => _profileId = id),
                ),
                SectionLabel('Type of record',
                    trailing: TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
                      onPressed: () => context.push('/settings/categories'),
                      child: const Text('Manage'),
                    )),
                // Category picker: two rows of coloured tiles, scrolling sideways
                SizedBox(
                  height: 2 * 92 + 8,
                  child: GridView.builder(
                    scrollDirection: Axis.horizontal,
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 92 / 100,
                    ),
                    itemCount: list.length,
                    itemBuilder: (context, i) => _CategoryChoice(
                      category: list[i],
                      selected: list[i].id == cat.id,
                      onTap: () => setState(() => _categoryId = list[i].id),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ColorHero(
                  color: hexColor(cat.color),
                  icon: categoryIcon(cat.icon),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: hexColor(cat.color), borderRadius: BorderRadius.circular(14)),
                      child: Icon(categoryIcon(cat.icon), color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(cat.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        Text(
                          [
                            if (cat.fields.isNotEmpty) '${cat.fields.length} ${cat.fields.length == 1 ? 'detail' : 'details'}',
                            cat.expiryLabel,
                            'files',
                          ].join('  ·  '),
                          style: TextStyle(color: c.muted, fontSize: 13),
                        ),
                      ]),
                    ),
                  ]),
                ),
                const SectionLabel('Details'),
                card([
                  FieldGrid(children: [
                    TextFormField(
                      controller: _title,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(labelText: 'Title', hintText: _titleHint(cat.key)),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a title' : null,
                    ),
                    for (final f in cat.fields) _fieldInput(f),
                  ]),
                ]),
                SectionLabel('Files', trailing: viewFiles.isEmpty ? null : Text('${viewFiles.length}', style: TextStyle(color: c.muted, fontWeight: FontWeight.w600))),
                card([
                  if (viewFiles.isNotEmpty)
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      for (var i = 0; i < viewFiles.length; i++)
                        FileThumb(
                          file: viewFiles[i],
                          size: 92,
                          pending: i >= existing.length,
                          onTap: () => openViewer(context, viewFiles, i),
                          onRemove: i < existing.length
                              ? () => _deleteExisting(existing[i])
                              : () => setState(() => _pending.removeAt(i - existing.length)),
                        ),
                    ]),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (canScanDocuments)
                      FilledButton.tonalIcon(
                        onPressed: _scan,
                        icon: const Icon(Icons.document_scanner_rounded),
                        label: const Text('Scan document'),
                      ),
                    OutlinedButton.icon(onPressed: _pickFiles, icon: const Icon(Icons.attach_file_rounded), label: const Text('Add files')),
                    if (!kIsWeb) ...[
                      OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_rounded),
                        label: const Text('Take photo'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _pickPhoto(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_rounded),
                        label: const Text('Gallery'),
                      ),
                    ],
                  ]),
                  if (viewFiles.isEmpty)
                    Text('Scan paper documents to PDF, or add photos, PDFs, Word and Excel files.', style: TextStyle(color: c.muted, fontSize: 13)),
                ]),
                const SectionLabel('Dates and reminders'),
                card([
                  Row(children: [
                    Expanded(child: DateField(label: 'Issue date', value: _issue, onChanged: (d) => setState(() => _issue = d))),
                    const SizedBox(width: 12),
                    Expanded(child: DateField(label: cat.expiryLabel, value: _expiry, onChanged: (d) => setState(() => _expiry = d))),
                  ]),
                  if (_expiry != null)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(cat.dateVerb == 'Expires' ? 'Remind me before it expires' : 'Remind me before: ${cat.expiryLabel.toLowerCase()}', style: TextStyle(color: c.muted, fontSize: 13)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final d in _reminderChoices)
                          FilterChip(
                            label: Text(d == 1 ? '1 day' : '$d days'),
                            selected: _remind.contains(d),
                            labelStyle: TextStyle(color: _remind.contains(d) ? c.onAccent : c.ink, fontWeight: _remind.contains(d) ? FontWeight.w600 : null),
                            onSelected: (on) => setState(() => on ? _remind.add(d) : _remind.remove(d)),
                          ),
                      ]),
                    ]),
                ]),
                const SectionLabel('Notes and privacy'),
                card([
                  TextFormField(controller: _notes, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Notes')),
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Sensitive', style: TextStyle(fontWeight: FontWeight.w600)),
                        Text('Hide details until you tap to reveal', style: TextStyle(color: c.muted, fontSize: 13)),
                      ]),
                    ),
                    Switch(value: _sensitive, onChanged: (v) => setState(() => _sensitive = v)),
                  ]),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _fieldInput(FieldDef f) {
    switch (f.type) {
      case 'select':
        final v = _values[f.key] as String?;
        return DropdownButtonFormField<String>(
          value: f.options.contains(v) ? v : null,
          decoration: InputDecoration(labelText: f.label),
          items: [for (final o in f.options) DropdownMenuItem(value: o, child: Text(o))],
          onChanged: (v) => setState(() {
            _values[f.key] = v;
            // Name the record after its type if the title is still empty.
            if (v != null && v != 'Other' && _title.text.trim().isEmpty &&
                (f.key == 'document_type' || f.key == 'record_type')) {
              _title.text = v;
            }
          }),
        );
      case 'date':
        final raw = _values[f.key] as String?;
        return DateField(
          label: f.label,
          value: raw == null ? null : DateTime.tryParse(raw),
          onChanged: (d) => setState(() => _values[f.key] = d?.toIso8601String().substring(0, 10)),
        );
      case 'number':
        return TextFormField(
          controller: _ctrl(f.key),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(labelText: f.label),
        );
      case 'multiline':
        return TextFormField(controller: _ctrl(f.key), maxLines: 3, decoration: InputDecoration(labelText: f.label));
      case 'phone':
        return TextFormField(
          controller: _ctrl(f.key),
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: f.label),
        );
      case 'secret':
        return _SecretField(controller: _ctrl(f.key), label: f.label);
      default:
        return TextFormField(controller: _ctrl(f.key), decoration: InputDecoration(labelText: f.label));
    }
  }

  String _titleHint(String key) => switch (key) {
        'identity' => 'National ID card',
        'medical' => 'Blood test results',
        'driving' => 'Driving licence',
        'vehicle' => 'Registration book',
        'insurance' => 'Health insurance',
        'travel' => 'Work visa',
        'education' => 'BS Computer Science degree',
        'bank' => 'Main current account',
        'phone' => 'Personal mobile',
        'card' => 'Visa debit card',
        'utility' => 'Electricity bill',
        'subscription' => 'Netflix',
        'membership' => 'Gym membership',
        'tax' => 'Tax return 2026',
        'pet' => 'Rabies vaccination',
        'email' => 'Personal Gmail',
        'login' => 'Online banking',
        'wifi' => 'Home Wi-Fi',
        _ => 'Give it a short name',
      };
}

class _SecretField extends StatefulWidget {
  const _SecretField({required this.controller, required this.label});
  final TextEditingController controller;
  final String label;

  @override
  State<_SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<_SecretField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: !_show,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: widget.label,
          suffixIcon: IconButton(
            tooltip: _show ? 'Hide' : 'Show',
            icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
      );
}

class _Pending {
  _Pending(this.name, this.bytes, this.mime);
  final String name;
  final Uint8List bytes;
  final String mime;
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({required this.category, required this.selected, required this.onTap});
  final Category category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = hexColor(category.color);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: selected ? Color.alphaBlend(col.withValues(alpha: dark ? 0.3 : 0.14), c.surface) : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? col : c.line, width: selected ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(children: [
          Center(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected ? col : col.withValues(alpha: dark ? 0.25 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(categoryIcon(category.icon), color: selected ? Colors.white : col, size: 21),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(category.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, height: 1.2, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: c.ink)),
              ),
            ]),
          ),
          if (selected)
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                padding: const EdgeInsets.all(2),
                child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
              ),
            ),
        ]),
      ),
    );
  }
}

class _OwnerPicker extends ConsumerWidget {
  const _OwnerPicker({required this.selected, required this.onChanged});
  final String? selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final meId = ProfilesRepository.meId;
    final all = [
      for (final p in ref.watch(profilesProvider).valueOrNull ?? const <Profile>[])
        if (!ShareSync.isViewOnly(p.id)) p, // view-only shared profiles can't take new records
    ]..sort((a, b) {
        int rank(Profile p) => p.id == meId ? 0 : (p.isGroup ? 2 : 1);
        return rank(a).compareTo(rank(b));
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('For',
          trailing: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
            onPressed: () => context.push('/profiles/new'),
            child: const Text('New person'),
          )),
      SizedBox(
        height: 96,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final p in all)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: p.id == selected ? c.accentSoft : c.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: p.id == selected ? c.accent : c.line, width: p.id == selected ? 1.5 : 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onChanged(p.id),
                  child: SizedBox(
                    width: 84,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      PersonAvatar(profile: p, radius: 20),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          p.id == meId ? 'Me' : (p.isGroup ? p.fullName : p.fullName.split(' ').first),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: p.id == selected ? FontWeight.w600 : FontWeight.w500),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    ]);
  }
}
