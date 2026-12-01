import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../cards/cards_strip.dart';
import 'key_documents_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(settingsProvider);
    final profiles = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];
    final records = ref.watch(allRecordsProvider).valueOrNull ?? const <VaultRecord>[];
    final notes = ref.watch(notesProvider).valueOrNull ?? const <Note>[];
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    final cards = ref.watch(cardsProvider).valueOrNull ?? const [];

    final expired = records.where((r) => (r.daysLeft ?? 1) < 0).length;
    final soon = records.where((r) => r.daysLeft != null && r.daysLeft! >= 0 && r.daysLeft! <= 30).length;
    final next90 = records.where((r) => r.daysLeft != null && r.daysLeft! >= 0 && r.daysLeft! <= 90).length;
    final first = s.userName.split(' ').first;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: PageBody(children: [
            PageHeader(
              subtitle: first.isEmpty ? _greeting() : '${_greeting()}, $first',
              title: 'Your records',
              actions: [
                IconBtn(icon: Icons.person_add_alt_1_rounded, tooltip: 'Add person', onPressed: () => context.push('/profiles/new')),
              ],
            ),
            const SizedBox(height: 14),

            // Search
            Material(
              color: c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push('/search'),
                child: SizedBox(
                  height: 48,
                  child: Row(children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search_rounded, color: c.muted),
                    const SizedBox(width: 10),
                    Text('Search passports, policies, numbers…', style: TextStyle(color: c.muted, fontSize: 15)),
                  ]),
                ),
              ),
            ),

            if (profiles.isEmpty) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
                child: Column(children: [
                  const IconTile(icon: Icons.family_restroom_rounded, size: 64),
                  const SizedBox(height: 16),
                  Text('Add the first person', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  Text('Start with yourself, then add family members. Each person gets their own documents, notes and reminders.',
                      textAlign: TextAlign.center, style: TextStyle(color: c.muted, height: 1.5)),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: () => context.push('/profiles/new'),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('Add a person'),
                  ),
                ]),
              ),
            ] else ...[
              if (expired + soon > 0) ...[
                const SizedBox(height: 14),
                NoticeBanner(
                  icon: expired > 0 ? Icons.error_rounded : Icons.schedule_rounded,
                  tone: expired > 0 ? Tone.bad : Tone.warn,
                  title: '${expired + soon} ${expired + soon == 1 ? 'document needs' : 'documents need'} attention',
                  subtitle: [if (expired > 0) '$expired expired', if (soon > 0) '$soon expiring within 30 days'].join(', '),
                  onTap: () => context.go('/reminders'),
                ),
              ],
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: StatTile(value: '${profiles.length}', label: profiles.length == 1 ? 'person' : 'people')),
                const SizedBox(width: 10),
                Expanded(child: StatTile(value: '${records.length}', label: 'records')),
                const SizedBox(width: 10),
                Expanded(
                  child: StatTile(
                    value: '$next90',
                    label: 'expiring soon',
                    tone: next90 > 0 ? Tone.warn : null,
                    onTap: () => context.go('/reminders'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: StatTile(value: '${notes.length}', label: 'notes', onTap: () => context.go('/notes'))),
              ]),

              SectionLabel('People',
                  trailing: TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
                    onPressed: () => context.push('/profiles/new'),
                    child: const Text('Add'),
                  )),
              SizedBox(
                height: 118,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: profiles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final p = profiles[i];
                    final n = records.where((r) => r.profileId == p.id).length;
                    return _PersonCard(profile: p, count: n);
                  },
                ),
              ),

              const SectionLabel('Key documents'),
              const KeyDocumentsCard(),

              if (cards.isNotEmpty) ...[
                const SectionLabel('Business cards'),
                const CardsStrip(),
              ],

              const SectionLabel('Categories'),
              LayoutBuilder(builder: (context, box) {
                final cols = box.maxWidth > 560 ? 4 : 3;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.05,
                  children: [
                    for (final cat in cats)
                      _CategoryTile(category: cat, count: records.where((r) => r.categoryId == cat.id).length),
                  ],
                );
              }),
            ],
          ]),
        ),
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({required this.profile, required this.count});
  final Profile profile;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/profiles/${profile.id}'),
        child: SizedBox(
          width: 128,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PersonAvatar(profile: profile, radius: 20),
              const Spacer(),
              Text(profile.fullName.split(' ').first,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              Text(
                '${profile.relationship ?? 'Person'} · $count',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: c.muted),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.count});
  final Category category;
  final int count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/categories/${category.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CategoryIcon(category: category, size: 36),
            const Spacer(),
            Text(category.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.2)),
            Text(count == 0 ? 'Empty' : '$count', style: TextStyle(fontSize: 12, color: c.muted)),
          ]),
        ),
      ),
    );
  }
}
