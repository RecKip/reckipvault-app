import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

const noteColors = ['#534AB7', '#0F6E56', '#185FA5', '#BA7517', '#D85A30', '#993556'];

/// Create a note (noteId == null) or edit one. A note with a reminder
/// shows up on the Reminders tab and as a phone notification.
class NoteEditorScreen extends ConsumerStatefulWidget {
  const NoteEditorScreen({super.key, this.noteId, this.profileId, this.withReminder = false});
  final String? noteId;
  final String? profileId;
  final bool withReminder;

  @override
  ConsumerState<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends ConsumerState<NoteEditorScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String? _profileId;
  String? _recordId;
  String? _color;
  bool _pinned = false;
  bool _done = false;
  DateTime? _remindAt;
  bool _loaded = false;
  bool _busy = false;

  bool get _isEdit => widget.noteId != null;

  @override
  void initState() {
    super.initState();
    _profileId = widget.profileId;
    if (widget.withReminder) {
      final t = DateTime.now().add(const Duration(days: 1));
      _remindAt = DateTime(t.year, t.month, t.day, 9);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _fill(Note n) {
    if (_loaded) return;
    _loaded = true;
    _title.text = n.title;
    _body.text = n.body;
    _profileId = n.profileId;
    _recordId = n.recordId;
    _color = n.color;
    _pinned = n.isPinned;
    _done = n.isDone;
    _remindAt = n.remindAt;
  }

  Future<void> _pickReminder() async {
    final now = DateTime.now();
    final base = _remindAt ?? DateTime(now.year, now.month, now.day + 1, 9);
    final date = await showDatePicker(
      context: context,
      initialDate: base.isBefore(now) ? now : base,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 30),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (time == null) return;
    setState(() {
      _remindAt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      _done = false;
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty && _body.text.trim().isEmpty) {
      showError(context, 'Write a title or some text first.');
      return;
    }
    setState(() => _busy = true);
    final values = Note.editable(
      title: _title.text,
      body: _body.text,
      profileId: _profileId,
      recordId: _profileId == null ? null : _recordId,
      color: _color,
      isPinned: _pinned,
      remindAt: _remindAt,
      isDone: _remindAt == null ? false : _done,
    );
    final repo = ref.read(notesRepoProvider);
    try {
      if (_isEdit) {
        await repo.update(widget.noteId!, values);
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
    if (!await confirm(context, title: 'Delete note?', message: 'This can\'t be undone.')) return;
    try {
      await ref.read(notesRepoProvider).delete(widget.noteId!);
      refreshAll(ref);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final n = ref.watch(noteProvider(widget.noteId!));
      if (n.hasValue) _fill(n.value!);
      if (!n.hasValue) return Scaffold(appBar: AppBar(), body: AsyncView(value: n, builder: (_) => const SizedBox()));
    }
    final theme = Theme.of(context);
    final profiles = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Note' : (widget.withReminder ? 'New reminder' : 'New note')),
        actions: [
          IconButton(
            tooltip: _pinned ? 'Unpin' : 'Pin',
            icon: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
            onPressed: () => setState(() => _pinned = !_pinned),
          ),
          if (_isEdit)
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: _delete),
          TextButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          TextField(
            controller: _title,
            autofocus: !_isEdit,
            textCapitalization: TextCapitalization.sentences,
            style: theme.textTheme.titleLarge,
            decoration: InputDecoration(
              hintText: widget.withReminder ? 'Renew car insurance, book a dentist…' : 'Title',
              border: InputBorder.none,
            ),
          ),
          TextField(
            controller: _body,
            minLines: 6,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Write anything…', border: InputBorder.none),
          ),
          const Divider(height: 32),

          // Reminder
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(_remindAt == null ? Icons.alarm_add : Icons.alarm),
            title: Text(_remindAt == null
                ? 'Add reminder'
                : '${fmtDate(_remindAt)}, ${DateFormat.jm().format(_remindAt!)}'),
            subtitle: _remindAt != null && _remindAt!.isBefore(DateTime.now()) && !_done
                ? Text('Overdue', style: TextStyle(color: theme.colorScheme.error))
                : null,
            onTap: _pickReminder,
            trailing: _remindAt == null
                ? null
                : IconButton(
                    tooltip: 'Remove reminder',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _remindAt = null),
                  ),
          ),
          if (_remindAt != null)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Done'),
              value: _done,
              onChanged: (v) => setState(() => _done = v ?? false),
            ),

          // Person
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('about-${profiles.length}'),
            value: profiles.any((p) => p.id == _profileId) ? _profileId : '',
            decoration: const InputDecoration(labelText: 'About', prefixIcon: Icon(Icons.person_outline)),
            items: [
              const DropdownMenuItem(value: '', child: Text('Just me (private)')),
              for (final p in profiles) DropdownMenuItem(value: p.id, child: Text(p.fullName)),
            ],
            onChanged: (v) => setState(() {
              _profileId = (v == null || v.isEmpty) ? null : v;
              _recordId = null;
            }),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _profileId == null
                  ? 'Only you can see this note.'
                  : 'Anyone this person is shared with can see this note.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),

          // Colour
          const SizedBox(height: 20),
          Wrap(spacing: 10, children: [
            _ColorDot(color: null, selected: _color == null, onTap: () => setState(() => _color = null)),
            for (final c in noteColors)
              _ColorDot(color: c, selected: _color == c, onTap: () => setState(() => _color = c)),
          ]),
        ],
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.selected, required this.onTap});
  final String? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color == null ? scheme.surfaceContainerHighest : hexColor(color!);
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? scheme.onSurface : Colors.transparent, width: 2),
        ),
        child: color == null ? Icon(Icons.format_color_reset, size: 16, color: scheme.onSurfaceVariant) : null,
      ),
    );
  }
}
