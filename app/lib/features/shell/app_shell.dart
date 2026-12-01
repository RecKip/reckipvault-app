import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/notifications.dart';
import '../../data/providers.dart';

/// Bottom navigation (phones) / side rail (tablets, web) for the three tabs.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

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
    ref.watch(reminderSyncProvider); // keep device notifications current

    final records = ref.watch(allRecordsProvider).valueOrNull ?? const [];
    final notes = ref.watch(notesProvider).valueOrNull ?? const [];
    final now = DateTime.now();
    final dueSoon = records.where((r) => r.daysLeft != null && r.daysLeft! <= 30).length +
        notes.where((n) => n.hasOpenReminder && n.remindAt!.isBefore(now.add(const Duration(days: 30)))).length;

    final reminderIcon = Badge(
      isLabelVisible: dueSoon > 0,
      label: Text('$dueSoon'),
      child: const Icon(Icons.notifications_outlined),
    );
    final destinations = <(Widget, Widget, String)>[
      (const Icon(Icons.home_outlined), const Icon(Icons.home), 'Home'),
      (reminderIcon, const Icon(Icons.notifications), 'Reminders'),
      (const Icon(Icons.sticky_note_2_outlined), const Icon(Icons.sticky_note_2), 'Notes'),
    ];

    final wide = MediaQuery.sizeOf(context).width >= 800;
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: widget.shell.currentIndex,
            onDestinationSelected: _go,
            labelType: NavigationRailLabelType.all,
            leading: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Icon(Icons.folder_shared_outlined, size: 32),
            ),
            destinations: [
              for (final (icon, selected, label) in destinations)
                NavigationRailDestination(icon: icon, selectedIcon: selected, label: Text(label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: widget.shell),
        ]),
      );
    }
    return Scaffold(
      body: widget.shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.shell.currentIndex,
        onDestinationSelected: _go,
        destinations: [
          for (final (icon, selected, label) in destinations)
            NavigationDestination(icon: icon, selectedIcon: selected, label: label),
        ],
      ),
    );
  }
}
