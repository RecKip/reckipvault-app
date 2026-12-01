import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

enum _Filter { all, documents, notes, done }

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

  Widget _filterBar() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<_Filter>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: _Filter.all, label: Text('All')),
            ButtonSegment(value: _Filter.documents, label: Text('Documents')),
            ButtonSegment(value: _Filter.notes, label: Text('Notes')),
            ButtonSegment(value: _Filter.done, label: Text('Completed')),
          ],
          selected: {_filter},
          onSelectionChanged: (s) => setState(() => _filter = s.first),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(allRecordsProvider);
    final notes = ref.watch(notesProvider);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/notes/new?reminder=1'),
        icon: const Icon(Icons.add_alarm),
        label: const Text('Add reminder'),
      ),
      body: SafeArea(bottom: false, child: AsyncView<List<VaultRecord>>(
        value: records,
        onRetry: () => ref.invalidate(allRecordsProvider),
        builder: (recs) => AsyncView<List<Note>>(
          value: notes,
          onRetry: () => ref.invalidate(notesProvider),
          builder: (nts) => _timeline(context, recs, nts),
        ),
      )),
    );
  }

  Widget _timeline(BuildContext context, List<VaultRecord> recs, List<Note> nts) {
    if (_filter == _Filter.done) return _completed(context, nts);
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
      child: PageBody(
        children: [
          const PageHeader(title: 'Reminders'),
          const SizedBox(height: 14),
          _filterBar(),
          ),
          if (items.isEmpty)
            const EmptyState(
              icon: Icons.event_available_outlined,
              title: 'No reminders yet',
              body: 'Add an expiry date to a passport, ID card or licence, or add a reminder for anything else.',
            ),
          for (final e in groups.entries)
            if (e.value.isNotEmpty) ...[
              SectionLabel('${e.key}  ·  ${e.value.length}'),
              Group(children: [
                for (final i in e.value) i.record != null ? _RecordRow(record: i.record!) : _NoteRow(note: i.note!),
              ]),
            ],
        ],
      ),
    );
  }
}

extension on _RemindersScreenState {
  Widget _completed(BuildContext context, List<Note> nts) {
    final done = nts.where((n) => n.remindAt != null && n.isDone).toList()..sort((a, b) => b.remindAt!.compareTo(a.remindAt!));
    return RefreshIndicator(
      onRefresh: () async => refreshAll(ref),
      child: PageBody(children: [
        const PageHeader(title: 'Reminders'),
        const SizedBox(height: 14),
        _filterBar(),
        if (done.isEmpty)
          const EmptyState(
            icon: Icons.task_alt_rounded,
            title: 'Nothing completed yet',
            body: 'Reminders you mark done appear here, so you can look back or bring one back.',
          )
        else ...[
          SectionLabel('Completed  ·  ${done.length}'),
          Group(children: [
            for (final n in done)
              AppRow(
                leading: IconTile(icon: Icons.task_alt_rounded, color: context.c.good),
                title: n.displayTitle,
                subtitle: [n.profileName, '${fmtShort(n.remindAt)}, ${DateFormat.jm().format(n.remindAt!)}'].whereType<String>().join('  ·  '),
                trailing: TextButton(
                  onPressed: () async {
                    await ref.read(notesRepoProvider).setDone(n.id, false);
                    refreshAll(ref);
                  },
                  child: const Text('Undo'),
                ),
                onTap: () => context.push('/notes/${n.id}'),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _RecordRow extends ConsumerWidget {
  const _RecordRow({required this.record});
  final VaultRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(categoryByIdProvider)[record.categoryId];
    return AppRow(
      leading: CategoryIcon(category: cat),
      title: record.title,
      subtitle: [record.profileName, '${cat?.dateVerb ?? 'Expires'} ${fmtShort(record.expiryDate)}'].whereType<String>().join('  ·  '),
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
    return AppRow(
      leading: const IconTile(icon: Icons.alarm_rounded),
      title: note.displayTitle,
      subtitle: [note.profileName, '${fmtShort(when)}, ${DateFormat.jm().format(when)}'].whereType<String>().join('  ·  '),
      titleColor: overdue ? context.c.bad : null,
      trailing: IconButton(
        tooltip: 'Mark done',
        icon: Icon(Icons.check_circle_outline_rounded, color: context.c.good),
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
