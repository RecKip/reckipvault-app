import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/sign_in_screen.dart';
import '../features/cards/card_editor_screen.dart';
import '../features/cards/card_screen.dart';
import '../features/home/category_records_screen.dart';
import '../features/home/home_screen.dart';
import '../features/home/search_screen.dart';
import '../features/notes/note_editor_screen.dart';
import '../features/notes/notes_screen.dart';
import '../features/reminders/reminders_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/profiles/profile_form_screen.dart';
import '../features/profiles/profile_screen.dart';
import '../features/records/record_form_screen.dart';
import '../features/records/record_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final auth = Supabase.instance.client.auth;
  final refresh = _StreamListenable(auth.onAuthStateChange);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = auth.currentSession != null;
      final atSignIn = state.matchedLocation == '/sign-in';
      if (!signedIn) return atSignIn ? null : '/sign-in';
      if (atSignIn) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/sign-in', builder: (_, __) => const SignInScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const HomeScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/reminders', builder: (_, __) => const RemindersScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/notes', builder: (_, __) => const NotesScreen())]),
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
      GoRoute(path: '/profiles/new', builder: (_, __) => const ProfileFormScreen()),
      GoRoute(
        path: '/profiles/:id',
        builder: (_, s) => ProfileScreen(profileId: s.pathParameters['id']!),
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

/// Turns the auth stream into a Listenable so go_router re-checks redirects.
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<dynamic> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }
  late final StreamSubscription<dynamic> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
