import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

const _colors = [
  '#534AB7', '#3C3489', '#185FA5', '#378ADD', '#0F6E56', '#3B6D11', '#639922',
  '#BA7517', '#854F0B', '#D85A30', '#993556', '#C52828', '#5F5E5A', '#444441',
];

const _dateLabels = ['Expiry date', 'Next due date', 'Renewal date', 'Valid until', 'Card expiry', 'Filing deadline', 'Next appointment'];

const fieldTypes = {
  'text': 'Text',
  'multiline': 'Long text',
  'number': 'Number',
  'date': 'Date',
  'select': 'Choice list',
  'secret': 'Hidden (number, password)',
  'phone': 'Phone number',
};

IconData fieldTypeIcon(String t) => switch (t) {
      'multiline' => Icons.notes_rounded,
      'number' => Icons.pin_rounded,
      'date' => Icons.event_rounded,
      'select' => Icons.list_rounded,
      'secret' => Icons.lock_rounded,
      'phone' => Icons.phone_rounded,
      _ => Icons.short_text_rounded,
    };

/// Create (categoryId == null) or edit a record type and its fields.
class CategoryEditorScreen extends ConsumerStatefulWidget {
  const CategoryEditorScreen({super.key, this.categoryId});
  final String? categoryId;

  @override
  ConsumerState<CategoryEditorScreen> createState() => _CategoryEditorScreenState();
}

class _CategoryEditorScreenState extends ConsumerState<CategoryEditorScreen> {
  final _name = TextEditingController();
  final _dateLabel = TextEditingController(text: 'Expiry date');
  String _icon = 'folder';
  String _color = _colors.first;
  List<FieldDef> _fields = [];
  bool _builtIn = false;
  bool _loaded = false;
  bool _busy = false;

  bool get _isEdit => widget.categoryId != null;

  @override
  void dispose() {
    _name.dispose();
    _dateLabel.dispose();
    super.dispose();
  }

  void _fill(Category c) {
    if (_loaded) return;
    _loaded = true;
    _name.text = c.name;
    _dateLabel.text = c.expiryLabel;
    _icon = c.icon;
    _color = c.color;
    _fields = [...c.fields];
    _builtIn = c.builtIn;
  }

  String _uniqueKey(String label) {
    var base = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
    if (base.isEmpty) base = 'field';
    var key = base;
    var n = 2;
    while (_fields.any((f) => f.key == key)) {
      key = '${base}_${n++}';
    }
    return key;
  }

  Future<void> _editField([int? index]) async {
    final existing = index == null ? null : _fields[index];
    final result = await showModalBottomSheet<FieldDef>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FieldSheet(field: existing),
    );
    if (result == null) return;
    setState(() {
      if (index == null) {
        _fields.add(FieldDef(key: _uniqueKey(result.label), label: result.label, type: result.type, options: result.options));
      } else {
        // Keep the key so values already saved on records still show.
        _fields[index] = FieldDef(key: existing!.key, label: result.label, type: result.type, options: result.options);
      }
    });
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showError(context, 'Give this type a name.');
      return;
    }
    setState(() => _busy = true);
    final values = {
      'name': _name.text.trim(),
      'icon': _icon,
      'color': _color,
      'expiry_label': _dateLabel.text.trim().isEmpty ? 'Expiry date' : _dateLabel.text.trim(),
      'field_schema': [for (final f in _fields) f.toMap()],
    };
    final repo = ref.read(categoriesRepoProvider);
    try {
      if (_isEdit) {
        await repo.update(widget.categoryId!, values);
      } else {
        await repo.create(values);
      }
      refreshAll(ref);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final repo = ref.read(categoriesRepoProvider);
    final used = repo.usage(widget.categoryId!);
    final ok = await confirm(
      context,
      title: 'Delete "${_name.text}"?',
      message: used == 0
          ? 'No records use this type.'
          : '$used ${used == 1 ? 'record uses' : 'records use'} this type. ${used == 1 ? 'It' : 'They'} will move to "Other", with all details and files kept.',
    );
    if (!ok) return;
    await repo.delete(widget.categoryId!);
    refreshAll(ref);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final cat = ref.watch(categoriesProvider).valueOrNull?.where((x) => x.id == widget.categoryId).firstOrNull;
      if (cat == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
      _fill(cat);
    }
    final c = context.c;
    final col = hexColor(_color);

    Widget card(List<Widget> children) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );

    final look = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: IconTile(icon: categoryIcon(_icon), color: col, size: 72)),
      const SizedBox(height: 16),
      card([
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name', hintText: 'Gym memberships, Vehicle loans…'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        TextField(controller: _dateLabel, decoration: const InputDecoration(labelText: 'What the date means', hintText: 'Expiry date')),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final l in _dateLabels)
            ChoiceChip(label: Text(l), selected: _dateLabel.text == l, onSelected: (_) => setState(() => _dateLabel.text = l)),
        ]),
      ]),
      const SectionLabel('Colour'),
      card([
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final h in _colors)
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => setState(() => _color = h),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: hexColor(h),
                  shape: BoxShape.circle,
                  border: Border.all(color: _color == h ? c.ink : Colors.transparent, width: 3),
                ),
              ),
            ),
        ]),
      ]),
      const SectionLabel('Icon'),
      card([
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in categoryIcons.entries)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _icon = e.key),
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _icon == e.key ? col.withValues(alpha: 0.15) : c.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _icon == e.key ? col : Colors.transparent, width: 1.5),
                ),
                child: Icon(e.value, color: _icon == e.key ? col : c.muted, size: 22),
              ),
            ),
        ]),
      ]),
    ]);

    final fields = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('Fields  ·  ${_fields.length}'),
      Text('Every record of this type has a title, dates, files and notes. Add the extra details you want to keep.',
          style: TextStyle(color: c.muted, fontSize: 13)),
      const SizedBox(height: 10),
      if (_fields.isNotEmpty)
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          proxyDecorator: (child, _, __) => Material(color: Colors.transparent, elevation: 6, borderRadius: BorderRadius.circular(14), child: child),
          onReorder: (a, b) => setState(() {
            if (b > a) b -= 1;
            _fields.insert(b, _fields.removeAt(a));
          }),
          children: [
            for (var i = 0; i < _fields.length; i++)
              Padding(
                key: ValueKey(_fields[i].key),
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: c.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _editField(i),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
                      child: Row(children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.drag_indicator_rounded, color: c.muted)),
                        ),
                        Icon(fieldTypeIcon(_fields[i].type), size: 20, color: c.accent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_fields[i].label, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              _fields[i].type == 'select'
                                  ? 'Choice list: ${_fields[i].options.join(', ')}'
                                  : fieldTypes[_fields[i].type] ?? _fields[i].type,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: c.muted, fontSize: 12.5),
                            ),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Remove field',
                          icon: Icon(Icons.remove_circle_outline_rounded, color: c.bad),
                          onPressed: () => setState(() => _fields.removeAt(i)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ],
        ),
      OutlinedButton.icon(onPressed: () => _editField(), icon: const Icon(Icons.add_rounded), label: const Text('Add field')),
      if (_isEdit && widget.categoryId != CategoriesRepository.otherId) ...[
        const SizedBox(height: 28),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: c.bad),
          onPressed: _delete,
          icon: const Icon(Icons.delete_outline_rounded),
          label: Text(_builtIn ? 'Delete this built-in type' : 'Delete this type'),
        ),
      ],
    ]);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit type' : 'New type'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 16)),
              onPressed: _busy ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: PageBody(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
        children: [
          LayoutBuilder(builder: (context, box) {
            if (box.maxWidth < 860) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [look, const SizedBox(height: 8), fields]);
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: look),
              const SizedBox(width: 28),
              Expanded(child: fields),
            ]);
          }),
        ],
      ),
    );
  }
}

/// Add or edit one field: label, type and (for choice lists) options.
class _FieldSheet extends StatefulWidget {
  const _FieldSheet({this.field});
  final FieldDef? field;

  @override
  State<_FieldSheet> createState() => _FieldSheetState();
}

class _FieldSheetState extends State<_FieldSheet> {
  late final _label = TextEditingController(text: widget.field?.label ?? '');
  late final _options = TextEditingController(text: widget.field?.options.join('\n') ?? '');
  late String _type = widget.field?.type ?? 'text';
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _options.dispose();
    super.dispose();
  }

  void _done() {
    final label = _label.text.trim();
    final options = _options.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (label.isEmpty) return setState(() => _error = 'Give the field a name.');
    if (_type == 'select' && options.length < 2) return setState(() => _error = 'Add at least two choices, one per line.');
    Navigator.pop(context, FieldDef(key: '', label: label, type: _type, options: _type == 'select' ? options : const []));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.field == null ? 'Add field' : 'Edit field', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          TextField(
            controller: _label,
            autofocus: widget.field == null,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Field name', hintText: 'Policy number, Plan, Branch…'),
          ),
          const SizedBox(height: 14),
          Text('Type', style: TextStyle(color: c.muted, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in fieldTypes.entries)
              ChoiceChip(
                avatar: Icon(fieldTypeIcon(e.key), size: 16, color: _type == e.key ? c.onAccent : c.muted),
                label: Text(e.value),
                selected: _type == e.key,
                onSelected: (_) => setState(() => _type = e.key),
              ),
          ]),
          if (_type == 'secret')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Shown as dots until you tap Reveal, and left out of share files unless you choose to include sensitive details.',
                  style: TextStyle(color: c.muted, fontSize: 13)),
            ),
          if (_type == 'select') ...[
            const SizedBox(height: 14),
            TextField(
              controller: _options,
              minLines: 3,
              maxLines: 8,
              decoration: const InputDecoration(labelText: 'Choices', hintText: 'One per line'),
            ),
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: c.bad))),
          const SizedBox(height: 18),
          FilledButton(onPressed: _done, child: Text(widget.field == null ? 'Add field' : 'Done')),
        ]),
      ),
    );
  }
}
