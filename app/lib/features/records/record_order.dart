import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/local_db.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// How record lists are ordered (remembered on this device).
enum RecordSort {
  custom('My order', Icons.drag_indicator_rounded),
  date('Date, newest first', Icons.calendar_month_rounded),
  expiry('Expiry date', Icons.event_rounded),
  name('Name', Icons.sort_by_alpha_rounded),
  recent('Recently changed', Icons.history_rounded);

  const RecordSort(this.label, this.icon);
  final String label;
  final IconData icon;

  static RecordSort get saved =>
      RecordSort.values.where((s) => s.name == (LocalDb.isOpen ? LocalDb.meta.get('record_sort') : null)).firstOrNull ?? RecordSort.custom;
  static Future<void> save(RecordSort s) => LocalDb.meta.put('record_sort', s.name);
}

int _byExpiry(VaultRecord a, VaultRecord b) {
  if (a.expiryDate != null && b.expiryDate != null) return a.expiryDate!.compareTo(b.expiryDate!);
  if (a.expiryDate != null) return -1;
  if (b.expiryDate != null) return 1;
  return b.updatedAt.compareTo(a.updatedAt);
}

/// Newest record date first; undated records after, by expiry.
int _byDate(VaultRecord a, VaultRecord b) {
  final da = a.recordDate, db = b.recordDate;
  if (da != null && db != null) return db.compareTo(da);
  if (da != null) return -1;
  if (db != null) return 1;
  return _byExpiry(a, b);
}

List<VaultRecord> sortRecords(List<VaultRecord> list, RecordSort sort, {bool inCategory = false}) {
  final out = [...list];
  switch (sort) {
    case RecordSort.custom:
      out.sort((a, b) {
        final ia = inCategory ? a.catSortIndex : a.sortIndex, ib = inCategory ? b.catSortIndex : b.sortIndex;
        if (ia != null && ib != null) return ia.compareTo(ib);
        if (ia != null) return -1;
        if (ib != null) return 1;
        return _byDate(a, b);
      });
    case RecordSort.date:
      out.sort(_byDate);
    case RecordSort.expiry:
      out.sort(_byExpiry);
    case RecordSort.name:
      out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    case RecordSort.recent:
      out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }
  return out;
}

/// "Sort" button: pick an order, or drag records into your own.
class RecordSortButton extends StatelessWidget {
  const RecordSortButton({super.key, required this.sort, required this.onChanged, required this.onReorder});
  final RecordSort sort;
  final ValueChanged<RecordSort> onChanged;
  final VoidCallback onReorder;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return PopupMenuButton<Object>(
      tooltip: 'Sort and reorder',
      onSelected: (v) {
        if (v is RecordSort) {
          RecordSort.save(v);
          onChanged(v);
        } else {
          onReorder();
        }
      },
      itemBuilder: (_) => [
        for (final s in RecordSort.values)
          CheckedPopupMenuItem<Object>(value: s, checked: s == sort, child: Text(s.label)),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(
          value: 'reorder',
          child: Row(children: [Icon(Icons.swap_vert_rounded, size: 20), SizedBox(width: 10), Text('Reorder…')]),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.sort_rounded, size: 18, color: c.accent),
          const SizedBox(width: 4),
          Text(sort.label, style: TextStyle(color: c.accent, fontWeight: FontWeight.w600, fontSize: 13.5)),
        ]),
      ),
    );
  }
}

/// Drag records into your own order (a profile's records, or a record type's list).
class ReorderRecordsScreen extends ConsumerStatefulWidget {
  const ReorderRecordsScreen({super.key, this.profileId, this.categoryId});
  final String? profileId;
  final String? categoryId;

  @override
  ConsumerState<ReorderRecordsScreen> createState() => _ReorderRecordsScreenState();
}

class _ReorderRecordsScreenState extends ConsumerState<ReorderRecordsScreen> {
  List<VaultRecord>? _list;

  bool get _inCategory => widget.categoryId != null;

  Future<void> _move(int from, int to) async {
    if (to > from) to -= 1;
    final next = [..._list!];
    next.insert(to, next.removeAt(from));
    setState(() => _list = next);
    await ref.read(recordsRepoProvider).reorder([for (final r in next) r.id], inCategory: _inCategory);
    await RecordSort.save(RecordSort.custom);
    refreshAll(ref);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final source = _inCategory
        ? ref.watch(recordsForCategoryProvider(widget.categoryId!))
        : ref.watch(recordsForProfileProvider(widget.profileId!));
    _list ??= source.valueOrNull == null ? null : sortRecords(source.value!, RecordSort.custom, inCategory: _inCategory);
    final cats = ref.watch(categoryByIdProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reorder records'),
        actions: [TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Done'))],
      ),
      body: _list == null
          ? const Center(child: CircularProgressIndicator())
          : ReorderableListView.builder(
              buildDefaultDragHandles: false,
              padding: EdgeInsets.fromLTRB(PageBody.isWide(context) ? 36 : 18, 8, PageBody.isWide(context) ? 36 : 18, 40),
              header: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text('Drag by the handle. This order is used when the list is sorted by "My order".',
                    style: TextStyle(color: c.muted, fontSize: 13.5)),
              ),
              proxyDecorator: (child, _, __) => Material(color: Colors.transparent, elevation: 6, borderRadius: BorderRadius.circular(16), child: child),
              itemCount: _list!.length,
              onReorder: _move,
              itemBuilder: (context, i) {
                final r = _list![i];
                final cat = cats[r.categoryId];
                return Padding(
                  key: ValueKey(r.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: c.surface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.line)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
                      child: Row(children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.drag_indicator_rounded, color: c.muted)),
                        ),
                        CategoryIcon(category: cat, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                            Text(_inCategory ? (r.profileName ?? '') : (cat?.name ?? ''), style: TextStyle(color: c.muted, fontSize: 13)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Starred records first (under "Pinned"), then the rest (under "All records").
class PinnedRecordList extends StatelessWidget {
  const PinnedRecordList({super.key, required this.records, this.showPerson = false, this.limit});
  final List<VaultRecord> records;
  final bool showPerson;

  /// Show at most this many of the others (pinned ones always show).
  final int? limit;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final pinned = records.where((r) => r.pinned).toList();
    var rest = records.where((r) => !r.pinned).toList();
    if (limit != null) rest = rest.take((limit! - pinned.length).clamp(0, limit!)).toList();
    Widget label(IconData icon, String text, Color color) => Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Row(children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.muted)),
          ]),
        );
    if (pinned.isEmpty) return Group(children: [for (final r in rest) RecordTile(record: r, showPerson: showPerson)]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      label(Icons.star_rounded, 'Pinned', const Color(0xFFE0A100)),
      Group(children: [for (final r in pinned) RecordTile(record: r, showPerson: showPerson)]),
      if (rest.isNotEmpty) ...[
        const SizedBox(height: 14),
        label(Icons.folder_open_rounded, 'All records', c.muted),
        Group(children: [for (final r in rest) RecordTile(record: r, showPerson: showPerson)]),
      ],
    ]);
  }
}
