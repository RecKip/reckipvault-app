import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/notifications.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../data/repositories.dart';

/// Bottom tabs on phones; a sidebar on tablets and the web.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _Dest {
  const _Dest(this.icon, this.selected, this.label);
  final IconData icon, selected;
  final String label;
}

const _dests = [
  _Dest(Icons.home_outlined, Icons.home_rounded, 'Home'),
  _Dest(Icons.people_alt_outlined, Icons.people_alt_rounded, 'Profiles'),
  _Dest(Icons.notifications_outlined, Icons.notifications_rounded, 'Reminders'),
  _Dest(Icons.sticky_note_2_outlined, Icons.sticky_note_2_rounded, 'Notes'),
  _Dest(Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
];

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final n = NotificationService.instance;
      await n.requestPermission();
      final route = await n.launchRoute();
      if (route != null && mounted) context.push(route);
    });
  }

  void _go(int i) => widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    ref.watch(reminderSyncProvider); // keep phone notifications current
    final c = context.c;

    final records = ref.watch(allRecordsProvider).valueOrNull ?? const [];
    final notes = ref.watch(notesProvider).valueOrNull ?? const [];
    final soon = DateTime.now().add(const Duration(days: 30));
    final due = records.where((r) => r.daysLeft != null && r.daysLeft! <= 30).length +
        notes.where((n) => n.hasOpenReminder && n.remindAt!.isBefore(soon)).length;

    Widget icon(int i, bool selected) {
      final ic = Icon(selected ? _dests[i].selected : _dests[i].icon);
      return i == 2 && due > 0 ? Badge(label: Text('$due'), backgroundColor: c.bad, child: ic) : ic;
    }

    if (MediaQuery.sizeOf(context).width >= 900) {
      return Scaffold(
        body: Row(children: [
          Container(
            width: 248,
            decoration: BoxDecoration(color: c.nav, border: Border(right: BorderSide(color: c.line))),
            padding: const EdgeInsets.fromLTRB(14, 22, 14, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 22),
                child: Row(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 34,
                      height: 34,
                      color: c.accent,
                      child: Icon(Icons.folder_shared_rounded, color: c.onAccent, size: 20),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('RecKip', style: TextStyle(fontFamily: headingFont, fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)),
                ]),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: () => context.push('/records/new?profile=${ProfilesRepository.meId ?? ''}'),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Add record'),
              ),
              const SizedBox(height: 16),
              for (var i = 0; i < _dests.length; i++)
                _SideItem(
                  icon: Icon(i == widget.shell.currentIndex ? _dests[i].selected : _dests[i].icon),
                  label: _dests[i].label,
                  selected: i == widget.shell.currentIndex,
                  count: i == 2 && due > 0 ? '$due' : null,
                  onTap: () => _go(i),
                ),
              const Spacer(),
              Divider(color: c.line, height: 20),
              _SideItem(
                icon: const Icon(Icons.ios_share_rounded),
                label: 'Share RecKip',
                selected: false,
                onTap: () => context.push('/share-app'),
              ),
              _SideItem(
                icon: const Icon(Icons.chat_bubble_outline_rounded),
                label: 'Feedback & contact',
                selected: false,
                onTap: () => context.push('/feedback'),
              ),
              const SizedBox(height: 10),
              Text('Private and encrypted', style: TextStyle(color: c.muted, fontSize: 12), textAlign: TextAlign.center),
            ]),
          ),
          Expanded(child: widget.shell),
        ]),
      );
    }

    return Scaffold(
      body: widget.shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line))),
        child: NavigationBar(
          selectedIndex: widget.shell.currentIndex,
          onDestinationSelected: _go,
          destinations: [
            for (var i = 0; i < _dests.length; i++)
              NavigationDestination(icon: icon(i, false), selectedIcon: icon(i, true), label: _dests[i].label),
          ],
        ),
      ),
    );
  }
}

class _SideItem extends StatelessWidget {
  const _SideItem({required this.icon, required this.label, required this.selected, required this.onTap, this.count});
  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? count;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? c.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              IconTheme(data: IconThemeData(color: selected ? c.accent : c.muted, size: 22), child: icon),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    style: TextStyle(fontSize: 14.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: selected ? c.accentInk : c.ink)),
              ),
              if (count != null) Text(count!, style: TextStyle(color: c.warn, fontSize: 13, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}
