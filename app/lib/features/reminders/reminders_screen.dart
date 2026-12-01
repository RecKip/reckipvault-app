import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

enum _Filter { all, documents, notes }

/// One row on the timeline: a document expiry or a note reminder.
class _Item {
  final DateTime date;
  final VaultRecord? record;
  final Note? note;
  const _Item.record(this.date, VaultRecord this.record) : note = null;
  const _Item.note(this.date, Note this.note) : record = null;
}

class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(allRecordsProvider);
    final notes = ref.watch(notesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Reminders')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/notes/new?reminder=1'),
        icon: const Icon(Icons.add_alarm),
        label: const Text('Add reminder'),
      ),
      body: AsyncView<List<VaultRecord>>(
        value: records,
        onRetry: () => ref.invalidate(allRecordsProvider),
        builder: (recs) => AsyncView<List<Note>>(
          value: notes,
          onRetry: () => ref.invalidate(notesProvider),
          builder: (nts) => _timeline(context, recs, nts),
        ),
      ),
    );
  }

  Widget _timeline(BuildContext context, List<VaultRecord> recs, List<Note> nts) {
    final items = <_Item>[
      if (_filter != _Filter.notes)
        for (final r in recs)
          if (r.expiryDate != null) _Item.record(r.expiryDate!, r),
      if (_filter != _Filter.documents)
        for (final n in nts)
          if (n.hasOpenReminder) _Item.note(n.remindAt!, n),
    ]..sort((a, b) => a.date.compareTo(b.date));

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final groups = <String, List<_Item>>{
      'Overdue': [],
      'Next 30 days': [],
      'Next 3 months': [],
      'Later': [],
    };
    for (final i in items) {
      final d = DateTime(i.date.year, i.date.month, i.date.day).difference(today).inDays;
      final key = d < 0
          ? 'Overdue'
          : d <= 30
              ? 'Next 30 days'
              : d <= 90
                  ? 'Next 3 months'
                  : 'Later';
      groups[key]!.add(i);
    }

    return RefreshIndicator(
      onRefresh: () async => refreshAll(ref),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedButton<_Filter>(
              segments: const [
                ButtonSegment(value: _Filter.all, label: Text('All')),
                ButtonSegment(value: _Filter.documents, label: Text('Documents'), icon: Icon(Icons.badge_outlined)),
                ButtonSegment(value: _Filter.notes, label: Text('Notes'), icon: Icon(Icons.sticky_note_2_outlined)),
              ],
              selected: {_filter},
              onSelectionChanged: (s) => setState(() => _filter = s.first),
            ),
          ),
          if (items.isEmpty)
            const EmptyState(
              icon: Icons.event_available_outlined,
              title: 'No reminders yet',
              body: 'Add an expiry date to a passport, ID card or licence, or add a reminder for anything else.',
            ),
          for (final e in groups.entries)
            if (e.value.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  '${e.key} (${e.value.length})',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: e.key == 'Overdue' ? Theme.of(context).colorScheme.error : null,
                      ),
                ),
              ),
              for (final i in e.value) i.record != null ? _RecordRow(record: i.record!) : _NoteRow(note: i.note!),
            ],
        ],
      ),
    );
  }
}

class _RecordRow extends ConsumerWidget {
  const _RecordRow({required this.record});
  final VaultRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(categoryByIdProvider)[record.categoryId];
    return ListTile(
      leading: CategoryIcon(category: cat),
      title: Text(record.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [record.profileName, 'Expires ${fmtDate(record.expiryDate)}'].whereType<String>().join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ExpiryBadge(record: record, dense: true),
      onTap: () => context.push('/records/${record.id}'),
    );
  }
}

class _NoteRow extends ConsumerWidget {
  const _NoteRow({required this.note});
  final Note note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final when = note.remindAt!;
    final overdue = when.isBefore(DateTime.now());
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(Icons.alarm, color: Theme.of(context).colorScheme.onSecondaryContainer),
      ),
      title: Text(note.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [note.profileName, '${fmtDate(when)}, ${DateFormat.jm().format(when)}'].whereType<String>().join(' · '),
        style: overdue ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
      ),
      trailing: IconButton(
        tooltip: 'Mark done',
        icon: const Icon(Icons.check_circle_outline),
        onPressed: () async {
          try {
            await ref.read(notesRepoProvider).setDone(note.id, true);
            refreshAll(ref);
          } catch (e) {
            if (context.mounted) showError(context, e);
          }
        },
      ),
      onTap: () => context.push('/notes/${note.id}'),
    );
  }
}
