import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../home/key_documents_card.dart';
import 'share_screen.dart';

/// Everyone else you keep records for, and groups for shared things.
class ProfilesScreen extends ConsumerWidget {
  const ProfilesScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Add', style: Theme.of(c).textTheme.titleLarge)),
            Group(children: [
              AppRow(
                leading: const IconTile(icon: Icons.person_add_alt_1_rounded, size: 38),
                title: 'Person',
                subtitle: 'Family member or anyone you look after',
                chevron: true,
                onTap: () => Navigator.pop(c, 'person'),
              ),
              AppRow(
                leading: const IconTile(icon: Icons.workspaces_rounded, size: 38),
                title: 'Group',
                subtitle: 'Shared things: your home, a business, a family car',
                chevron: true,
                onTap: () => Navigator.pop(c, 'group'),
              ),
              AppRow(
                leading: const IconTile(icon: Icons.move_to_inbox_rounded, size: 38),
                title: 'Import a shared profile',
                subtitle: 'Open a .reckip file someone sent you',
                chevron: true,
                onTap: () => Navigator.pop(c, 'import'),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (kind == null || !context.mounted) return;
    if (kind == 'import') {
      final id = await importSharedProfile(context, ref);
      if (id != null && context.mounted) context.push('/profiles/$id');
      return;
    }
    context.push(kind == 'group' ? '/profiles/new?kind=group' : '/profiles/new');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final all = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];
    final records = ref.watch(allRecordsProvider).valueOrNull ?? const <VaultRecord>[];
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    final meId = ProfilesRepository.meId;
    final people = all.where((p) => !p.isGroup).toList()
      ..sort((a, b) => a.id == meId ? -1 : (b.id == meId ? 1 : 0));
    final groups = all.where((p) => p.isGroup).toList();

    Widget row(Profile p) {
      final mine = records.where((r) => r.profileId == p.id);
      final due = mine.where((r) => r.daysLeft != null && r.daysLeft! <= 30).length;
      final memberCount = p.memberIds.length;
      return AppRow(
        leading: PersonAvatar(profile: p, radius: 22),
        title: p.id == meId ? '${p.fullName} (you)' : p.fullName,
        subtitle: [
          if (p.isShared) 'Shared by ${p.sharedBy}' else p.label,
          '${mine.length} ${mine.length == 1 ? 'record' : 'records'}',
          if (p.isGroup && memberCount > 0) '$memberCount ${memberCount == 1 ? 'member' : 'members'}',
        ].join('  ·  '),
        trailing: due > 0 ? AppBadge('$due due', tone: Tone.warn) : null,
        chevron: due == 0,
        onTap: () => context.push('/profiles/${p.id}'),
      );
    }

    final peopleCol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('People  ·  ${people.length}'),
      Group(children: [for (final p in people) row(p)]),
    ]);
    final groupsCol = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('Groups  ·  ${groups.length}'),
      if (groups.isEmpty)
        Group(children: [
          AppRow(
            leading: const IconTile(icon: Icons.home_work_rounded, size: 44),
            title: 'Create a group',
            subtitle: 'Keep shared records together: the house deed, utility bills, home insurance',
            chevron: true,
            onTap: () => context.push('/profiles/new?kind=group'),
          ),
        ])
      else
        Group(children: [for (final g in groups) row(g)]),
    ]);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: PageBody(children: [
            const PageHeader(title: 'Profiles', subtitle: 'Family and groups'),
            LayoutBuilder(builder: (context, box) {
              if (box.maxWidth < 860) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [peopleCol, groupsCol]);
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: peopleCol),
                const SizedBox(width: 24),
                Expanded(child: groupsCol),
              ]);
            }),
            if (people.isNotEmpty) ...[
              const SectionLabel('Key documents'),
              const KeyDocumentsCard(),
            ],
            const SectionLabel('Browse by category'),
            LayoutBuilder(builder: (context, box) {
              final cols = box.maxWidth > 1100 ? 7 : box.maxWidth > 800 ? 5 : box.maxWidth > 560 ? 4 : 3;
              return GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.05,
                children: [
                  for (final cat in cats)
                    Material(
                      color: c.surface,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push('/categories/${cat.id}'),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            CategoryIcon(category: cat, size: 36),
                            const Spacer(),
                            Text(cat.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.2)),
                            Text(
                              '${records.where((r) => r.categoryId == cat.id).length}',
                              style: TextStyle(fontSize: 12, color: c.muted),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ],
              );
            }),
          ]),
        ),
      ),
    );
  }
}
