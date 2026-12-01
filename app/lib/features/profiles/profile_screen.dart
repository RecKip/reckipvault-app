import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../cards/cards_strip.dart';
import '../notes/notes_screen.dart';
import 'share_sheet.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, required this.profileId});
  final String profileId;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  String? _categoryFilter; // category id, null = all

  Future<void> _addRecord() async {
    final cats = ref.read(categoriesProvider).valueOrNull ?? const <Category>[];
    final picked = await showModalBottomSheet<Category>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('What are you adding?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              ),
              for (final cat in cats)
                ListTile(
                  leading: CategoryIcon(category: cat, size: 36),
                  title: Text(cat.name),
                  onTap: () => Navigator.pop(c, cat),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      context.push('/profiles/${widget.profileId}/records/new?category=${picked.id}');
    }
  }

  Future<void> _delete(Profile p) async {
    final ok = await confirm(context,
        title: 'Delete ${p.fullName}?',
        message: 'This permanently deletes this person, all their records and every attached file.');
    if (!ok) return;
    try {
      await ref.read(profilesRepoProvider).delete(p.id);
      refreshAll(ref);
      if (mounted) context.go('/');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider(widget.profileId));
    final records = ref.watch(recordsForProfileProvider(widget.profileId));
    final catById = ref.watch(categoryByIdProvider);

    return Scaffold(
      appBar: AppBar(
        actions: [
          if (profile.valueOrNull?.ownerId == currentUserId())
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.person_add_alt),
              onPressed: () => showShareSheet(context, widget.profileId),
            ),
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/profiles/${widget.profileId}/edit'),
          ),
          if (profile.valueOrNull?.ownerId == currentUserId())
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(profile.value!),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addRecord,
        icon: const Icon(Icons.add),
        label: const Text('Add record'),
      ),
      body: AsyncView<Profile>(
        value: profile,
        onRetry: () => ref.invalidate(profileProvider(widget.profileId)),
        builder: (p) => RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              _Header(profile: p),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Text('Business cards', style: Theme.of(context).textTheme.titleSmall),
              ),
              CardsStrip(profileId: p.id),
              const SizedBox(height: 12),
              AsyncView<List<VaultRecord>>(
                value: records,
                onRetry: () => ref.invalidate(recordsForProfileProvider(widget.profileId)),
                builder: (list) {
                  if (list.isEmpty) {
                    return const EmptyState(
                      icon: Icons.note_add_outlined,
                      title: 'Add the first record',
                      body: 'ID cards, medical reports, licences, car papers and more.',
                    );
                  }
                  final usedCats = {for (final r in list) r.categoryId}.map((id) => catById[id]).whereType<Category>().toList()
                    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
                  final shown = _categoryFilter == null ? list : list.where((r) => r.categoryId == _categoryFilter).toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 48,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text('All (${list.length})'),
                                selected: _categoryFilter == null,
                                onSelected: (_) => setState(() => _categoryFilter = null),
                              ),
                            ),
                            for (final c in usedCats)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text(c.name),
                                  selected: _categoryFilter == c.id,
                                  onSelected: (_) => setState(() => _categoryFilter = c.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                      for (final r in shown) RecordTile(record: r),
                    ],
                  );
                },
              ),
              _ProfileNotes(profileId: widget.profileId),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final facts = <(String, String)>[
      if (profile.relationship != null) ('Relationship', profile.relationship!),
      if (profile.dateOfBirth != null) ('Born', fmtDate(profile.dateOfBirth)),
      if (profile.bloodGroup != null) ('Blood group', profile.bloodGroup!),
      if (profile.emergencyContact != null) ('Emergency', profile.emergencyContact!),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PersonAvatar(profile: profile, radius: 32),
          const SizedBox(width: 16),
          Expanded(child: Text(profile.fullName, style: theme.textTheme.headlineSmall)),
        ]),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, value) in facts)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                  ]),
                ),
            ],
          ),
        ],
      ]),
    );
  }
}

class _ProfileNotes extends ConsumerWidget {
  const _ProfileNotes({required this.profileId});
  final String profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = (ref.watch(notesProvider).valueOrNull ?? const <Note>[])
        .where((n) => n.profileId == profileId)
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Notes', style: Theme.of(context).textTheme.titleSmall)),
          TextButton.icon(
            onPressed: () => context.push('/notes/new?profile=$profileId'),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add note'),
          ),
        ]),
        if (notes.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Doctor advice, sizes, school details: anything worth keeping.',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        for (final n in notes)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: NoteCard(note: n, showPerson: false)),
      ]),
    );
  }
}
