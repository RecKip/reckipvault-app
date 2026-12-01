import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../cards/cards_strip.dart';
import 'key_documents_card.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesProvider);
    final expiring = ref.watch(expiringProvider);
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('RecKip'),
        actions: [
          IconButton(
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: () => context.push('/search'),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'signout') {
                refreshAll(ref);
                await Supabase.instance.client.auth.signOut();
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'signout', child: Text('Sign out'))],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => refreshAll(ref),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const _SectionTitle('People'),
            SizedBox(
              height: 96,
              child: AsyncView<List<Profile>>(
                value: profiles,
                onRetry: () => ref.invalidate(profilesProvider),
                builder: (list) => ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final p in list)
                      _PersonChip(
                        label: p.fullName.split(' ').first,
                        avatar: PersonAvatar(profile: p, radius: 28),
                        onTap: () => context.push('/profiles/${p.id}'),
                      ),
                    _PersonChip(
                      label: 'Add',
                      avatar: CircleAvatar(
                        radius: 28,
                        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.add),
                      ),
                      onTap: () => context.push('/profiles/new'),
                    ),
                  ],
                ),
              ),
            ),
            if ((ref.watch(cardsProvider).valueOrNull ?? const []).isNotEmpty) ...[
              const _SectionTitle('Business cards'),
              const CardsStrip(),
            ],
            const _SectionTitle('Key documents'),
            const KeyDocumentsCard(),
            const _SectionTitle('Expiring soon'),
            AsyncView<List<VaultRecord>>(
              value: expiring,
              onRetry: () => ref.invalidate(expiringProvider),
              builder: (list) => list.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text('Nothing expires in the next 60 days.'),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Card(
                        child: Column(children: [
                          for (final r in list.take(6)) RecordTile(record: r, showPerson: true),
                        ]),
                      ),
                    ),
            ),
            const _SectionTitle('Categories'),
            AsyncView<List<Category>>(
              value: categories,
              onRetry: () => ref.invalidate(categoriesProvider),
              builder: (cats) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth > 900 ? 5 : c.maxWidth > 600 ? 4 : 2;
                    return GridView.count(
                      crossAxisCount: cols,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.7,
                      children: [for (final cat in cats) _CategoryCard(category: cat)],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _PersonChip extends StatelessWidget {
  const _PersonChip({required this.label, required this.avatar, required this.onTap});
  final String label;
  final Widget avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          width: 76,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            avatar,
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category});
  final Category category;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/categories/${category.id}'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(categoryIcon(category.icon), color: hexColor(category.color)),
                Text(category.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      );
}
