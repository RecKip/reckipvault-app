import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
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

    final c = context.c;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final p in profiles)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (only == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Row(children: [
                  PersonAvatar(profile: p, radius: 13),
                  const SizedBox(width: 8),
                  Text(p.fullName, style: TextStyle(fontWeight: FontWeight.w600, color: c.ink)),
                ]),
              ),
            LayoutBuilder(builder: (context, box) {
              const gap = 10.0;
              final w = (box.maxWidth - gap * 2) / 3;
              final tiles = [
                _DocTile(
                  label: 'ID card',
                  icon: Icons.badge_rounded,
                  record: _latest(records, p.id, identity, 'National ID card'),
                  addRoute: '/profiles/${p.id}/records/new?category=$identity&type=${Uri.encodeQueryComponent('National ID card')}',
                ),
                _DocTile(
                  label: 'Passport',
                  icon: Icons.flight_takeoff_rounded,
                  record: _latest(records, p.id, identity, 'Passport'),
                  addRoute: '/profiles/${p.id}/records/new?category=$identity&type=Passport',
                ),
                _DocTile(
                  label: 'Licence',
                  icon: Icons.directions_car_rounded,
                  record: _latest(records, p.id, driving, null),
                  addRoute: '/profiles/${p.id}/records/new?category=$driving',
                ),
              ];
              return Row(children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: gap),
                  SizedBox(width: w, height: 132, child: tiles[i]),
                ],
              ]);
            }),
          ]),
        ),
    ]);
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

class _DocTile extends StatelessWidget {
  const _DocTile({required this.label, required this.icon, required this.record, required this.addRoute});
  final String label;
  final IconData icon;
  final VaultRecord? record;
  final String addRoute;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = record;
    final d = r?.daysLeft;
    final (String status, Tone tone) = switch (d) {
      _ when r == null => ('Not added', Tone.muted),
      null => ('No expiry', Tone.accent),
      int x when x < 0 => ('Expired', Tone.bad),
      int x when x <= 90 => ('$x days left', Tone.warn),
      _ => ('Valid', Tone.good),
    };
    final (fg, bg) = toneColors(context, tone);
    // How much of the document's life is left (issue → expiry, else out of 5 years).
    double? left;
    if (r != null && r.expiryDate != null) {
      final total = r.issueDate != null ? r.expiryDate!.difference(r.issueDate!).inDays : 365 * 5;
      left = total <= 0 ? 0 : ((d ?? 0) / total).clamp(0.0, 1.0);
    }
    final missing = r == null;
    return Material(
      color: missing ? c.surface : bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: missing ? c.line : fg.withValues(alpha: 0.25)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(r == null ? addRoute : '/records/${r.id}'),
        child: Stack(children: [
          Positioned(right: -12, bottom: -14, child: Icon(icon, size: 70, color: (missing ? c.muted : fg).withValues(alpha: dark ? 0.16 : 0.10))),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: missing ? c.surface2 : fg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(missing ? Icons.add_rounded : icon, size: 18, color: missing ? c.muted : Colors.white),
              ),
              const Spacer(),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.ink)),
              const SizedBox(height: 2),
              Text(
                r == null ? 'Tap to add' : (r.expiryDate != null && (d ?? 0) > 90 ? fmtShort(r.expiryDate) : status),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: missing ? c.muted : fg),
              ),
              if (left != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: left,
                    minHeight: 5,
                    backgroundColor: fg.withValues(alpha: 0.15),
                    valueColor: AlwaysStoppedAnimation(fg),
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
