import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/share_sync.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'business_card_view.dart';

/// Small "business cards" button shown next to a person's name.
class BusinessCardsChip extends ConsumerWidget {
  const BusinessCardsChip({super.key, required this.profileId});
  final String profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final n = (ref.watch(cardsProvider).valueOrNull ?? const <BusinessCard>[]).where((x) => x.profileId == profileId).length;
    return Tooltip(
      message: 'Business cards',
      child: Material(
        color: c.accentSoft,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/profiles/$profileId/cards'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.contact_page_rounded, size: 18, color: c.accentInk),
              if (n > 0) ...[
                const SizedBox(width: 5),
                Text('$n', style: TextStyle(color: c.accentInk, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// All business cards of one person.
class PersonCardsScreen extends ConsumerWidget {
  const PersonCardsScreen({super.key, required this.profileId});
  final String profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider(profileId)).valueOrNull;
    final cards = (ref.watch(cardsProvider).valueOrNull ?? const <BusinessCard>[]).where((x) => x.profileId == profileId).toList();
    final canAdd = !ShareSync.isViewOnly(profileId);
    return Scaffold(
      appBar: AppBar(title: Text(profile == null ? 'Business cards' : "${profile.fullName.split(' ').first}'s business cards")),
      floatingActionButton: canAdd
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/profiles/$profileId/cards/new'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New card'),
            )
          : null,
      body: cards.isEmpty
          ? Center(
              child: EmptyState(
                icon: Icons.contact_page_rounded,
                title: 'No business cards yet',
                body: 'Design a card with your details and logo, then share it as a QR code, contact file or image.',
                action: canAdd
                    ? FilledButton.icon(
                        onPressed: () => context.push('/profiles/$profileId/cards/new'),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Create a card'),
                      )
                    : null,
              ),
            )
          : LayoutBuilder(builder: (context, box) {
              final cols = (box.maxWidth / 380).floor().clamp(1, 4);
              return GridView.builder(
                padding: EdgeInsets.fromLTRB(PageBody.isWide(context) ? 36 : 18, 12, PageBody.isWide(context) ? 36 : 18, 110),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 85 / 55,
                ),
                itemCount: cards.length,
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => context.push('/cards/${cards[i].id}'),
                  child: BusinessCardView(card: cards[i], showQr: false),
                ),
              );
            }),
    );
  }
}
