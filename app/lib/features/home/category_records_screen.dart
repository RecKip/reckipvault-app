import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../records/record_order.dart';

/// All records of one type, across everyone you can see.
class CategoryRecordsScreen extends ConsumerStatefulWidget {
  const CategoryRecordsScreen({super.key, required this.categoryId});
  final String categoryId;

  @override
  ConsumerState<CategoryRecordsScreen> createState() => _CategoryRecordsScreenState();
}

class _CategoryRecordsScreenState extends ConsumerState<CategoryRecordsScreen> {
  RecordSort? _sort;
  String? _person; // filter by profile id

  void _add() => context.push('/records/new?category=${widget.categoryId}');

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cat = ref.watch(categoryByIdProvider)[widget.categoryId];
    final records = ref.watch(recordsForCategoryProvider(widget.categoryId));
    final profiles = {for (final p in ref.watch(profilesProvider).valueOrNull ?? const <Profile>[]) p.id: p};
    final color = cat == null ? c.accent : hexColor(cat.color);
    final icon = categoryIcon(cat?.icon ?? 'folder');
    final sort = _sort ?? ((cat?.datedRecords ?? false) && RecordSort.saved == RecordSort.custom ? RecordSort.date : RecordSort.saved);

    return Scaffold(
      appBar: AppBar(title: Text(cat?.name ?? 'Records')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add record'),
      ),
      body: AsyncView<List<VaultRecord>>(
        value: records,
        onRetry: () => ref.invalidate(recordsForCategoryProvider(widget.categoryId)),
        builder: (list) {
          final people = [for (final id in {for (final r in list) r.profileId}) if (profiles[id] != null) profiles[id]!];
          final expiring = list.where((r) => r.daysLeft != null && r.daysLeft! <= 90).length;
          final filtered = _person == null ? list : list.where((r) => r.profileId == _person).toList();
          final shown = sortRecords(filtered, sort, inCategory: true);
          return PageBody(padding: const EdgeInsets.fromLTRB(18, 8, 18, 110), children: [
            ColorHero(
              color: color,
              icon: icon,
              child: Row(children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: 14, offset: const Offset(0, 6))],
                  ),
                  child: Icon(icon, color: Colors.white, size: 30),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(cat?.name ?? 'Records', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      list.isEmpty
                          ? 'Nothing here yet'
                          : [
                              '${list.length} ${list.length == 1 ? 'record' : 'records'}',
                              '${people.length} ${people.length == 1 ? 'person' : 'people'}',
                              if (expiring > 0) '$expiring expiring',
                            ].join('  ·  '),
                      style: TextStyle(color: c.muted, fontSize: 13.5),
                    ),
                    if (people.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 30,
                        child: Stack(children: [
                          for (var i = 0; i < people.take(6).length; i++)
                            Positioned(
                              left: 20.0 * i,
                              child: Container(
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.surface, width: 2)),
                                child: PersonAvatar(profile: people[i], radius: 13),
                              ),
                            ),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ]),
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Group(children: [
                  EmptyState(
                    icon: icon,
                    title: 'No ${cat?.name.toLowerCase() ?? ''} records yet',
                    body: 'Add one for yourself, a family member or a group.',
                    action: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: const Text('Add record')),
                  ),
                ]),
              )
            else ...[
              if (people.length > 1) ...[
                const SizedBox(height: 14),
                SizedBox(
                  height: 40,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('Everyone (${list.length})'),
                        selected: _person == null,
                        onSelected: (_) => setState(() => _person = null),
                      ),
                    ),
                    for (final p in people)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: PersonAvatar(profile: p, radius: 10),
                          label: Text(p.fullName.split(' ').first),
                          selected: _person == p.id,
                          onSelected: (_) => setState(() => _person = p.id),
                        ),
                      ),
                  ]),
                ),
              ],
              SectionLabel('Records',
                  trailing: RecordSortButton(
                    sort: sort,
                    onChanged: (s) => setState(() => _sort = s),
                    onReorder: () => context.push('/records/reorder?category=${widget.categoryId}'),
                  )),
              Group(children: [for (final r in shown) RecordTile(record: r, showPerson: true)]),
            ],
          ]);
        },
      ),
    );
  }
}
