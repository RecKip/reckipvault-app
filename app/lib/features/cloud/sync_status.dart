import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../cloud/cloud_sync.dart';
import '../../core/theme.dart';

/// Sync state in a few words, with what to do when it needs you.
(String, IconData, Color, bool) syncSummary(BuildContext context) {
  final s = CloudSync.instance;
  final c = context.c;
  String ago(DateTime t) {
    final m = DateTime.now().difference(t).inMinutes;
    return m < 1 ? 'just now' : m < 60 ? '$m min ago' : '${m ~/ 60} h ago';
  }

  return switch (s.status) {
    CloudStatus.notConfigured || CloudStatus.signedOut => ('Not syncing: sign in to sync', Icons.cloud_off_rounded, c.muted, false),
    CloudStatus.needsPin => ('Enter your sync PIN to sync', Icons.pin_rounded, c.warn, true),
    CloudStatus.needsApproval => ('Waiting for approval on your other device', Icons.devices_rounded, c.warn, true),
    CloudStatus.needsDrive => ('Reconnect Google Drive to sync', Icons.add_to_drive_rounded, c.warn, true),
    CloudStatus.syncing => (s.step == null ? 'Syncing…' : 'Syncing: ${s.step}', Icons.sync_rounded, c.accent, false),
    CloudStatus.synced => ('Synced ${s.lastSync == null ? '' : ago(s.lastSync!)}', Icons.cloud_done_rounded, c.good, false),
    CloudStatus.error => ('Sync problem: tap for details', Icons.sync_problem_rounded, c.bad, true),
  };
}

/// A small tappable sync line (sidebar on the web; Home on phones when it needs you).
class SyncStatusLine extends StatelessWidget {
  const SyncStatusLine({super.key, this.onlyWhenAttention = false});
  final bool onlyWhenAttention;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CloudSync.instance,
      builder: (context, _) {
        final (text, icon, color, attention) = syncSummary(context);
        if (onlyWhenAttention && !attention) return const SizedBox.shrink();
        return Material(
          color: attention ? color.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () async {
              final s = CloudSync.instance;
              if (s.status == CloudStatus.needsDrive) {
                try {
                  await s.connectDrive();
                  return;
                } catch (_) {}
              }
              if (!context.mounted) return;
              if (s.status == CloudStatus.synced || s.status == CloudStatus.error) s.syncNow();
              context.push('/settings/account');
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: TextStyle(fontSize: 12.5, color: attention ? color : context.c.muted, fontWeight: FontWeight.w500))),
              ]),
            ),
          ),
        );
      },
    );
  }
}
