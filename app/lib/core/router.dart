import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/cards/card_editor_screen.dart';
import '../features/categories/categories_screen.dart';
import '../features/cloud/account_screen.dart';
import '../features/sharing/sharing_screen.dart';
import '../features/categories/category_editor_screen.dart';
import '../features/cards/card_screen.dart';
import '../features/cards/person_cards.dart';
import '../features/records/record_order.dart';
import '../features/about/share_app_screen.dart';
import '../features/about/feedback_screen.dart';
import '../features/backup/backup_screen.dart';
import '../features/home/category_records_screen.dart';
import '../features/home/home_screen.dart';
import '../features/home/search_screen.dart';
import '../features/notes/note_editor_screen.dart';
import '../features/notes/notes_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/profiles/profile_form_screen.dart';
import '../features/profiles/profile_screen.dart';
import '../features/profiles/profiles_screen.dart';
import '../features/profiles/share_screen.dart';
import '../features/records/record_form_screen.dart';
import '../features/records/record_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/backup', builder: (_, __) => const BackupScreen()),
      GoRoute(path: '/settings/profile', builder: (_, __) => const MyProfileScreen()),
      GoRoute(path: '/settings/pin', builder: (_, __) => const ChangePinScreen()),
      GoRoute(path: '/settings/account', builder: (_, __) => const AccountScreen()),
      GoRoute(path: '/settings/sharing', builder: (_, __) => const SharingScreen()),
      GoRoute(path: '/settings/categories', builder: (_, __) => const CategoriesScreen()),
      GoRoute(path: '/settings/categories/new', builder: (_, __) => const CategoryEditorScreen()),
      GoRoute(path: '/settings/categories/:id', builder: (_, s) => CategoryEditorScreen(categoryId: s.pathParameters['id'])),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/people', builder: (_, __) => const ProfilesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/reminders', builder: (_, __) => const RemindersScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/notes', builder: (_, __) => const NotesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen())]),
        ],
      ),
      GoRoute(
        path: '/notes/new',
        builder: (_, s) => NoteEditorScreen(
          profileId: s.uri.queryParameters['profile'],
          withReminder: s.uri.queryParameters['reminder'] == '1',
        ),
      ),
      GoRoute(
        path: '/notes/:id',
        builder: (_, s) => NoteEditorScreen(noteId: s.pathParameters['id']),
      ),
      GoRoute(path: '/search', builder: (_, __) => const SearchScreen()),
      GoRoute(
        path: '/categories/:id',
        builder: (_, s) => CategoryRecordsScreen(categoryId: s.pathParameters['id']!),
      ),
      GoRoute(path: '/profiles/new', builder: (_, s) => ProfileFormScreen(group: s.uri.queryParameters['kind'] == 'group')),
      GoRoute(
        path: '/profiles/:id',
        builder: (_, s) => ProfileScreen(profileId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/profiles/:id/share',
        builder: (_, s) => ShareProfileScreen(profileId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/profiles/:id/edit',
        builder: (_, s) => ProfileFormScreen(profileId: s.pathParameters['id']),
      ),
      GoRoute(
        path: '/profiles/:id/records/new',
        builder: (_, s) => RecordFormScreen(
          profileId: s.pathParameters['id']!,
          categoryId: s.uri.queryParameters['category'],
          presetType: s.uri.queryParameters['type'],
        ),
      ),
      GoRoute(
        path: '/profiles/:id/cards',
        builder: (_, s) => PersonCardsScreen(profileId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/profiles/:id/cards/new',
        builder: (_, s) => CardEditorScreen(profileId: s.pathParameters['id']),
      ),
      GoRoute(
        path: '/cards/:id',
        builder: (_, s) => CardScreen(cardId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/cards/:id/edit',
        builder: (_, s) => CardEditorScreen(cardId: s.pathParameters['id']),
      ),
      GoRoute(path: '/share-app', builder: (_, __) => const ShareAppScreen()),
      GoRoute(path: '/feedback', builder: (_, __) => const FeedbackScreen()),
      GoRoute(
        path: '/records/reorder',
        builder: (_, s) => ReorderRecordsScreen(
          profileId: s.uri.queryParameters['profile'],
          categoryId: s.uri.queryParameters['category'],
        ),
      ),
      GoRoute(
        path: '/records/new',
        builder: (_, s) => RecordFormScreen(
          profileId: s.uri.queryParameters['profile'],
          categoryId: s.uri.queryParameters['category'],
        ),
      ),
      GoRoute(
        path: '/records/:id',
        builder: (_, s) => RecordScreen(recordId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/records/:id/edit',
        builder: (_, s) => RecordFormScreen(recordId: s.pathParameters['id']),
      ),
    ],
  );
});

