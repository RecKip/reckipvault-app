import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// Global search: people and groups, records (titles, notes and every
/// detail such as account or passport numbers) and notes.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  Timer? _debounce;
  List<VaultRecord> _records = [];
  List<Profile> _people = [];
  List<Note> _notes = [];
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String q) {
    _query = q.trim();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _run(_query));
  }

  Future<void> _run(String q) async {
    if (q.isEmpty) {
      setState(() {
        _records = [];
        _people = [];
        _notes = [];
      });
      return;
    }
    final lower = q.toLowerCase();
    try {
      final records = await ref.read(recordsRepoProvider).search(q);
      final people = (await ref.read(profilesRepoProvider).list())
          .where((p) => [p.fullName, p.label, p.notes ?? ''].join(' ').toLowerCase().contains(lower))
          .toList();
      final notes = (await ref.read(notesRepoProvider).all())
          .where((n) => '${n.title} ${n.body}'.toLowerCase().contains(lower))
          .take(30)
          .toList();
      if (!mounted || q != _query) return;
      setState(() {
        _records = records;
        _people = people;
        _notes = notes;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final empty = _records.isEmpty && _people.isEmpty && _notes.isEmpty;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            autofocus: true,
            onChanged: _onChanged,
            decoration: InputDecoration(
              hintText: 'Search people, records, numbers, notes…',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              fillColor: c.surface,
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.line)),
            ),
          ),
        ),
      ),
      body: empty
          ? Center(
              child: EmptyState(
                icon: Icons.search_rounded,
                title: _query.isEmpty ? 'Search everything' : 'No matches for "$_query"',
                body: 'Finds people and groups, records and their details (like account or passport numbers), and notes.',
              ),
            )
          : PageBody(padding: const EdgeInsets.fromLTRB(18, 4, 18, 40), children: [
              if (_people.isNotEmpty) ...[
                SectionLabel('People and groups  ·  ${_people.length}'),
                Group(children: [
                  for (final p in _people)
                    AppRow(
                      leading: PersonAvatar(profile: p, radius: 20),
                      title: p.fullName,
                      subtitle: p.label,
                      chevron: true,
                      onTap: () => context.push('/profiles/${p.id}'),
                    ),
                ]),
              ],
              if (_records.isNotEmpty) ...[
                SectionLabel('Records  ·  ${_records.length}'),
                Group(children: [for (final r in _records) RecordTile(record: r, showPerson: true)]),
              ],
              if (_notes.isNotEmpty) ...[
                SectionLabel('Notes  ·  ${_notes.length}'),
                Group(children: [
                  for (final n in _notes)
                    AppRow(
                      leading: IconTile(icon: n.hasOpenReminder ? Icons.alarm_rounded : Icons.sticky_note_2_rounded),
                      title: n.displayTitle,
                      subtitle: [n.profileName ?? 'Personal', n.body.split('\n').first].where((x) => x.isNotEmpty).join('  ·  '),
                      chevron: true,
                      onTap: () => context.push('/notes/${n.id}'),
                    ),
                ]),
              ],
            ]),
    );
  }
}
