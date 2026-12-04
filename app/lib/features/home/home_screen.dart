import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import '../records/record_order.dart';
import '../cards/person_cards.dart';
import '../../cloud/cloud_sync.dart';
import '../sharing/sharing_screen.dart';
import '../cloud/sync_status.dart';
import 'home_stats.dart';
import 'key_documents_card.dart';

/// Your own records at a glance. Family and groups live on the Profiles tab.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final s = ref.watch(settingsProvider);
    final all = ref.watch(profilesProvider).valueOrNull ?? const <Profile>[];
    final records = ref.watch(allRecordsProvider).valueOrNull ?? const <VaultRecord>[];
    final notes = ref.watch(notesProvider).valueOrNull ?? const <Note>[];
    final meId = ProfilesRepository.meId;
    final me = all.where((p) => p.id == meId).firstOrNull;

    // Same order as your Records on your profile page (sort choice and your own order).
    final mine = sortRecords(records.where((r) => r.profileId == meId).toList(), RecordSort.saved);
    final myNotes = notes.where((n) => n.profileId == null || n.profileId == meId).toList();
    final expired = mine.where((r) => (r.daysLeft ?? 1) < 0).length;
    final soon = mine.where((r) => r.daysLeft != null && r.daysLeft! >= 0 && r.daysLeft! <= 30).length;
    final next90 = mine.where((r) => r.daysLeft != null && r.daysLeft! >= 0 && r.daysLeft! <= 90).length;
    final reminders = myNotes.where((n) => n.hasOpenReminder).toList()..sort((a, b) => a.remindAt!.compareTo(b.remindAt!));
    final others = all.where((p) => p.id != meId).toList();
    final first = s.userName.split(' ').first;

    final recordsSection = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel('My records',
          trailing: mine.length > 6 && meId != null
              ? TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
                  onPressed: () => context.push('/profiles/$meId'),
                  child: Text('See all ${mine.length}'),
                )
              : null),
      if (mine.isEmpty)
        Group(children: [
          EmptyState(
            icon: Icons.badge_rounded,
            title: 'Add your first record',
            body: 'Your ID card, passport, driving licence, bank cards, bills… with photos and PDFs.',
            action: FilledButton.icon(
              onPressed: () => context.push('/records/new?profile=${meId ?? ''}'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add record'),
            ),
          ),
        ])
      else
        PinnedRecordList(records: mine, limit: 6),
    ]);

    final sideSection = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (reminders.isNotEmpty) ...[
        SectionLabel('Coming up',
            trailing: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 28), padding: EdgeInsets.zero),
              onPressed: () => context.go('/reminders'),
              child: const Text('All reminders'),
            )),
        Group(children: [
          for (final n in reminders.take(3))
            AppRow(
              leading: const IconTile(icon: Icons.alarm_rounded),
              title: n.displayTitle,
              subtitle: '${fmtShort(n.remindAt)}, ${DateFormat.jm().format(n.remindAt!)}',
              chevron: true,
              onTap: () => context.push('/notes/${n.id}'),
            ),
        ]),
      ],
      const SectionLabel('Family and groups'),
      Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: c.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.go('/people'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              SizedBox(
                width: others.isEmpty ? 44 : 44 + 26.0 * (others.take(4).length - 1),
                height: 44,
                child: others.isEmpty
                    ? const IconTile(icon: Icons.group_add_rounded, size: 44)
                    : Stack(children: [
                        for (var i = 0; i < others.take(4).length; i++)
                          Positioned(
                            left: 26.0 * i,
                            child: Container(
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.surface, width: 2)),
                              child: PersonAvatar(profile: others[i], radius: 20),
                            ),
                          ),
                      ]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(others.isEmpty ? 'Add family and groups' : _summary(others),
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(
                    others.isEmpty ? 'Keep records for your family, your home and more' : 'Their records, documents and cards',
                    style: TextStyle(color: c.muted, fontSize: 13),
                  ),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: c.muted),
            ]),
          ),
        ),
      ),
    ]);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/records/new?profile=${meId ?? ''}'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add record'),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: PageBody(children: [
            PageHeader(
              subtitle: _greeting(),
              title: first.isEmpty ? 'Your records' : first,
              titleTrailing: meId == null ? null : BusinessCardsChip(profileId: meId),
              actions: [
                if (me != null)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => context.push('/profiles/${me.id}'),
                    child: PersonAvatar(profile: me, radius: 24),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Material(
              color: c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push('/search'),
                child: SizedBox(
                  height: 48,
                  child: Row(children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search_rounded, color: c.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Search everyone: people, records, notes…',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted, fontSize: 15)),
                    ),
                  ]),
                ),
              ),
            ),
            if (expired + soon > 0) ...[
              const SizedBox(height: 14),
              NoticeBanner(
                icon: expired > 0 ? Icons.error_rounded : Icons.schedule_rounded,
                tone: expired > 0 ? Tone.bad : Tone.warn,
                title: '${expired + soon} of your ${expired + soon == 1 ? 'documents needs' : 'documents need'} attention',
                subtitle: [if (expired > 0) '$expired expired or overdue', if (soon > 0) '$soon due within 30 days'].join(', '),
                onTap: () => context.go('/reminders'),
              ),
            ],
            const SizedBox(height: 10),
            const SyncStatusLine(onlyWhenAttention: true),
            ListenableBuilder(
              listenable: CloudSync.instance,
              builder: (context, _) => Column(children: [
                for (final s in CloudSync.instance.claimOffers)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ClaimProfileBanner(
                      profileId: s.profileId,
                      owner: s.ownerName,
                      name: s.title,
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 4),
            HomeStats(tiles: [
              HomeStat(
                value: mine.length,
                label: 'My records',
                icon: Icons.folder_copy_rounded,
                color: const Color(0xFF534AB7),
                onTap: meId == null ? null : () => context.push('/profiles/$meId'),
              ),
              HomeStat(
                value: next90,
                label: next90 == 0 ? 'Nothing expiring' : 'Expiring soon',
                icon: next90 == 0 ? Icons.verified_rounded : Icons.hourglass_bottom_rounded,
                color: next90 == 0 ? const Color(0xFF0F6E56) : const Color(0xFFBA7517),
                onTap: () => context.go('/reminders'),
              ),
              HomeStat(
                value: myNotes.length,
                label: 'Notes',
                icon: Icons.sticky_note_2_rounded,
                color: const Color(0xFF185FA5),
                onTap: () => context.go('/notes'),
              ),
              HomeStat(
                value: others.length,
                label: 'Family & groups',
                icon: Icons.diversity_3_rounded,
                color: const Color(0xFF993556),
                onTap: () => context.go('/people'),
              ),
            ]),
            if (meId != null) ...[
              const SectionLabel('My key documents'),
              KeyDocumentsCard(only: meId),
            ],
            LayoutBuilder(builder: (context, box) {
              if (box.maxWidth < 860) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [recordsSection, sideSection]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 3, child: recordsSection),
                const SizedBox(width: 24),
                Expanded(flex: 2, child: sideSection),
              ]);
            }),
          ]),
        ),
      ),
    );
  }

  String _summary(List<Profile> others) {
    final p = others.where((x) => !x.isGroup).length;
    final g = others.where((x) => x.isGroup).length;
    return [
      if (p > 0) '$p ${p == 1 ? 'person' : 'people'}',
      if (g > 0) '$g ${g == 1 ? 'group' : 'groups'}',
    ].join(' and ');
  }
}
