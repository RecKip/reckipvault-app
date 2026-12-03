import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/share_sync.dart';
import '../sharing/sharing_screen.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../cards/cards_strip.dart';
import '../cards/person_cards.dart';
import '../records/record_order.dart';
import '../notes/notes_screen.dart';
import 'share_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, required this.profileId});
  final String profileId;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  String? _categoryFilter; // category id, null = all
  RecordSort _sort = RecordSort.saved;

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
        message: 'This permanently deletes this ${p.isGroup ? 'group' : 'person'}, all ${p.isGroup ? 'its' : 'their'} records and every attached file.');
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
    final sharedIn = ShareSync.roleFor(widget.profileId);
    final viewOnly = sharedIn == 'view';

    return Scaffold(
      appBar: AppBar(
        actions: [
          if (profile.hasValue && !profile.value!.isShared && sharedIn == null)
            IconButton(
              tooltip: 'Share profile',
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: () => openShare(context, widget.profileId),
            ),
          if (!viewOnly)
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/profiles/${widget.profileId}/edit'),
          ),
          if (profile.hasValue && sharedIn == null)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(profile.value!),
            ),
        ],
      ),
      floatingActionButton: viewOnly
          ? null
          : FloatingActionButton.extended(
              onPressed: _addRecord,
              icon: const Icon(Icons.add),
              label: const Text('Add record'),
            ),
      body: AsyncView<Profile>(
        value: profile,
        onRetry: () => ref.invalidate(profileProvider(widget.profileId)),
        builder: (p) => RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: PageBody(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 110),
            children: [
              if (p.isShared) ...[const SizedBox(height: 4), SharedBanner(profile: p), const SizedBox(height: 14)],
              if (sharedIn != null) ...[const SizedBox(height: 4), LiveSharedBanner(profileId: p.id), const SizedBox(height: 14)],
              _Header(profile: p),
              SectionLabel('Records',
                  trailing: RecordSortButton(
                    sort: _sort,
                    onChanged: (s) => setState(() => _sort = s),
                    onReorder: () => context.push('/records/reorder?profile=${widget.profileId}'),
                  )),
              AsyncView<List<VaultRecord>>(
                value: records,
                onRetry: () => ref.invalidate(recordsForProfileProvider(widget.profileId)),
                builder: (list) {
                  if (list.isEmpty) {
                    return Group(children: [
                      EmptyState(
                        icon: Icons.note_add_rounded,
                        title: 'Add the first record',
                        body: 'ID cards, passports, bank accounts, medical reports, car papers and more.',
                        action: FilledButton.icon(onPressed: _addRecord, icon: const Icon(Icons.add_rounded), label: const Text('Add record')),
                      ),
                    ]);
                  }
                  final usedCats = {for (final r in list) r.categoryId}.map((id) => catById[id]).whereType<Category>().toList()
                    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
                  final shown = sortRecords(
                      _categoryFilter == null ? list : list.where((r) => r.categoryId == _categoryFilter).toList(), _sort);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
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
                                  onSelected: (_) => setState(() {
                                    _categoryFilter = c.id;
                                    if (c.datedRecords && _sort == RecordSort.custom) _sort = RecordSort.date;
                                  }),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Group(children: [for (final r in shown) RecordTile(record: r)]),
                    ],
                  );
                },
              ),
              const SectionLabel('Business cards'),
              CardsStrip(profileId: p.id),
              _ProfileNotes(profileId: widget.profileId),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final all = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];
    final members = all.where((p) => profile.memberIds.contains(p.id)).toList();
    final groups = all.where((g) => g.isGroup && g.memberIds.contains(profile.id)).toList();
    final facts = <(IconData, String, String)>[
      if (profile.dateOfBirth != null) (Icons.cake_rounded, 'Born', fmtDate(profile.dateOfBirth)),
      if (profile.bloodGroup != null) (Icons.bloodtype_rounded, 'Blood group', profile.bloodGroup!),
      if (profile.emergencyContact != null) (Icons.emergency_rounded, 'Emergency contact', profile.emergencyContact!),
    ];
    final color = personColor(profile.id, Theme.of(context).colorScheme);
    final records = (ref.watch(allRecordsProvider).valueOrNull ?? const <VaultRecord>[]).where((r) => r.profileId == profile.id).toList();
    final expiring = records.where((r) => r.daysLeft != null && r.daysLeft! <= 90).length;
    final cards = (ref.watch(cardsProvider).valueOrNull ?? const <BusinessCard>[]).where((x) => x.profileId == profile.id).length;
    final notes = (ref.watch(notesProvider).valueOrNull ?? const <Note>[]).where((n) => n.profileId == profile.id).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 4),
      ColorHero(
        color: color,
        icon: profile.isGroup ? groupIcon(profile.groupType) : Icons.person_rounded,
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle, boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 6)),
            ]),
            child: PersonAvatar(profile: profile, radius: 44),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(child: Text(profile.fullName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium)),
            if (!profile.isGroup) ...[const SizedBox(width: 10), BusinessCardsChip(profileId: profile.id)],
          ]),
          const SizedBox(height: 6),
          AppBadge(profile.isGroup ? '${profile.label} group' : profile.label, tone: Tone.accent),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: HeroStat(value: '${records.length}', label: 'Records', color: color)),
            const SizedBox(width: 8),
            Expanded(
              child: HeroStat(
                value: '$expiring',
                label: 'Expiring',
                color: expiring > 0 ? const Color(0xFFBA7517) : const Color(0xFF0F6E56),
                onTap: () => context.go('/reminders'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: profile.isGroup
                  ? HeroStat(value: '${members.length}', label: 'Members', color: color)
                  : HeroStat(value: '$cards', label: 'Cards', color: color, onTap: () => context.push('/profiles/${profile.id}/cards')),
            ),
            const SizedBox(width: 8),
            Expanded(child: HeroStat(value: '$notes', label: 'Notes', color: color)),
          ]),
        ]),
      ),
      if (profile.isGroup) ...[
        const SectionLabel('Members'),
        if (members.isEmpty)
          Group(children: [
            AppRow(
              leading: const IconTile(icon: Icons.group_add_rounded, size: 34),
              title: 'Add members',
              subtitle: 'Choose who shares this group',
              chevron: true,
              onTap: () => context.push('/profiles/${profile.id}/edit'),
            ),
          ])
        else
          SizedBox(
            height: 86,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final m in members)
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => context.push('/profiles/${m.id}'),
                    child: Column(children: [
                      PersonAvatar(profile: m, radius: 26),
                      const SizedBox(height: 6),
                      Text(m.fullName.split(' ').first, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
            ]),
          ),
      ],
      if (facts.isNotEmpty) ...[
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth < 520 ? 1 : 3;
          final w = (box.maxWidth - 10 * (cols - 1)) / cols;
          const tints = [Color(0xFFD85A30), Color(0xFFC52828), Color(0xFF185FA5)];
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (var i = 0; i < facts.length; i++)
              SizedBox(width: w, child: _FactTile(icon: facts[i].$1, label: facts[i].$2, value: facts[i].$3, color: tints[i % tints.length])),
          ]);
        }),
      ],
      if (groups.isNotEmpty) ...[
        const SectionLabel('Groups'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final g in groups)
            ActionChip(
              avatar: Icon(groupIcon(g.groupType), size: 18, color: c.accent),
              label: Text(g.fullName),
              onPressed: () => context.push('/profiles/${g.id}'),
            ),
        ]),
      ],
    ]);
  }
}

class _FactTile extends StatelessWidget {
  const _FactTile({required this.icon, required this.label, required this.value, required this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
      child: Row(children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: c.muted, fontSize: 12.5)),
            Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          ]),
        ),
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
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionLabel('Notes',
            trailing: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
              onPressed: () => context.push('/notes/new?profile=$profileId'),
              child: const Text('Add note'),
            )),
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
