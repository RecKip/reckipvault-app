import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/date_field.dart';

const _reminderChoices = [90, 60, 30, 14, 7, 1];

/// Create a record (profileId + categoryId) or edit one (recordId).
class RecordFormScreen extends ConsumerStatefulWidget {
  const RecordFormScreen({super.key, this.profileId, this.categoryId, this.recordId, this.presetType})
      : assert(recordId != null || profileId != null);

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

  bool get _isEdit => widget.recordId != null;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.categoryId;
    _profileId = widget.profileId;
    final t = widget.presetType;
    if (t != null && t.isNotEmpty) {
      _values['document_type'] = t;
      _title.text = t == 'National ID (CNIC)' ? 'CNIC' : t;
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

  Future<void> _save(Category cat) async {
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
        refreshAll(ref);
        if (mounted) context.pop();
      } else {
        final r = await repo.create(values);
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
        return Scaffold(
          appBar: AppBar(
            title: Text(_isEdit ? 'Edit record' : 'New ${cat.name.toLowerCase()} record'),
            actions: [TextButton(onPressed: _busy ? null : () => _save(cat), child: const Text('Save'))],
          ),
          body: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<String>(
                  value: cat.id,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final c in list)
                      DropdownMenuItem(
                        value: c.id,
                        child: Row(children: [CategoryIcon(category: c, size: 24), const SizedBox(width: 10), Text(c.name)]),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(labelText: 'Title', hintText: _titleHint(cat.key)),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Give it a title' : null,
                ),
                for (final f in cat.fields) ...[
                  const SizedBox(height: 12),
                  _fieldInput(f),
                ],
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(child: DateField(label: 'Issue date', value: _issue, onChanged: (d) => setState(() => _issue = d))),
                  const SizedBox(width: 12),
                  Expanded(child: DateField(label: 'Expiry date', value: _expiry, onChanged: (d) => setState(() => _expiry = d))),
                ]),
                if (_expiry != null) ...[
                  const SizedBox(height: 12),
                  Text('Remind me before expiry', style: Theme.of(context).textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, children: [
                    for (final d in _reminderChoices)
                      FilterChip(
                        label: Text(d == 1 ? '1 day' : '$d days'),
                        selected: _remind.contains(d),
                        onSelected: (on) => setState(() => on ? _remind.add(d) : _remind.remove(d)),
                      ),
                  ]),
                ],
                const SizedBox(height: 12),
                TextFormField(controller: _notes, maxLines: 4, decoration: const InputDecoration(labelText: 'Notes')),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sensitive'),
                  subtitle: const Text('Hide details until you tap to reveal'),
                  value: _sensitive,
                  onChanged: (v) => setState(() => _sensitive = v),
                ),
                if (!_isEdit)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('You can attach photos and files after saving.',
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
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
        'medical' => 'Blood test — Chughtai Lab',
        'driving' => 'Driving licence',
        'vehicle' => 'Registration book',
        'insurance' => 'Health insurance 2027',
        'travel' => 'UAE visit visa',
        'education' => 'BS Computer Science degree',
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
