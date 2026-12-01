import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import 'business_card_view.dart';

/// Horizontal row of card thumbnails. With [profileId] it shows only that
/// person's cards and ends with a "New card" tile.
class CardsStrip extends ConsumerWidget {
  const CardsStrip({super.key, this.profileId});
  final String? profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(cardsProvider).valueOrNull ?? const <BusinessCard>[];
    final cards = profileId == null ? all : all.where((c) => c.profileId == profileId).toList();
    if (cards.isEmpty && profileId == null) return const SizedBox.shrink();

    const width = 220.0;
    return SizedBox(
      height: width * 55 / 85 + 8,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        children: [
          for (final c in cards)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: SizedBox(
                width: width,
                child: GestureDetector(
                  onTap: () => context.push('/cards/${c.id}'),
                  child: BusinessCardView(card: c, showQr: false),
                ),
              ),
            ),
          if (profileId != null)
            SizedBox(
              width: width,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () => context.push('/profiles/$profileId/cards/new'),
                icon: const Icon(Icons.add_card),
                label: const Text('New business card'),
              ),
            ),
        ],
      ),
    );
  }
}
