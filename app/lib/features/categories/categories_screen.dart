import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// Record types: drag to reorder, tap to edit, add new ones.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  List<Category>? _order; // local order while dragging

  Future<void> _reorder(List<Category> list, int from, int to) async {
    if (to > from) to -= 1;
    final next = [...list];
    final item = next.removeAt(from);
    next.insert(to, item);
    setState(() => _order = next);
    await ref.read(categoriesRepoProvider).reorder([for (final c in next) c.id]);
    ref.invalidate(categoriesProvider);
  }

  Future<void> _restore() async {
    await ref.read(categoriesRepoProvider).restoreBuiltIns();
    ref.invalidate(categoriesProvider);
    setState(() => _order = null);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Built-in types restored')));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cats = ref.watch(categoriesProvider);
    final repo = ref.read(categoriesRepoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Record types'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => v == 'restore' ? _restore() : null,
            itemBuilder: (_) => const [PopupMenuItem(value: 'restore', child: Text('Restore deleted built-in types'))],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/settings/categories/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New type'),
      ),
      body: AsyncView<List<Category>>(
        value: cats,
        onRetry: () => ref.invalidate(categoriesProvider),
        builder: (fresh) {
          // Keep the dragged order until the provider catches up.
          final list = _order != null && _order!.length == fresh.length ? _order! : fresh;
          final wide = PageBody.isWide(context);
          return ReorderableListView.builder(
            buildDefaultDragHandles: false,
            padding: EdgeInsets.fromLTRB(wide ? 36 : 18, 8, wide ? 36 : 18, 110),
            header: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                'Drag to change the order. This is the order you see when adding a record. '
                'Tap a type to rename it, change its icon or edit its fields.',
                style: TextStyle(color: c.muted, fontSize: 13.5, height: 1.45),
              ),
            ),
            itemCount: list.length,
            onReorder: (a, b) => _reorder(list, a, b),
            proxyDecorator: (child, _, __) => Material(color: Colors.transparent, elevation: 6, borderRadius: BorderRadius.circular(16), child: child),
            itemBuilder: (context, i) {
              final cat = list[i];
              final used = repo.usage(cat.id);
              return Padding(
                key: ValueKey(cat.id),
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: c.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push('/settings/categories/${cat.id}'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
                      child: Row(children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            child: Icon(Icons.drag_indicator_rounded, color: c.muted),
                          ),
                        ),
                        CategoryIcon(category: cat, size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(cat.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            Text(
                              '${cat.fields.length} ${cat.fields.length == 1 ? 'field' : 'fields'}  ·  $used ${used == 1 ? 'record' : 'records'}',
                              style: TextStyle(color: c.muted, fontSize: 13),
                            ),
                          ]),
                        ),
                        if (!cat.builtIn) const AppBadge('Custom', tone: Tone.accent),
                        const SizedBox(width: 6),
                        Icon(Icons.chevron_right_rounded, color: c.muted),
                      ]),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
