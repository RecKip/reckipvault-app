import 'package:flutter/material.dart';

import '../../cloud/cloud_sync.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

/// Shown on a new device until one of your other devices approves it.
class ApprovalView extends StatefulWidget {
  const ApprovalView({super.key});

  @override
  State<ApprovalView> createState() => _ApprovalViewState();
}

class _ApprovalViewState extends State<ApprovalView> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final cloud = CloudSync.instance;
    final me = cloud.thisDevice;
    final created = me?.createdAt;
    final left = created == null ? null : created.add(const Duration(hours: 24)).difference(DateTime.now());
    return Column(children: [
      const SizedBox(height: 8),
      const IconTile(icon: Icons.phonelink_lock_rounded, size: 64),
      const SizedBox(height: 18),
      Text('Approve this device', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
      const SizedBox(height: 10),
      Text(
        'To keep your records safe, a new device needs approval. Open RecKip Vault on a phone or computer you already use, '
        'go to Settings → Account and tap Approve next to "${me?.name ?? 'this device'}". This page continues by itself.',
        textAlign: TextAlign.center,
        style: TextStyle(color: c.muted, height: 1.5),
      ),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: _busy ? null : () => _run(cloud.checkApproval),
        icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4)) : const Icon(Icons.refresh_rounded),
        label: const Text('Check again'),
      ),
      const SizedBox(height: 18),
      if (me?.canSelfApprove ?? false)
        FilledButton(
          onPressed: _busy ? null : () => _run(cloud.approveSelfAfterWait),
          child: const Text('Approve it myself'),
        )
      else
        Text(
          "Don't have your other device? You can approve this one yourself "
          '${left == null || left.isNegative ? 'soon' : 'in ${left.inHours} h ${left.inMinutes % 60} min'}. '
          'Your other devices are told about it.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.muted, fontSize: 13),
        ),
      const SizedBox(height: 10),
      TextButton(onPressed: _busy ? null : cloud.signOut, child: const Text('Cancel and sign out')),
    ]);
  }
}
