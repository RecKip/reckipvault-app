import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  String _query = '';
  String? _profileFilter; // null = everyone, '' = personal only

  @override
  Widget build(BuildContext context) {
    final notes = ref.watch(notesProvider);
    final profiles = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Notes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(
          _profileFilter == null || _profileFilter!.isEmpty ? '/notes/new' : '/notes/new?profile=$_profileFilter',
        ),
        icon: const Icon(Icons.edit_note),
        label: const Text('New note'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search notes',
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              _chip('All', null),
              _chip('Personal', ''),
              for (final p in profiles) _chip(p.fullName.split(' ').first, p.id),
            ],
          ),
        ),
        Expanded(
          child: AsyncView<List<Note>>(
            value: notes,
            onRetry: () => ref.invalidate(notesProvider),
            builder: (list) {
              final shown = list.where((n) {
                if (_profileFilter != null) {
                  if (_profileFilter!.isEmpty && n.profileId != null) return false;
                  if (_profileFilter!.isNotEmpty && n.profileId != _profileFilter) return false;
                }
                if (_query.isEmpty) return true;
                return n.title.toLowerCase().contains(_query) || n.body.toLowerCase().contains(_query);
              }).toList();
              if (shown.isEmpty) {
                return EmptyState(
                  icon: Icons.sticky_note_2_outlined,
                  title: list.isEmpty ? 'Write your first note' : 'No matching notes',
                  body: 'Jot down anything: doctor advice, renewal steps, account details to remember.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => refreshAll(ref),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                  itemCount: shown.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: NoteCard(note: shown[i]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _chip(String label, String? value) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label),
          selected: _profileFilter == value,
          onSelected: (_) => setState(() => _profileFilter = value),
        ),
      );
}

/// Note preview used on the Notes tab and on a person's page.
class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.note, this.showPerson = true});
  final Note note;
  final bool showPerson;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = note.color == null ? null : hexColor(note.color!);
    final preview = note.title.trim().isEmpty ? note.body.split('\n').skip(1).join(' ') : note.body;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: accent?.withValues(alpha: 0.10),
      child: InkWell(
        onTap: () => context.push('/notes/${note.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (note.isPinned) ...[
                Icon(Icons.push_pin, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(note.displayTitle,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
              ),
            ]),
            if (preview.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(preview.trim(), maxLines: 3, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (showPerson && note.profileName != null)
                _Meta(icon: Icons.person_outline, text: note.profileName!),
              if (note.remindAt != null)
                _Meta(
                  icon: note.isDone ? Icons.alarm_on : Icons.alarm,
                  text: '${fmtDate(note.remindAt)}, ${DateFormat.jm().format(note.remindAt!)}${note.isDone ? ' · done' : ''}',
                ),
              _Meta(icon: Icons.schedule, text: 'Edited ${fmtDate(note.updatedAt.toLocal())}'),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: c),
      const SizedBox(width: 4),
      Text(text, style: TextStyle(fontSize: 12, color: c)),
    ]);
  }
}
