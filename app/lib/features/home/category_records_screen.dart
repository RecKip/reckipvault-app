import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// All records in one category, across everyone you can see.
class CategoryRecordsScreen extends ConsumerWidget {
  const CategoryRecordsScreen({super.key, required this.categoryId});
  final String categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cat = ref.watch(categoryByIdProvider)[categoryId];
    final records = ref.watch(recordsForCategoryProvider(categoryId));
    return Scaffold(
      appBar: AppBar(title: Text(cat?.name ?? 'Category')),
      floatingActionButton: records.valueOrNull?.isNotEmpty ?? false
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/records/new?category=$categoryId'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add record'),
            )
          : null,
      body: AsyncView<List<VaultRecord>>(
        value: records,
        onRetry: () => ref.invalidate(recordsForCategoryProvider(categoryId)),
        builder: (list) => list.isEmpty
            ? Center(
                child: EmptyState(
                  icon: categoryIcon(cat?.icon ?? 'folder'),
                  title: 'No ${cat?.name.toLowerCase() ?? ''} records yet',
                  body: 'Add one for a person or a group.',
                  action: FilledButton.icon(
                    onPressed: () => context.push('/records/new?category=$categoryId'),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add record'),
                  ),
                ),
              )
            : PageBody(padding: const EdgeInsets.fromLTRB(18, 8, 18, 110), children: [
                Group(children: [for (final r in list) RecordTile(record: r, showPerson: true)]),
              ]),
      ),
    );
  }
}
