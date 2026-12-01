import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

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
      body: AsyncView<List<VaultRecord>>(
        value: records,
        onRetry: () => ref.invalidate(recordsForCategoryProvider(categoryId)),
        builder: (list) => list.isEmpty
            ? EmptyState(
                icon: Icons.inbox_outlined,
                title: 'No ${cat?.name.toLowerCase() ?? ''} records yet',
                body: 'Open a person and add one from there.',
              )
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) => RecordTile(record: list[i], showPerson: true),
              ),
      ),
    );
  }
}
