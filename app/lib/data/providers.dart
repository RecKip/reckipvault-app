import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/notifications.dart';
import '../models/models.dart';
import 'repositories.dart';

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// Signed-in user id (read fresh each time; auth can change).
String? currentUserId() => Supabase.instance.client.auth.currentUser?.id;

final profilesRepoProvider = Provider((ref) => ProfilesRepository(ref.watch(supabaseProvider)));
final categoriesRepoProvider = Provider((ref) => CategoriesRepository(ref.watch(supabaseProvider)));
final recordsRepoProvider = Provider((ref) => RecordsRepository(ref.watch(supabaseProvider)));
final attachmentsRepoProvider = Provider((ref) => AttachmentsRepository(ref.watch(supabaseProvider)));
final notesRepoProvider = Provider((ref) => NotesRepository(ref.watch(supabaseProvider)));
final cardsRepoProvider = Provider((ref) => CardsRepository(ref.watch(supabaseProvider)));

final profilesProvider =
    FutureProvider.autoDispose<List<Profile>>((ref) => ref.watch(profilesRepoProvider).list());

final profileProvider = FutureProvider.autoDispose
    .family<Profile, String>((ref, id) => ref.watch(profilesRepoProvider).get(id));

final profileSharesProvider = FutureProvider.autoDispose
    .family<List<ProfileShare>, String>((ref, id) => ref.watch(profilesRepoProvider).shares(id));

final categoriesProvider =
    FutureProvider<List<Category>>((ref) => ref.watch(categoriesRepoProvider).list());

/// Lookup helper: category by id.
final categoryByIdProvider = Provider.autoDispose<Map<String, Category>>((ref) {
  final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];
  return {for (final c in cats) c.id: c};
});

final recordsForProfileProvider = FutureProvider.autoDispose
    .family<List<VaultRecord>, String>((ref, id) => ref.watch(recordsRepoProvider).forProfile(id));

final recordsForCategoryProvider = FutureProvider.autoDispose
    .family<List<VaultRecord>, String>((ref, id) => ref.watch(recordsRepoProvider).forCategory(id));

final recordProvider = FutureProvider.autoDispose
    .family<VaultRecord, String>((ref, id) => ref.watch(recordsRepoProvider).get(id));

final expiringProvider =
    FutureProvider.autoDispose<List<VaultRecord>>((ref) => ref.watch(recordsRepoProvider).expiring());

final attachmentsProvider = FutureProvider.autoDispose
    .family<List<Attachment>, String>((ref, id) => ref.watch(attachmentsRepoProvider).forRecord(id));

/// Every record you can see — used by Reminders and the key-documents card.
final allRecordsProvider =
    FutureProvider.autoDispose<List<VaultRecord>>((ref) => ref.watch(recordsRepoProvider).all());

final notesProvider = FutureProvider.autoDispose<List<Note>>((ref) => ref.watch(notesRepoProvider).all());

final noteProvider =
    FutureProvider.autoDispose.family<Note, String>((ref, id) => ref.watch(notesRepoProvider).get(id));

final cardsProvider =
    FutureProvider.autoDispose<List<BusinessCard>>((ref) => ref.watch(cardsRepoProvider).all());

final cardProvider = FutureProvider.autoDispose
    .family<BusinessCard, String>((ref, id) => ref.watch(cardsRepoProvider).get(id));

/// Logo bytes for a card (private storage → download once, cached while in use).
final cardLogoProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, path) => ref.watch(cardsRepoProvider).downloadLogo(path));

/// Keeps on-device notifications in step with the data. Re-runs whenever
/// records or notes are invalidated (refreshAll).
final reminderSyncProvider = FutureProvider.autoDispose<void>((ref) async {
  final records = await ref.watch(allRecordsProvider.future);
  final notes = await ref.watch(notesProvider.future);
  await NotificationService.instance.sync(records: records, notes: notes);
});

/// Call after any write so every screen refreshes.
void refreshAll(WidgetRef ref) {
  ref.invalidate(categoriesProvider);
  ref.invalidate(profilesProvider);
  ref.invalidate(profileProvider);
  ref.invalidate(recordsForProfileProvider);
  ref.invalidate(recordsForCategoryProvider);
  ref.invalidate(recordProvider);
  ref.invalidate(expiringProvider);
  ref.invalidate(attachmentsProvider);
  ref.invalidate(allRecordsProvider);
  ref.invalidate(notesProvider);
  ref.invalidate(noteProvider);
  ref.invalidate(cardsProvider);
  ref.invalidate(cardProvider);
}
