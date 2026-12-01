import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

Future<void> showShareSheet(BuildContext context, String profileId) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ShareSheet(profileId: profileId),
    );

class _ShareSheet extends ConsumerStatefulWidget {
  const _ShareSheet({required this.profileId});
  final String profileId;

  @override
  ConsumerState<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends ConsumerState<_ShareSheet> {
  final _email = TextEditingController();
  String _role = 'viewer';
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    if (!_email.text.contains('@')) return showError(context, 'Enter their RecKip email.');
    setState(() => _busy = true);
    try {
      await ref.read(profilesRepoProvider).share(widget.profileId, _email.text, _role);
      _email.clear();
      ref.invalidate(profileSharesProvider(widget.profileId));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shares = ref.watch(profileSharesProvider(widget.profileId));
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Share this person', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('They need a RecKip account. Editors can add and change records; viewers can only look.'),
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email'),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'viewer', label: Text('Viewer'), icon: Icon(Icons.visibility_outlined)),
              ButtonSegment(value: 'editor', label: Text('Editor'), icon: Icon(Icons.edit_outlined)),
            ],
            selected: {_role},
            onSelectionChanged: (s) => setState(() => _role = s.first),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _share, child: const Text('Share')),
          const SizedBox(height: 16),
          AsyncView<List<ProfileShare>>(
            value: shares,
            builder: (list) => Column(children: [
              for (final s in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline),
                  title: Text(s.email),
                  subtitle: Text(s.role == 'editor' ? 'Editor' : 'Viewer'),
                  trailing: IconButton(
                    tooltip: 'Remove access',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      try {
                        await ref.read(profilesRepoProvider).unshare(widget.profileId, s.userId);
                        ref.invalidate(profileSharesProvider(widget.profileId));
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                  ),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}
