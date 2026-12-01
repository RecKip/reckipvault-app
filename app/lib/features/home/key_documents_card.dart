import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// The documents people most often need to renew, per person:
/// national ID card, passport and driving licence — with expiry status at a glance.
class KeyDocumentsCard extends ConsumerWidget {
  const KeyDocumentsCard({super.key, this.only});

  /// Show just this person (Home shows only you).
  final String? only;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = (ref.watch(profilesProvider).valueOrNull ?? const <Profile>[])
        .where((p) => !p.isGroup && (only == null || p.id == only))
        .toList();
    final records = ref.watch(allRecordsProvider).valueOrNull ?? const <VaultRecord>[];
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const <Category>[];
    if (profiles.isEmpty || cats.isEmpty) return const SizedBox.shrink();

    String? catId(String key) => cats.where((c) => c.key == key).map((c) => c.id).firstOrNull;
    final identity = catId('identity');
    final driving = catId('driving');

    return Group(
        children: [
          for (final p in profiles)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PersonAvatar(profile: p, radius: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.fullName, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      _DocChip(
                        label: 'ID card',
                        record: _latest(records, p.id, identity, 'National ID card'),
                        addRoute: '/profiles/${p.id}/records/new?category=$identity&type=${Uri.encodeQueryComponent('National ID card')}',
                      ),
                      _DocChip(
                        label: 'Passport',
                        record: _latest(records, p.id, identity, 'Passport'),
                        addRoute: '/profiles/${p.id}/records/new?category=$identity&type=Passport',
                      ),
                      _DocChip(
                        label: 'Licence',
                        record: _latest(records, p.id, driving, null),
                        addRoute: '/profiles/${p.id}/records/new?category=$driving',
                      ),
                    ]),
                  ]),
                ),
              ]),
            ),
        ],
    );
  }

  /// Newest-expiring matching record (the current document, not an old one).
  static VaultRecord? _latest(List<VaultRecord> all, String profileId, String? categoryId, String? docType) {
    if (categoryId == null) return null;
    final matches = all.where((r) =>
        r.profileId == profileId &&
        r.categoryId == categoryId &&
        (docType == null || r.fields['document_type'] == docType));
    VaultRecord? best;
    for (final r in matches) {
      if (best == null) {
        best = r;
      } else if ((r.expiryDate ?? DateTime(0)).isAfter(best.expiryDate ?? DateTime(0))) {
        best = r;
      }
    }
    return best;
  }
}

class _DocChip extends StatelessWidget {
  const _DocChip({required this.label, required this.record, required this.addRoute});
  final String label;
  final VaultRecord? record;
  final String addRoute;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final (String text, Tone tone) = switch (r?.daysLeft) {
      _ when r == null => ('Add', Tone.muted),
      null => ('No expiry', Tone.accent),
      int d when d < 0 => ('Expired', Tone.bad),
      int d when d <= 30 => ('$d days', Tone.warn),
      int d when d <= 90 => (fmtDate(r.expiryDate), Tone.warn),
      _ => (fmtDate(r.expiryDate), Tone.good),
    };
    final (fg, bg) = toneColors(context, tone);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => context.push(r == null ? addRoute : '/records/${r.id}'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (r == null) ...[Icon(Icons.add_rounded, size: 14, color: fg), const SizedBox(width: 4)],
          Text('$label · $text', style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w500)),
        ]),
      ),
    );
  }
}
